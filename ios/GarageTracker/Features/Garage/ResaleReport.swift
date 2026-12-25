import PDFKit
import SwiftUI
import UIKit

/// A clean service history to hand a buyer: one PDF with the vehicle, its
/// odometer over time and every job, plus numbered receipt pages.
struct ResaleReportView: View {
    let car: Car
    @State private var withReceipts = true
    @State private var pdf: URL?
    @State private var csv: URL?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Pages", selection: $withReceipts) {
                Text("Summary").tag(false)
                Text("With receipts").tag(true)
            }
            .pickerStyle(.segmented)
            .padding()
            if let pdf {
                PDFPreview(url: pdf)
                    .background(Color(white: 0.9))
            } else {
                ProgressView().frame(maxHeight: .infinity)
            }
            VStack(spacing: 10) {
                if let pdf {
                    ShareLink(item: pdf) { Label("Share the PDF", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.pill(.brand))
                }
                if let csv {
                    ShareLink(item: csv) { Label("Export a spreadsheet (CSV)", systemImage: "tablecells") }
                        .buttonStyle(.pill(.soft))
                }
                Text("Made on your phone from your own records. Not an inspection or a dealer warranty record.")
                    .font(.rounded(12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding()
            .background(.bar)
        }
        .navigationTitle("Resale report")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.rounded)
        .task(id: withReceipts) {
            pdf = ResalePDF.make(car: car, receipts: withReceipts)
            csv = ResalePDF.csv(car: car)
        }
    }
}

private struct PDFPreview: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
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

    static func make(car: Car, receipts: Bool, options: ExportOptions = ExportOptions()) -> URL? {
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

                // Header
                newPage()
                draw("Service History Report", at: CGPoint(x: margin, y: y), size: 18, weight: .semibold, serif: true)
                draw("Prepared with GarageTracker · \(Date().formatted(date: .abbreviated, time: .omitted))", at: CGPoint(x: page.width - margin - 260, y: y + 6), size: 8, color: gray, width: 260, align: .right)
                y += 30
                stroke(y)
                y += 12

                // Photo band
                let band = CGRect(x: margin, y: y, width: page.width - margin * 2, height: 150)
                if let data = car.photo, let image = UIImage(data: data) {
                    UIGraphicsGetCurrentContext()?.saveGState()
                    UIBezierPath(roundedRect: band, cornerRadius: 6).addClip()
                    let scale = max(band.width / image.size.width, band.height / image.size.height)
                    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                    image.draw(in: CGRect(x: band.midX - size.width / 2, y: band.midY - size.height / 2, width: size.width, height: size.height))
                    UIColor(white: 0, alpha: 0.45).setFill()
                    UIRectFillUsingBlendMode(band, .normal)
                    UIGraphicsGetCurrentContext()?.restoreGState()
                } else {
                    navy.setFill()
                    UIBezierPath(roundedRect: band, cornerRadius: 6).fill()
                }
                draw(car.subtitle ?? car.title, at: CGPoint(x: band.minX + 16, y: band.maxY - 58), size: 24, weight: .bold, color: .white, serif: true, width: 330)
                if !car.plate.isEmpty {
                    let plate = CGRect(x: band.minX + 16, y: band.maxY - 26, width: 80, height: 18)
                    UIColor.white.setStroke()
                    UIBezierPath(rect: plate).stroke()
                    draw(car.plate.uppercased(), at: CGPoint(x: plate.minX, y: plate.minY + 3), size: 9, weight: .semibold, color: .white, width: 80, align: .center)
                } else if !car.vin.isEmpty, !car.vin.hasPrefix("DEMO") {
                    draw("VIN \(car.vin)", at: CGPoint(x: band.minX + 16, y: band.maxY - 24), size: 9, color: .white, width: 300)
                }
                var lineY = band.maxY - 50
                for doc in car.currentDocuments where ["registration", "insurance", "inspection"].contains(doc.kind) {
                    if let end = doc.endDate {
                        draw("\(doc.title) valid until \(end.formatted(date: .abbreviated, time: .omitted))", at: CGPoint(x: band.maxX - 216, y: lineY), size: 8, color: .white, width: 200, align: .right)
                        lineY += 12
                    }
                }
                draw("Generated \(Date().formatted(date: .abbreviated, time: .omitted))", at: CGPoint(x: band.maxX - 216, y: band.maxY - 16), size: 7, color: .white, width: 200, align: .right)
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
                    line.setStroke()
                    UIBezierPath(rect: CGRect(x: x, y: y, width: boxWidth, height: 42)).stroke()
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
                        navy.setFill()
                        UIBezierPath(roundedRect: CGRect(x: margin + 84, y: y + 4, width: barWidth, height: 3), cornerRadius: 1.5).fill()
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
                    UIBezierPath(rect: CGRect(x: margin, y: y, width: page.width - margin * 2, height: 30)).fill()
                    navy.setFill()
                    UIBezierPath(rect: CGRect(x: margin, y: y, width: 3, height: 30)).fill()
                    draw(String(format: "%02d", i + 1), at: CGPoint(x: margin + 10, y: y + 9), size: 8, weight: .bold, color: navy, width: 20)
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
