import PDFKit
import SwiftUI
import UIKit

/// A clean service history to hand a buyer: one PDF with the vehicle, its
/// odometer over time and every job, plus numbered receipt pages.
struct ResaleReportView: View {
    let car: Car
    enum Kind: String, CaseIterable { case summary = "Summary", receipts = "With receipts", packet = "Buyer packet" }
    @State private var kind: Kind = .receipts
    @State private var options = ExportOptions()
    @State private var pdf: URL?
    @State private var csv: URL?
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                segments
                preview
                optionsCard
                actions
                Text("Made on your phone from your own records. Not an inspection or a dealer warranty record.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("Resale Report").font(.system(size: 17, weight: .semibold))
                    Text(car.subtitle ?? car.title).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                if let pdf { ShareLink(item: pdf) { Image(systemName: "square.and.arrow.up") } }
            }
        }
        .task(id: "\(kind.rawValue)\(options.prices)\(options.details)\(options.partNumbers)\(options.shop)\(options.include.rawValue)") {
            pdf = ResalePDF.make(car: car, receipts: kind != .summary, packet: kind == .packet, options: options)
            csv = ResalePDF.csv(car: car)
        }
    }

    private var segments: some View {
        HStack(spacing: 2) {
            ForEach(Kind.allCases, id: \.self) { k in
                Button { withAnimation(.snappy) { kind = k } } label: {
                    Text(k.rawValue).font(.system(size: 14, weight: kind == k ? .semibold : .regular))
                        .foregroundStyle(kind == k ? Color.white : .primary)
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(kind == k ? Color.navy : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Preview").font(.system(size: 17, weight: .semibold))
                Spacer()
                Text(pageNote).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ZStack {
                if let pdf {
                    PDFPreview(url: pdf)
                } else {
                    ProgressView()
                }
            }
            .frame(height: 460)
            .background(Color(white: 0.92))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }

    private var pageNote: String {
        let services = car.sortedServices.filter(options.keeps)
        let receipts = services.filter { $0.receipt != nil }.count
        switch kind {
        case .summary: return "\(services.count) records"
        case .receipts: return "\(services.count) records • \(receipts) receipts"
        case .packet: return "Records, receipts and papers"
        }
    }

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Report options").font(.system(size: 17, weight: .semibold))
            WrapLayout(spacing: 6) {
                toggle("Prices", "dollarsign.circle", $options.prices)
                toggle("Line items", "list.bullet", $options.details)
                toggle("Shop names", "wrench.and.screwdriver", $options.shop)
                toggle("Part numbers", "number", $options.partNumbers)
            }
            HStack(spacing: 6) {
                ForEach(ExportOptions.Include.allCases, id: \.self) { inc in
                    let on = options.include == inc
                    Button { options.include = inc } label: {
                        Text(inc == .services ? "Services" : inc == .mods ? "Mods" : "Services + mods")
                            .font(.system(size: 13, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Color.white : .primary)
                            .padding(.horizontal, 12).frame(height: 32)
                            .background(on ? Color.navy : Color.chip, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func toggle(_ title: String, _ symbol: String, _ value: Binding<Bool>) -> some View {
        Button { value.wrappedValue.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: value.wrappedValue ? "checkmark.circle.fill" : symbol)
                Text(title)
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(value.wrappedValue ? Color.brand : .secondary)
            .padding(.horizontal, 12).frame(height: 32)
            .background(value.wrappedValue ? Color.brand.opacity(0.12) : Color.chip, in: Capsule())
            .overlay(Capsule().stroke(value.wrappedValue ? Color.brand.opacity(0.4) : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if let pdf {
                ShareLink(item: pdf) {
                    Label("Share PDF", systemImage: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Color.brand, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            HStack(spacing: 8) {
                if let csv {
                    ShareLink(item: csv) { actionTile("tablecells", "Export CSV") }
                }
                Button { printReport() } label: { actionTile("printer", "Print") }
                Button {
                    if let pdf, let data = try? Data(contentsOf: pdf) {
                        UIPasteboard.general.setData(data, forPasteboardType: "com.adobe.pdf")
                        withAnimation { copied = true }
                        Task { try? await Task.sleep(for: .seconds(2)); withAnimation { copied = false } }
                    }
                } label: { actionTile(copied ? "checkmark" : "doc.on.doc", copied ? "Copied" : "Copy Report") }
            }
            .buttonStyle(.plain)
        }
    }

    private func actionTile(_ symbol: String, _ title: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 17))
            Text(title).font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(Color.brand)
        .frame(maxWidth: .infinity).frame(height: 62)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func printReport() {
        guard let pdf else { return }
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = "\(car.title) service history"
        controller.printInfo = info
        controller.printingItem = pdf
        controller.present(animated: true)
    }
}

private struct PDFPreview: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = UIColor(white: 0.92, alpha: 1)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        view.document = PDFDocument(url: url)
    }
}

/// What goes in an exported service history.
struct ExportOptions: Equatable {
    enum Include: String, CaseIterable { case services, mods, both }
    var include: Include = .both
    var prices = true
    var details = true
    var partNumbers = false
    var shop = true

    func keeps(_ entry: ServiceEntry) -> Bool {
        let isMod = entry.catalog.category == "mod"
        switch include {
        case .services: return !isMod
        case .mods: return isMod
        case .both: return true
        }
    }
}

enum ResalePDF {
    private static let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private static let margin: CGFloat = 40
    private static let navy = UIColor(red: 0.12, green: 0.20, blue: 0.36, alpha: 1)
    private static let gray = UIColor(white: 0.45, alpha: 1)
    private static let line = UIColor(white: 0.85, alpha: 1)

    static func csv(car: Car) -> URL? {
        var rows = ["Date,Odometer (\(Units.distanceUnit)),Job,Shop,Cost,Notes"]
        for s in car.sortedServices.reversed() {
            let fields = [
                s.date.formatted(.iso8601.year().month().day()),
                s.odometerKm.map { String(Int(Units.displayDistance(km: $0).rounded())) } ?? "",
                s.kind, s.diy ? "Owner" : s.shop, s.total.map { String(format: "%.2f", $0) } ?? "", s.notes,
            ]
            rows.append(fields.map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }.joined(separator: ","))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe(car.title)) service history.csv")
        try? rows.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func safe(_ name: String) -> String {
        name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
    }

    static func make(car: Car, receipts: Bool, packet: Bool = false, options: ExportOptions = ExportOptions()) -> URL? {
        let services: [ServiceEntry] = Array(car.sortedServices.reversed()).filter(options.keeps)
        let withReceipt = services.filter { $0.receipt != nil }
        var receiptNumber: [UUID: Int] = [:]
        for (i, s) in withReceipt.enumerated() { receiptNumber[s.id] = i + 1 }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe(car.title)) service history.pdf")
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: {
            let f = UIGraphicsPDFRendererFormat()
            f.documentInfo = [kCGPDFContextTitle as String: "\(car.title) service history", kCGPDFContextCreator as String: "GarageTracker"]
            return f
        }())
        do {
            try renderer.writePDF(to: url) { context in
                var y: CGFloat = 0
                var pageNumber = 0

                func footer(_ number: Int) {
                    draw("Owner-kept service records from GarageTracker. Not a mechanical inspection or dealer warranty record.",
                         at: CGPoint(x: margin, y: page.height - 30), size: 7, color: gray, width: 440)
                    draw("Page \(number)", at: CGPoint(x: page.width - margin - 50, y: page.height - 30), size: 7, color: gray, width: 50, align: .right)
                }

                func newPage() {
                    if pageNumber > 0 { footer(pageNumber) }
                    context.beginPage()
                    pageNumber += 1
                    y = margin
                }

                func need(_ height: CGFloat) {
                    if y + height > page.height - 50 { newPage() }
                }

                func sectionTitle(_ title: String, _ detail: String) {
                    need(40)
                    draw(title, at: CGPoint(x: margin, y: y), size: 8, weight: .bold, color: navy)
                    y += 12
                    navy.setStroke()
                    let path = UIBezierPath()
                    path.move(to: CGPoint(x: margin, y: y))
                    path.addLine(to: CGPoint(x: page.width - margin, y: y))
                    path.lineWidth = 0.8
                    path.stroke()
                    y += 4
                    draw(detail, at: CGPoint(x: margin, y: y), size: 7.5, color: gray, width: 500)
                    y += 16
                }

                // Header: a navy card with the vehicle, and its photo on the right.
                newPage()
                let band = CGRect(x: margin, y: y, width: page.width - margin * 2, height: 128)
                navy.setFill()
                UIBezierPath(roundedRect: band, cornerRadius: 10).fill()
                if let data = car.photo, let image = UIImage(data: data) {
                    let photo = CGRect(x: band.maxX - 200, y: band.minY, width: 200, height: band.height)
                    UIGraphicsGetCurrentContext()?.saveGState()
                    UIBezierPath(roundedRect: photo, byRoundingCorners: [.topRight, .bottomRight], cornerRadii: CGSize(width: 10, height: 10)).addClip()
                    let scale = max(photo.width / image.size.width, photo.height / image.size.height)
                    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                    image.draw(in: CGRect(x: photo.midX - size.width / 2, y: photo.midY - size.height / 2, width: size.width, height: size.height))
                    UIGraphicsGetCurrentContext()?.restoreGState()
                }
                draw("SERVICE HISTORY REPORT", at: CGPoint(x: band.minX + 18, y: band.minY + 16), size: 8, weight: .bold, color: UIColor(white: 1, alpha: 0.7))
                draw(car.subtitle ?? car.title, at: CGPoint(x: band.minX + 18, y: band.minY + 32), size: 22, weight: .bold, color: .white, width: 300)
                var idLine: [String] = []
                if !car.plate.isEmpty { idLine.append("Plate \(car.plate.uppercased())") }
                if !car.vin.isEmpty, !car.vin.hasPrefix("DEMO") { idLine.append("VIN \(car.vin)") }
                if !idLine.isEmpty {
                    draw(idLine.joined(separator: "  ·  "), at: CGPoint(x: band.minX + 18, y: band.minY + 66), size: 9, color: .white, width: 300)
                }
                var lineY = band.minY + 82
                for doc in car.currentDocuments where ["registration", "inspection"].contains(doc.kind) {
                    if let end = doc.endDate {
                        draw("\(doc.title) valid until \(end.formatted(date: .abbreviated, time: .omitted))", at: CGPoint(x: band.minX + 18, y: lineY), size: 8, color: UIColor(white: 1, alpha: 0.8), width: 300)
                        lineY += 11
                    }
                }
                draw("Prepared with GarageTracker · \(Date().formatted(date: .abbreviated, time: .omitted))", at: CGPoint(x: band.minX + 18, y: band.maxY - 18), size: 7, color: UIColor(white: 1, alpha: 0.7), width: 300)
                y = band.maxY + 14

                // Summary boxes
                let total = services.compactMap(\.total).reduce(0, +)
                let first = services.first?.date, last = services.last?.date
                let boxes = [
                    ("CURRENT ODOMETER", car.odometerKm > 0 ? Format.distance(km: car.odometerKm) : "-"),
                    ("SERVICES LOGGED", "\(services.count)"),
                    ("PERIOD COVERED", first.map { f in "\(f.formatted(.dateTime.month(.abbreviated).year())) – \((last ?? f).formatted(.dateTime.month(.abbreviated).year()))" } ?? "-"),
                    ("TOTAL SPEND", options.prices ? Units.money(total) : "—"),
                ]
                let boxWidth = (page.width - margin * 2) / 4
                for (i, box) in boxes.enumerated() {
                    let x = margin + CGFloat(i) * boxWidth
                    UIColor(red: 0.93, green: 0.95, blue: 0.98, alpha: 1).setFill()
                    UIBezierPath(roundedRect: CGRect(x: x + 2, y: y, width: boxWidth - 4, height: 42), cornerRadius: 6).fill()
                    draw(box.0, at: CGPoint(x: x + 8, y: y + 7), size: 6.5, weight: .semibold, color: gray, width: boxWidth - 16)
                    draw(box.1, at: CGPoint(x: x + 8, y: y + 20), size: 10, weight: .semibold, width: boxWidth - 16)
                }
                y += 58

                // Odometer progression
                let readings = services.filter { $0.odometerKm != nil }
                if readings.count >= 2 {
                    sectionTitle("ODOMETER PROGRESSION", "Mileage recorded at each service, oldest first.")
                    let maxKm = readings.compactMap(\.odometerKm).max() ?? 1
                    for s in readings {
                        need(16)
                        draw(s.date.formatted(date: .abbreviated, time: .omitted), at: CGPoint(x: margin, y: y), size: 8, color: gray, width: 80)
                        let barWidth: CGFloat = 220 * CGFloat((s.odometerKm ?? 0) / maxKm)
                        UIColor(red: 0.90, green: 0.92, blue: 0.96, alpha: 1).setFill()
                        UIBezierPath(roundedRect: CGRect(x: margin + 84, y: y + 2, width: 220, height: 7), cornerRadius: 3.5).fill()
                        navy.setFill()
                        UIBezierPath(roundedRect: CGRect(x: margin + 84, y: y + 2, width: max(7, barWidth), height: 7), cornerRadius: 3.5).fill()
                        draw(Format.distance(km: s.odometerKm ?? 0), at: CGPoint(x: margin + 310, y: y), size: 8, weight: .semibold, width: 70, align: .right)
                                if options.shop {
                            draw(s.diy ? "Owner" : (s.shop.isEmpty ? "—" : s.shop.uppercased()), at: CGPoint(x: margin + 395, y: y), size: 7.5, color: gray, width: 137)
                        }
                        y += 15
                    }
                    if let a = readings.first, let b = readings.last, let ka = a.odometerKm, let kb = b.odometerKm, b.date > a.date {
                        let perYear = (kb - ka) / (b.date.timeIntervalSince(a.date) / (365 * 86400))
                        draw("Average use over this time: \(Format.distance(km: perYear)) a year.", at: CGPoint(x: margin, y: y + 2), size: 8, color: gray, width: 400)
                        y += 18
                    }
                    y += 8
                }

                // Every job
                sectionTitle("SERVICE RECORDS", "\(services.count) jobs, oldest first.")
                for (i, s) in services.enumerated() {
                    let items = s.lineItems
                    need(CGFloat(40 + items.count * 22 + (s.notes.isEmpty ? 0 : 12)))
                    UIColor(red: 0.93, green: 0.95, blue: 0.98, alpha: 1).setFill()
                    UIBezierPath(roundedRect: CGRect(x: margin, y: y, width: page.width - margin * 2, height: 30), cornerRadius: 6).fill()
                    navy.setFill()
                    UIBezierPath(ovalIn: CGRect(x: margin + 6, y: y + 6, width: 18, height: 18)).fill()
                    draw("\(i + 1)", at: CGPoint(x: margin + 6, y: y + 10), size: 7.5, weight: .bold, color: .white, width: 18, align: .center)
                    draw("\(s.date.formatted(date: .abbreviated, time: .omitted))  ·  \(s.kind)", at: CGPoint(x: margin + 32, y: y + 5), size: 9.5, weight: .semibold, width: 330)
                    if options.shop {
                        draw(s.diy ? "Done by owner" : (s.shop.isEmpty ? "" : s.shop.uppercased()), at: CGPoint(x: margin + 32, y: y + 17), size: 7, color: gray, width: 330)
                    }
                    draw(s.odometerKm.map { Format.distance(km: $0) } ?? "", at: CGPoint(x: page.width - margin - 140, y: y + 5), size: 7.5, color: gray, width: 130, align: .right)
                    var price = options.prices ? (s.total.map(Units.money) ?? "") : ""
                    if let r = receiptNumber[s.id], receipts { price = "R\(r)  " + price }
                    draw(price, at: CGPoint(x: page.width - margin - 140, y: y + 16), size: 9, weight: .semibold, width: 130, align: .right)
                    y += 36
                    for item in items where options.details {
                        draw("\(item.name)\(item.quantity != 1 ? " ×\(Units.number(item.quantity, digits: 1))" : "")", at: CGPoint(x: margin + 32, y: y), size: 8, width: 380)
                        if options.prices {
                            draw(Units.money(item.total), at: CGPoint(x: page.width - margin - 140, y: y), size: 8, color: gray, width: 130, align: .right)
                        }
                        y += 12
                        if options.partNumbers, let number = item.partNumber, !number.isEmpty {
                            draw("Part # \(number)", at: CGPoint(x: margin + 40, y: y - 1), size: 7, color: gray, width: 300)
                            y += 10
                        }
                    }
                    if options.details, !s.notes.isEmpty {
                        draw(s.notes, at: CGPoint(x: margin + 32, y: y), size: 7.5, color: gray, width: 460, italic: true)
                        y += 12
                    }
                    y += 6
                }

                // Receipts, one per page.
                if receipts {
                    for s in withReceipt {
                        guard let data = s.receipt, let image = UIImage(data: data) else { continue }
                        newPage()
                        draw("RECEIPT R\(receiptNumber[s.id] ?? 0)", at: CGPoint(x: margin, y: y), size: 8, weight: .bold, color: navy)
                        draw("\(s.date.formatted(date: .abbreviated, time: .omitted)) · \(s.kind) · \(s.total.map(Units.money) ?? "")", at: CGPoint(x: margin, y: y + 14), size: 11, weight: .semibold, width: 500)
                        y += 36
                        let box = CGRect(x: margin, y: y, width: page.width - margin * 2, height: page.height - y - 60)
                        let scale = min(box.width / image.size.width, box.height / image.size.height)
                        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                        image.draw(in: CGRect(x: box.midX - size.width / 2, y: box.minY, width: size.width, height: size.height))
                    }
                }
                // Buyer packet: the vehicle's papers, then photos of warranty and inspection papers.
                if packet {
                    newPage()
                    sectionTitle("VEHICLE PAPERS", "Current papers on file. Policy and account numbers are left out.")
                    let docs = car.currentDocuments
                    if docs.isEmpty {
                        draw("No papers on file.", at: CGPoint(x: margin, y: y), size: 9, color: gray)
                        y += 16
                    }
                    for doc in docs {
                        need(34)
                        UIColor(red: 0.93, green: 0.95, blue: 0.98, alpha: 1).setFill()
                        UIBezierPath(roundedRect: CGRect(x: margin, y: y, width: page.width - margin * 2, height: 28), cornerRadius: 6).fill()
                        draw(doc.title, at: CGPoint(x: margin + 10, y: y + 8), size: 9.5, weight: .semibold, width: 180)
                        draw(doc.provider, at: CGPoint(x: margin + 190, y: y + 9), size: 8.5, color: gray, width: 170)
                        let valid = doc.endDate.map { "Valid until \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""
                        draw(valid, at: CGPoint(x: page.width - margin - 170, y: y + 9), size: 8.5, color: navy, width: 160, align: .right)
                        y += 34
                    }
                    for doc in docs where ["warranty", "inspection"].contains(doc.kind) {
                        guard let data = doc.photo, let image = UIImage(data: data) else { continue }
                        newPage()
                        draw(doc.title.uppercased(), at: CGPoint(x: margin, y: y), size: 8, weight: .bold, color: navy)
                        y += 20
                        let box = CGRect(x: margin, y: y, width: page.width - margin * 2, height: page.height - y - 60)
                        let scale = min(box.width / image.size.width, box.height / image.size.height)
                        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                        image.draw(in: CGRect(x: box.midX - size.width / 2, y: box.minY, width: size.width, height: size.height))
                    }
                }
                footer(pageNumber)

            }
            return url
        } catch {
            return nil
        }
    }

    private static func stroke(_ y: CGFloat) {
        UIColor(white: 0.3, alpha: 1).setStroke()
        let path = UIBezierPath()
        path.move(to: CGPoint(x: margin, y: y))
        path.addLine(to: CGPoint(x: page.width - margin, y: y))
        path.lineWidth = 0.8
        path.stroke()
    }

    private static func draw(
        _ text: String, at point: CGPoint, size: CGFloat, weight: UIFont.Weight = .regular, color: UIColor = .black,
        serif: Bool = false, width: CGFloat = 520, align: NSTextAlignment = .left, italic: Bool = false
    ) {
        var font = UIFont.systemFont(ofSize: size, weight: weight)
        if serif, let descriptor = font.fontDescriptor.withDesign(.serif) { font = UIFont(descriptor: descriptor, size: size) }
        if italic, let descriptor = font.fontDescriptor.withSymbolicTraits(.traitItalic) { font = UIFont(descriptor: descriptor, size: size) }
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(
            in: CGRect(x: point.x, y: point.y, width: width, height: size * 1.5),
            withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style]
        )
    }
}
