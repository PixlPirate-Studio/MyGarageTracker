import SwiftData
import SwiftUI
import Vision
import VisionKit

/// Picks the gallons, price per gallon and total out of receipt or pump text.
enum ReceiptReader {
    struct Found: Equatable {
        var amount: Double?
        var unitPrice: Double?
        var total: Double?
        var station: String?
    }

    static func read(_ lines: [String]) -> Found {
        var found = Found()
        let upper = lines.map { $0.uppercased() }
        let unit = Units.gallons ? "(GAL|GALLONS|G)" : "(L|LTR|LITRES|LITERS)"

        func number(_ pattern: String, in text: String) -> Double? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: text)
            else { return nil }
            return Double(text[range].replacingOccurrences(of: ",", with: ""))
        }

        for (i, line) in upper.enumerated() {
            let next = i + 1 < upper.count ? upper[i + 1] : ""
            if found.unitPrice == nil {
                // "PRICE/GAL $3.459", "@ 3.459/G", "3.459 /GAL"
                found.unitPrice = number(#"(\d+\.\d{2,3})\s*/\s*\#(unit)\b"#, in: line)
                    ?? (line.contains("PRICE") ? number(#"\$?\s*(\d+\.\d{2,3})"#, in: line + " " + next) : nil)
            }
            if found.amount == nil {
                // "12.345 GAL", "GALLONS 12.345"
                found.amount = number(#"(\d+\.\d{2,3})\s*\#(unit)\b"#, in: line)
                    ?? (line.range(of: #"\b(GALLONS|GAL|VOLUME|LITRES|LITERS)\b"#, options: .regularExpression) != nil
                        ? number(#"(\d+\.\d{3})"#, in: line + " " + next) : nil)
            }
            if found.total == nil, line.range(of: #"\b(TOTAL|SALE|AMOUNT|FUEL SALE)\b"#, options: .regularExpression) != nil,
               !line.contains("PRICE") {
                found.total = number(#"\$?\s*(\d+\.\d{2})\b"#, in: line + " " + next)
            }
        }
        if found.station == nil {
            let brands = ["SPEEDWAY", "SHELL", "BP", "MARATHON", "CIRCLE K", "CASEY", "EXXON", "MOBIL", "CHEVRON",
                          "SUNOCO", "VALERO", "COSTCO", "SAM'S", "KROGER", "WAWA", "SHEETZ", "QUIKTRIP", "MEIJER",
                          "PILOT", "LOVE'S", "CITGO", "SPEEDY", "MURPHY", "BUC-EE"]
            found.station = upper.prefix(6).compactMap { line in brands.first { line.contains($0) }?.capitalized }.first
        }
        // Fill the one that's missing.
        if found.amount == nil, let t = found.total, let p = found.unitPrice, p > 0 { found.amount = (t / p * 1000).rounded() / 1000 }
        if found.total == nil, let a = found.amount, let p = found.unitPrice { found.total = (a * p * 100).rounded() / 100 }
        return found
    }
}

extension ReceiptReader {
    struct ServiceFound {
        var total: Double?
        var date: Date?
        var odometer: Double?
        var shop: String?
        var kind: ServiceCatalog.Kind?

        var summary: String {
            var parts: [String] = []
            if shop != nil { parts.append("shop") }
            if total != nil { parts.append("cost") }
            if odometer != nil { parts.append("odometer") }
            if date != nil { parts.append("date") }
            if kind != nil { parts.append("type") }
            return parts.isEmpty ? "Couldn't read this receipt. Type the details instead." : "Filled in the " + parts.joined(separator: ", ") + ". Check before saving."
        }
    }

    /// The shop, total, date, odometer and job from a shop invoice.
    static func readService(_ lines: [String]) -> ServiceFound {
        var found = ServiceFound()
        let upper = lines.map { $0.uppercased() }
        func number(_ pattern: String, in text: String) -> Double? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: text)
            else { return nil }
            return Double(text[range].replacingOccurrences(of: ",", with: ""))
        }
        var totals: [Double] = []
        for (i, line) in upper.enumerated() {
            let next = i + 1 < upper.count ? upper[i + 1] : ""
            if line.range(of: #"\b(GRAND TOTAL|TOTAL DUE|AMOUNT DUE|BALANCE DUE|TOTAL)\b"#, options: .regularExpression) != nil,
               !line.contains("SUBTOTAL"), let value = number(#"\$?\s*(\d[\d,]*\.\d{2})"#, in: line + " " + next) {
                totals.append(value)
            }
            if found.odometer == nil, line.range(of: #"\b(ODOMETER|MILEAGE|MILES IN|ODO|KM IN)\b"#, options: .regularExpression) != nil {
                found.odometer = number(#"(\d{1,3}(?:,\d{3})+|\d{4,7})"#, in: line + " " + next)
            }
            if found.date == nil, let range = line.range(of: #"\d{1,2}/\d{1,2}/\d{2,4}"#, options: .regularExpression) {
                let text = String(line[range])
                for format in ["M/d/yyyy", "M/d/yy"] {
                    let f = DateFormatter()
                    f.dateFormat = format
                    f.locale = Locale(identifier: "en_US_POSIX")
                    if let date = f.date(from: text), date <= Date() { found.date = date; break }
                }
            }
            if found.kind == nil {
                let kind = ServiceCatalog.find(code: "", name: line)
                if kind.code != "other_service" { found.kind = kind }
            }
        }
        found.total = totals.max()
        found.shop = lines.prefix(3).first { line in
            let letters = line.filter(\.isLetter).count
            return letters >= 4 && line.range(of: #"\d{3}"#, options: .regularExpression) == nil
        }?.capitalized
        return found
    }
}

/// Apple's document camera, then on-device text reading.
struct ReceiptScannerView: UIViewControllerRepresentable {
    let onText: ([String]) -> Void
    /// The first page as a JPEG, to keep with the record.
    var onImage: ((Data) -> Void)?

    @MainActor static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }

    /// A receipt photo small enough to keep: 1600 px on the long side.
    static func shrink(_ image: UIImage) -> Data? {
        let scale = min(1, 1600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return resized.jpegData(compressionQuality: 0.7)
    }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onText: onText, onImage: onImage) }

    @MainActor
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onText: ([String]) -> Void
        let onImage: ((Data) -> Void)?

        init(onText: @escaping ([String]) -> Void, onImage: ((Data) -> Void)?) {
            self.onText = onText
            self.onImage = onImage
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            if scan.pageCount > 0, let jpeg = ReceiptScannerView.shrink(scan.imageOfPage(at: 0)) { onImage?(jpeg) }
            var images: [CGImage] = []
            for page in 0..<scan.pageCount {
                if let image = scan.imageOfPage(at: page).cgImage { images.append(image) }
            }
            let done = onText
            DispatchQueue.global(qos: .userInitiated).async {
                var lines: [String] = []
                for image in images {
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    request.usesLanguageCorrection = false
                    try? VNImageRequestHandler(cgImage: image).perform([request])
                    lines += (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                }
                DispatchQueue.main.async { done(lines) }
            }
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onText([])
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onText([])
        }
    }
}

// MARK: - Reminders

struct ReminderEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let car: Car
    let item: ReminderItem?

    @State private var title = ""
    @State private var hasDate = true
    @State private var dueDate = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
    @State private var dueOdometer = ""
    @State private var repeatMonths = 0
    @State private var repeatDistance = ""
    @State private var starred = false

    @State private var hasOdometer = false
    @State private var confirmDelete = false
    @State private var confirmDone = false

    private var kind: ServiceCatalog.Kind { ServiceCatalog.find(code: item?.code ?? "", name: title) }
    private var canSave: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // What
                    HStack(spacing: 12) {
                        KindIcon(kind: kind, size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            if item == nil {
                                TextField("What's due, like Oil change", text: $title)
                                    .font(.system(size: 22, weight: .bold))
                            } else {
                                Text(title).font(.system(size: 22, weight: .bold)).lineLimit(2)
                            }
                            Text(["Scheduled Maintenance", car.odometerKm > 0 ? "\(Format.distance(km: car.odometerKm)) current" : nil].compactMap { $0 }.joined(separator: " • "))
                                .font(.system(size: 14)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 4)

                    // When it's due
                    VStack(alignment: .leading, spacing: 0) {
                        sectionLabel("DUE DATE")
                        Toggle("Remind on a date", isOn: $hasDate.animation()).font(.system(size: 17)).padding(.vertical, 8)
                        if hasDate {
                            Divider()
                            HStack {
                                Text("Due date").font(.system(size: 17))
                                Spacer()
                                DatePicker("Due", selection: $dueDate, displayedComponents: .date).labelsHidden()
                            }
                            .padding(.top, 8)
                            Text(dateNote).font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 4).padding(.bottom, 8)
                        }
                        sectionLabel("MILEAGE TARGET").padding(.top, 8)
                        Toggle("Remind by odometer", isOn: $hasOdometer.animation()).font(.system(size: 17)).padding(.vertical, 8)
                        if hasOdometer {
                            Divider()
                            HStack(spacing: 10) {
                                Image(systemName: "gauge.with.dots.needle.67percent").foregroundStyle(.secondary)
                                TextField("0", text: $dueOdometer).keyboardType(.numberPad).fixedSize()
                                Text(Units.distanceUnit).foregroundStyle(.secondary)
                                Spacer()
                            }
                            .font(.system(size: 17))
                            .padding(.top, 10)
                            if car.odometerKm > 0 {
                                Text(odometerNote).font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 4)
                            }
                        }
                    }
                    .formCard()

                    // Repeat
                    VStack(alignment: .leading, spacing: 0) {
                        sectionLabel("REPEAT")
                        HStack {
                            Label("Time interval", systemImage: "calendar").font(.system(size: 17))
                            Spacer()
                            Menu {
                                Picker("Every", selection: $repeatMonths) {
                                    Text("Doesn't repeat").tag(0)
                                    Text("Every 3 months").tag(3)
                                    Text("Every 6 months").tag(6)
                                    Text("Every year").tag(12)
                                    Text("Every 2 years").tag(24)
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(repeatMonths == 0 ? "Doesn't repeat" : repeatMonths == 12 ? "Every year" : repeatMonths == 24 ? "Every 2 years" : "Every \(repeatMonths) months")
                                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11))
                                }
                                .font(.system(size: 16)).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 10)
                        Divider()
                        HStack {
                            Label("Mileage interval", systemImage: "gauge.with.dots.needle.33percent").font(.system(size: 17))
                            Spacer()
                            Text("Every").foregroundStyle(.secondary)
                            TextField("0", text: $repeatDistance).keyboardType(.numberPad).multilineTextAlignment(.trailing).fixedSize()
                            Text(Units.distanceUnit).foregroundStyle(.secondary)
                        }
                        .font(.system(size: 16))
                        .padding(.vertical, 10)
                        Text("The reminder resets by itself after each time you log this job.").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    .formCard()

                    Toggle(isOn: $starred) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show on vehicle page").font(.system(size: 17))
                            Text("Pinned to the vehicle's page when due or coming up").font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                    }
                    .formCard()

                    if let item {
                        Button {
                            confirmDone = true
                        } label: {
                            Label("Mark as completed", systemImage: "checkmark")
                                .font(.system(size: 17)).foregroundStyle(Color.brand)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14).frame(height: 48)
                                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        Button { confirmDelete = true } label: {
                            Label("Delete reminder", systemImage: "trash")
                                .font(.system(size: 17)).foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14).frame(height: 48)
                                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .background(Color.hubBackground)
            .saveBar("Save Reminder", enabled: canSave) { save() }
            .navigationTitle(item == nil ? "New Reminder" : "Service Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!canSave)
                }
            }
            .confirmationDialog("Mark \(title) as done?", isPresented: $confirmDone, titleVisibility: .visible) {
                Button("Done today\(car.odometerKm > 0 ? " at \(Format.distance(km: car.odometerKm))" : "")") { complete(log: true) }
                Button("Just clear this reminder") { complete(log: false) }
            } message: {
                Text("Done today adds it to the service history and starts the countdown to the next one.")
            }
            .confirmationDialog("Delete this reminder?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let item {
                        Notifier.cancel(item)
                        context.delete(item)
                        try? context.save()
                    }
                    dismiss()
                }
            }
            .onAppear {
                guard let item else { return }
                title = item.title
                hasDate = item.dueDate != nil
                if let d = item.dueDate { dueDate = d }
                hasOdometer = item.dueOdometerKm != nil
                dueOdometer = numberText(item.dueOdometerKm.map { Units.displayDistance(km: $0) })
                repeatMonths = item.repeatMonths ?? 0
                repeatDistance = numberText(item.repeatKm.map { Units.displayDistance(km: $0) })
                starred = item.starred
            }
        }
    }

    /// Done: log the job (which moves a repeating reminder on to the next
    /// one), or just clear it.
    private func complete(log: Bool) {
        guard let item else { return }
        if log {
            let entry = ServiceEntry(date: Date(), kind: item.title, odometerKm: car.odometerKm > 0 ? car.odometerKm : nil)
            entry.code = item.code.isEmpty ? ServiceCatalog.find(code: "", name: item.title).code : item.code
            context.insert(entry)
            entry.car = car
            car.scheduleNext(after: entry, in: context)
            if !item.done, item.repeatMonths != nil || item.repeatKm != nil {
                // A custom repeating reminder the catalog doesn't know: move it on.
                if let months = item.repeatMonths { item.dueDate = Calendar.current.date(byAdding: .month, value: months, to: Date()) }
                if let km = item.repeatKm, car.odometerKm > 0 { item.dueOdometerKm = car.odometerKm + km }
                Notifier.schedule(item)
            } else {
                item.done = true
                Notifier.cancel(item)
            }
        } else {
            item.done = true
            Notifier.cancel(item)
        }
        try? context.save()
        dismiss()
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
    }

    private var dateNote: String {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: dueDate)).day ?? 0
        if days < 0 { return "\(-days) days ago" }
        if days == 0 { return "Today" }
        let months = Int((Double(days) / 30.4).rounded())
        return months >= 1 ? "In ~\(months) \(months == 1 ? "month" : "months") (\(days) days)" : "In \(days) \(days == 1 ? "day" : "days")"
    }

    private var odometerNote: String {
        let now = Units.displayDistance(km: car.odometerKm)
        var line = "Odometer now: \(Units.number(now)) \(Units.distanceUnit)"
        if let target = parseNumber(dueOdometer) {
            let left = target - now
            line += left >= 0 ? " (\(Units.number(left)) \(Units.distanceUnit) remaining)" : " (\(Units.number(-left)) \(Units.distanceUnit) over)"
        }
        return line
    }

    private func save() {
        let target = item ?? ReminderItem(title: title)
        if item == nil {
            context.insert(target)
            target.car = car
        }
        target.title = title.trimmingCharacters(in: .whitespaces)
        target.dueDate = hasDate ? dueDate : nil
        target.dueOdometerKm = hasOdometer ? parseNumber(dueOdometer).map(Units.km(fromDisplay:)) : nil
        target.repeatMonths = repeatMonths > 0 ? repeatMonths : nil
        target.repeatKm = parseNumber(repeatDistance).map(Units.km(fromDisplay:))
        target.starred = starred
        if target.code.isEmpty {
            let kind = ServiceCatalog.find(code: "", name: target.title)
            if kind.code != "other_service" { target.code = kind.code }
        }
        try? context.save()
        Notifier.askPermission()
        Notifier.schedule(target)
        dismiss()
    }
}
