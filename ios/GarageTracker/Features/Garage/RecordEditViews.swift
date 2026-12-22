import SwiftData
import SwiftUI
import Vision
import VisionKit

// MARK: - Service

struct ServiceEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let car: Car
    let entry: ServiceEntry?

    @State private var kind = "Oil change"
    @State private var customKind = ""
    @State private var date = Date()
    @State private var odometer = ""
    @State private var cost = ""
    @State private var shop = ""
    @State private var notes = ""
    @State private var remindNext = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("What was done", selection: $kind) {
                        ForEach(ServiceEntry.kinds, id: \.self) { Text($0).tag($0) }
                    }
                    if kind == "Other" || kind == "Repair" {
                        LabeledField("Describe it", text: $customKind)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    LabeledField("Odometer (\(Units.distanceUnit))", text: $odometer, keyboard: .decimalPad)
                    LabeledField("Cost", text: $cost, keyboard: .decimalPad)
                    LabeledField("Shop", prompt: "Optional", text: $shop)
                    LabeledField("Notes", prompt: "Optional", text: $notes, axis: .vertical)
                }
                if entry == nil, kind == "Oil change" || kind == "Tire rotation" {
                    Section {
                        Toggle("Remind me next time", isOn: $remindNext)
                    } footer: {
                        Text(kind == "Oil change"
                            ? "In 6 months or \(Format.distance(km: car.oilIntervalKm)), whichever comes first."
                            : "In 6 months or \(Format.distance(km: Units.km(fromDisplay: Units.miles ? 6000 : 10000))).")
                    }
                }
            }
            .navigationTitle(entry == nil ? "Add service" : "Edit service")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear {
                odometer = car.odometerKm > 0 ? numberText(Units.displayDistance(km: car.odometerKm)) : ""
                guard let entry else { return }
                if ServiceEntry.kinds.contains(entry.kind) {
                    kind = entry.kind
                } else {
                    kind = "Other"
                    customKind = entry.kind
                }
                date = entry.date
                odometer = numberText(entry.odometerKm.map { Units.displayDistance(km: $0) })
                cost = numberText(entry.cost, digits: 2)
                shop = entry.shop
                notes = entry.notes
            }
        }
    }

    private func save() {
        let target = entry ?? ServiceEntry(kind: kind)
        if entry == nil {
            context.insert(target)
            target.car = car
        }
        target.kind = (kind == "Other" || kind == "Repair") && !customKind.isEmpty ? customKind : kind
        target.date = date
        target.odometerKm = parseNumber(odometer).map(Units.km(fromDisplay:))
        target.cost = parseNumber(cost)
        target.shop = shop
        target.notes = notes
        car.noteOdometer(target.odometerKm)

        if entry == nil, remindNext, kind == "Oil change" || kind == "Tire rotation" {
            let everyKm = kind == "Oil change" ? car.oilIntervalKm : Units.km(fromDisplay: Units.miles ? 6000 : 10000)
            // Replace an open reminder for the same job.
            for old in car.openReminders where old.title == kind {
                old.done = true
                Notifier.cancel(old)
            }
            let next = ReminderItem(
                title: kind,
                dueDate: Calendar.current.date(byAdding: .month, value: 6, to: date),
                dueOdometerKm: target.odometerKm.map { $0 + everyKm },
                repeatMonths: 6,
                repeatKm: everyKm
            )
            context.insert(next)
            next.car = car
            Notifier.schedule(next)
        }
        try? context.save()
        dismiss()
    }
}

// MARK: - Fuel

struct FuelEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let car: Car
    let entry: FuelEntry?

    @State private var date = Date()
    @State private var amount = ""
    @State private var total = ""
    @State private var unitPrice = ""
    @State private var odometer = ""
    @State private var fullTank = true
    @State private var station = ""
    @State private var scanning = false
    @State private var scanNote: String?

    var body: some View {
        NavigationStack {
            Form {
                if ReceiptScannerView.isAvailable {
                    Section {
                        Button {
                            scanning = true
                        } label: {
                            Label("Scan the receipt or pump", systemImage: "doc.text.viewfinder")
                        }
                        if let scanNote { Text(scanNote).font(.footnote).foregroundStyle(.secondary) }
                    } footer: {
                        Text("GarageTracker reads the \(Units.gallons ? "gallons" : "litres"), price and total for you. Check them before saving.")
                    }
                }
                Section {
                    DatePicker("Date", selection: $date)
                    LabeledField(Units.gallons ? "Gallons" : "Litres", text: $amount, keyboard: .decimalPad)
                    LabeledField("Price per \(Units.gallons ? "gallon" : "litre")", text: $unitPrice, keyboard: .decimalPad)
                    LabeledField("Total", text: $total, keyboard: .decimalPad)
                    LabeledField("Odometer (\(Units.distanceUnit))", text: $odometer, keyboard: .decimalPad)
                    Toggle("Filled the tank", isOn: $fullTank)
                    LabeledField("Station", prompt: "Optional", text: $station)
                } footer: {
                    Text("Fill two of amount, price and total and the third is worked out. Full-tank fill-ups give your miles per gallon.")
                }
            }
            .navigationTitle(entry == nil ? "Add fill-up" : "Edit fill-up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(resolvedAmount == nil)
                }
            }
            .onAppear(perform: load)
            .sheet(isPresented: $scanning) {
                ReceiptScannerView { lines in
                    scanning = false
                    apply(ReceiptReader.read(lines))
                }
                .ignoresSafeArea()
            }
        }
    }

    /// The amount, worked out from the other two if it was left empty.
    private var resolvedAmount: Double? {
        if let a = parseNumber(amount), a > 0 { return a }
        if let t = parseNumber(total), let p = parseNumber(unitPrice), p > 0 { return t / p }
        return nil
    }

    private func load() {
        odometer = car.odometerKm > 0 ? numberText(Units.displayDistance(km: car.odometerKm)) : ""
        guard let entry else { return }
        date = entry.date
        amount = numberText(Units.displayVolume(liters: entry.liters), digits: 3)
        total = numberText(entry.totalCost, digits: 2)
        if let perL = entry.pricePerLiter {
            unitPrice = numberText(Units.gallons ? perL * Units.litersPerGallon : perL, digits: 3)
        }
        odometer = numberText(entry.odometerKm.map { Units.displayDistance(km: $0) })
        fullTank = entry.fullTank
        station = entry.station
    }

    private func apply(_ found: ReceiptReader.Found) {
        var parts: [String] = []
        if let a = found.amount { amount = numberText(a, digits: 3); parts.append("amount") }
        if let p = found.unitPrice { unitPrice = numberText(p, digits: 3); parts.append("price") }
        if let t = found.total { total = numberText(t, digits: 2); parts.append("total") }
        if let s = found.station, station.isEmpty { station = s }
        scanNote = parts.isEmpty ? "Couldn't read the numbers. Type them in instead." : "Read the " + parts.joined(separator: ", ") + "."
    }

    private func save() {
        guard let shown = resolvedAmount else { return }
        let liters = Units.liters(fromDisplay: shown)
        var cost = parseNumber(total)
        if cost == nil, let p = parseNumber(unitPrice) { cost = p * shown }
        let target = entry ?? FuelEntry(liters: liters)
        if entry == nil {
            context.insert(target)
            target.car = car
        }
        target.date = date
        target.liters = liters
        target.totalCost = cost
        target.odometerKm = parseNumber(odometer).map(Units.km(fromDisplay:))
        target.fullTank = fullTank
        target.station = station
        car.noteOdometer(target.odometerKm)
        if fullTank {
            car.fuelLevelPct = 100
            car.fuelUpdated = date
        }
        try? context.save()
        dismiss()
    }
}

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

/// Apple's document camera, then on-device text reading.
struct ReceiptScannerView: UIViewControllerRepresentable {
    let onText: ([String]) -> Void

    @MainActor static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onText: onText) }

    @MainActor
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onText: ([String]) -> Void

        init(onText: @escaping ([String]) -> Void) { self.onText = onText }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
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

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledField("What's due", prompt: "Like Oil change", text: $title)
                    Toggle("On a date", isOn: $hasDate)
                    if hasDate {
                        DatePicker("Due", selection: $dueDate, displayedComponents: .date)
                    }
                    LabeledField("Or when the odometer reaches (\(Units.distanceUnit))", text: $dueOdometer, keyboard: .numberPad)
                } footer: {
                    if car.odometerKm > 0 {
                        Text("Odometer now: \(Format.distance(km: car.odometerKm)).")
                    }
                }
                Section("Repeat") {
                    Picker("Every", selection: $repeatMonths) {
                        Text("Doesn't repeat").tag(0)
                        Text("3 months").tag(3)
                        Text("6 months").tag(6)
                        Text("Year").tag(12)
                        Text("2 years").tag(24)
                    }
                    LabeledField("Or every (\(Units.distanceUnit))", text: $repeatDistance, keyboard: .numberPad)
                }
                if let item {
                    Section {
                        Button("Mark done") {
                            item.done = true
                            Notifier.cancel(item)
                            try? context.save()
                            dismiss()
                        }
                        Button("Delete reminder", role: .destructive) {
                            Notifier.cancel(item)
                            context.delete(item)
                            try? context.save()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(item == nil ? "Add reminder" : "Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard let item else { return }
                title = item.title
                hasDate = item.dueDate != nil
                if let d = item.dueDate { dueDate = d }
                dueOdometer = numberText(item.dueOdometerKm.map { Units.displayDistance(km: $0) })
                repeatMonths = item.repeatMonths ?? 0
                repeatDistance = numberText(item.repeatKm.map { Units.displayDistance(km: $0) })
            }
        }
    }

    private func save() {
        let target = item ?? ReminderItem(title: title)
        if item == nil {
            context.insert(target)
            target.car = car
        }
        target.title = title.trimmingCharacters(in: .whitespaces)
        target.dueDate = hasDate ? dueDate : nil
        target.dueOdometerKm = parseNumber(dueOdometer).map(Units.km(fromDisplay:))
        target.repeatMonths = repeatMonths > 0 ? repeatMonths : nil
        target.repeatKm = parseNumber(repeatDistance).map(Units.km(fromDisplay:))
        try? context.save()
        Notifier.askPermission()
        Notifier.schedule(target)
        dismiss()
    }
}
