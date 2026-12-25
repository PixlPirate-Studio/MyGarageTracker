import SwiftUI

/// Export a vehicle's records: its service history as a PDF (services, mods
/// or both, with or without prices, details, part numbers and who did the
/// work), or every fill-up as a spreadsheet (CSV).
struct ExportSheet: View {
    let car: Car
    enum Format: String, CaseIterable { case pdf = "Service PDF", csv = "Fuel CSV" }

    @State private var format: Format = .pdf
    @State private var options = ExportOptions()
    @State private var withReceipts = false
    @State private var file: URL?
    @Namespace private var pill

    private let accent = Color.brandDeep

    private var serviceCount: Int { car.sortedServices.filter { $0.catalog.category != "mod" }.count }
    private var modCount: Int { car.sortedServices.filter { $0.catalog.category == "mod" }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: format == .pdf ? "doc.richtext.fill" : "tablecells.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 58, height: 58)
                    .background(accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Export records").font(.sentient(28, .bold))
                    Text(car.subtitle ?? car.title).font(.rounded(16)).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 26)

            HStack(spacing: 0) {
                ForEach(Format.allCases, id: \.self) { option in
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { format = option }
                    } label: {
                        Text(option.rawValue)
                            .font(.rounded(17, .bold))
                            .foregroundStyle(format == option ? Color.white : .primary)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background {
                                if format == option { Capsule().fill(accent).matchedGeometryEffect(id: "pill", in: pill) }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(5)
            .background(Color.chip, in: Capsule())

            if format == .pdf { pdfOptions } else { csvInfo }
            Spacer(minLength: 0)
            if let file {
                ShareLink(item: file) {
                    Label(format == .pdf ? "Export PDF" : "Export CSV", systemImage: "square.and.arrow.up")
                        .font(.rounded(18, .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(accent, in: Capsule())
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 58)
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .task(id: "\(format.rawValue)-\(options.include.rawValue)-\(options.prices)-\(options.details)-\(options.partNumbers)-\(options.shop)-\(withReceipts)") {
            file = nil
            file = format == .pdf ? ResalePDF.make(car: car, receipts: withReceipts, options: options) : Self.fuelCSV(car)
        }
    }

    private var pdfOptions: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("INCLUDE").font(.rounded(13, .heavy)).tracking(1.2).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                includeTile(.services, "Services", "wrench.adjustable.fill", serviceCount)
                includeTile(.mods, "Mods", "wand.and.stars", modCount)
                includeTile(.both, "Both", "square.stack.3d.up.fill", serviceCount + modCount)
            }
            Text("CONTENT").font(.rounded(13, .heavy)).tracking(1.2).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                toggle("Show prices", "Costs, part prices and totals", "dollarsign.circle", $options.prices)
                Divider().padding(.leading, 56)
                toggle("Show details", "Notes and itemized parts", "text.alignleft", $options.details)
                Divider().padding(.leading, 56)
                toggle("Show part numbers", "Part number under each itemized part", "number", $options.partNumbers)
                Divider().padding(.leading, 56)
                toggle("Show DIY or shop", "Who did the work, under each job", "wrench.and.screwdriver", $options.shop)
                Divider().padding(.leading, 56)
                toggle("Add receipt pages", "A photo of each receipt, one per page", "doc.viewfinder", $withReceipts)
            }
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private var csvInfo: some View {
        let count = car.sortedFuelings.count
        return VStack(alignment: .leading, spacing: 12) {
            Text("WHAT'S IN IT").font(.rounded(13, .heavy)).tracking(1.2).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 10) {
                Label("\(count) fill-up\(count == 1 ? "" : "s")", systemImage: "fuelpump.fill").font(.rounded(18, .bold))
                Text("Date, odometer, amount, price, total, grade, full or partial, station, address and notes. Opens in Numbers, Excel or Google Sheets.")
                    .font(.rounded(15)).foregroundStyle(.secondary)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func includeTile(_ value: ExportOptions.Include, _ title: String, _ symbol: String, _ count: Int) -> some View {
        let on = options.include == value
        return Button {
            withAnimation(.snappy) { options.include = value }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 24, weight: .semibold)).foregroundStyle(on ? accent : .secondary)
                Text(title).font(.rounded(16, .bold))
                Text("\(count) entr\(count == 1 ? "y" : "ies")").font(.rounded(13)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(on ? accent.opacity(0.15) : Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(on ? accent : .clear, lineWidth: 1.5))
        }
        .buttonStyle(PressableStyle())
    }

    private func toggle(_ title: String, _ detail: String, _ symbol: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(accent).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.rounded(17, .semibold))
                    Text(detail).font(.rounded(13)).foregroundStyle(.secondary)
                }
            }
        }
        .tint(accent)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    static func fuelCSV(_ car: Car) -> URL? {
        func q(_ v: String) -> String { "\"\(v.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        var rows = [[
            "Date", "Odometer (\(Units.distanceUnit))", "Amount (\(Units.volumeUnit))", "Price per \(Units.volumeUnit)",
            "Total", "Grade", "Fill", "Station", "Address", "Latitude", "Longitude", "Notes",
        ].map(q).joined(separator: ",")]
        for f in car.sortedFuelings.reversed() {
            let fields = [
                f.date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)),
                f.odometerKm.map { String(Int(Units.displayDistance(km: $0).rounded())) } ?? "",
                String(format: "%.3f", Units.displayVolume(liters: f.liters)),
                f.pricePerLiter.map { String(format: "%.3f", Units.gallons ? $0 * Units.litersPerGallon : $0) } ?? "",
                f.totalCost.map { String(format: "%.2f", $0) } ?? "",
                f.grade, f.fullTank ? "Full" : "Partial", f.station, f.address,
                f.latitude.map { String(format: "%.6f", $0) } ?? "", f.longitude.map { String(format: "%.6f", $0) } ?? "",
                f.notes,
            ]
            rows.append(fields.map(q).joined(separator: ","))
        }
        let name = car.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name) fuel log.csv")
        do {
            try rows.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
