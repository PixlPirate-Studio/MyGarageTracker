import PhotosUI
import SwiftData
import SwiftUI
import Vision
import VisionKit

/// Reads a number someone typed ("61,250", "3.459"), in their own format.
func parseNumber(_ text: String) -> Double? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return nil }
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    if let n = formatter.number(from: trimmed) { return n.doubleValue }
    return Double(trimmed.replacingOccurrences(of: ",", with: ""))
}

/// Shows a stored number for editing ("" when there isn't one).
func numberText(_ value: Double?, digits: Int = 0) -> String {
    guard let value else { return "" }
    return Units.number(value, digits: digits)
}

/// Add or edit a vehicle: VIN lookup, photo, name, odometer.
struct CarEditView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let car: Car?

    @State private var vin = ""
    @State private var name = ""
    @State private var plate = ""
    @State private var year = ""
    @State private var make = ""
    @State private var model = ""
    @State private var trim = ""
    @State private var engine = ""
    @State private var fuelType = ""
    @State private var vehicleType = "Car"
    @State private var odometer = ""
    @State private var oilInterval = ""
    @State private var photo: Data?
    @State private var cardColor = ""
    @State private var personUserId: Int?
    @State private var personName = ""
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var lookingUp = false
    @State private var message: String?
    @State private var scanning = false

    private let types = ["Car", "Truck", "SUV", "Van", "Motorcycle", "Other"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("17-character VIN", text: $vin)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.body.monospaced())
                        if VINScannerView.isAvailable {
                            Button {
                                scanning = true
                            } label: {
                                Image(systemName: "barcode.viewfinder")
                            }
                            .accessibilityLabel("Scan the VIN")
                        }
                    }
                    Button {
                        Task { await lookUp() }
                    } label: {
                        HStack {
                            Text("Look up this VIN")
                            Spacer()
                            if lookingUp { ProgressView() }
                        }
                    }
                    .disabled(!VINDecoder.isValid(vin) || lookingUp)
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("VIN")
                } footer: {
                    Text("It's on the driver's side of the dashboard (look through the windshield), the driver's door frame, your registration, or insurance card.")
                }

                Section("Vehicle") {
                    LabeledField("Nickname", prompt: "Optional, like The Truck", text: $name)
                    LabeledField("Year", text: $year, keyboard: .numberPad)
                    LabeledField("Make", text: $make)
                    LabeledField("Model", text: $model)
                    LabeledField("Trim", prompt: "Optional", text: $trim)
                    LabeledField("License plate", prompt: "Optional", text: $plate)
                    Picker("Type", selection: $vehicleType) {
                        ForEach(types + (types.contains(vehicleType) || vehicleType.isEmpty ? [] : [vehicleType]), id: \.self) { Text($0).tag($0) }
                    }
                }

                if app.isConnected || app.isDemo {
                    Section {
                        WhosePicker(userId: $personUserId, name: $personName)
                            .padding(.vertical, 6)
                    } header: {
                        Text("Whose is it?")
                    } footer: {
                        Text("It shows up with them on the family map, and their map look can use its photo or make.")
                    }
                }

                Section {
                    PhotosPicker(selection: $pickedPhoto, matching: .images) {
                        if let photo, let image = UIImage(data: photo) {
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .frame(height: 160)
                                .overlay { Image(uiImage: image).resizable().scaledToFill() }
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        } else {
                            Label("Choose a photo", systemImage: "photo")
                        }
                    }
                    if photo != nil {
                        Button("Remove photo", role: .destructive) { photo = nil }
                    }
                    // Same colors as the insurance cards; used when there's no photo.
                    CardColorPicker(choice: $cardColor, kind: "car")
                        .padding(.vertical, 6)
                } header: {
                    Text("Photo and color")
                } footer: {
                    Text("The color shows on the vehicle's card when there's no photo.")
                }

                Section {
                    LabeledField("Odometer (\(Units.distanceUnit))", text: $odometer, keyboard: .decimalPad)
                    LabeledField("Oil change every (\(Units.distanceUnit))", text: $oilInterval, keyboard: .numberPad)
                } header: {
                    Text("Mileage")
                } footer: {
                    Text("A connected OBD2 dongle keeps the odometer up to date if your car reports it; otherwise your recorded drives are added.")
                }
            }
            .navigationTitle(car == nil ? "Add vehicle" : "Edit vehicle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(make.isEmpty && model.isEmpty && name.isEmpty)
                }
            }
            .onAppear(perform: load)
            .onChange(of: pickedPhoto) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self) {
                        photo = shrink(data)
                    }
                }
            }
            .sheet(isPresented: $scanning) {
                VINScannerView { found in
                    scanning = false
                    vin = found
                    Task { await lookUp() }
                }
                .ignoresSafeArea()
            }
        }
    }

    private func load() {
        let miles = Units.displayDistance(km: car?.oilIntervalKm ?? 8046.72)
        oilInterval = numberText(miles.rounded())
        guard let car else { return }
        vin = car.vin.hasPrefix("DEMO") ? "" : car.vin
        name = car.name
        plate = car.plate
        year = car.year.map(String.init) ?? ""
        make = car.make
        model = car.model
        trim = car.trim
        engine = car.engine
        fuelType = car.fuelType
        vehicleType = car.vehicleType
        odometer = car.odometerKm > 0 ? numberText(Units.displayDistance(km: car.odometerKm)) : ""
        photo = car.photo
        cardColor = car.cardColor
        personUserId = car.personUserId
        personName = car.personName
    }

    private func lookUp() async {
        lookingUp = true
        message = nil
        defer { lookingUp = false }
        do {
            let info = try await VINDecoder.decode(vin)
            if let y = info.year { year = String(y) }
            make = info.make
            model = info.model
            trim = info.trim
            engine = info.engine
            fuelType = info.fuelType
            vehicleType = info.vehicleType
            message = "Found: \([year, make, model, trim].filter { !$0.isEmpty }.joined(separator: " "))"
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "Couldn't look that up. Check your connection."
        }
    }

    private func save() {
        let target = car ?? Car()
        if car == nil { context.insert(target) }
        target.vin = vin.uppercased().trimmingCharacters(in: .whitespaces)
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.plate = plate.trimmingCharacters(in: .whitespaces).uppercased()
        target.year = Int(year)
        target.make = make.trimmingCharacters(in: .whitespaces)
        target.model = model.trimmingCharacters(in: .whitespaces)
        target.trim = trim
        target.engine = engine
        target.fuelType = fuelType
        target.vehicleType = vehicleType
        if let miles = parseNumber(odometer) {
            target.odometerKm = Units.km(fromDisplay: miles)
            target.odometerUpdated = Date()
        }
        if let interval = parseNumber(oilInterval), interval > 0 {
            target.oilIntervalKm = Units.km(fromDisplay: interval)
        }
        target.photo = photo
        target.cardColor = cardColor
        if target.personUserId != personUserId { target.personSynced = false }
        target.personUserId = personUserId
        target.personName = personName
        try? context.save()
        dismiss()
    }

    /// Keep photos small: about 1600 px wide, JPEG.
    private func shrink(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 1600 / max(image.size.width, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return resized.jpegData(compressionQuality: 0.8)
    }
}

/// The camera, looking for a VIN barcode or VIN text.
struct VINScannerView: UIViewControllerRepresentable {
    let onFound: (String) -> Void

    @MainActor static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.code39, .code128, .dataMatrix, .qr]), .text()],
            qualityLevel: .accurate,
            recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        if !controller.isScanning { try? controller.startScanning() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

    /// A VIN inside some text, if there is one. Mistaken I/O/Q are fixed, and a
    /// leading "I" (door-frame barcodes) is dropped.
    nonisolated static func vin(in text: String) -> String? {
        func fixed(_ s: String) -> String {
            s.replacingOccurrences(of: "I", with: "1").replacingOccurrences(of: "O", with: "0").replacingOccurrences(of: "Q", with: "0")
        }
        let upper = text.uppercased()
        // Whole words first.
        for word in upper.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init) {
            let core = word.count == 18 && word.hasPrefix("I") ? String(word.dropFirst()) : word
            if core.count == 17, VINDecoder.isValid(fixed(core)) { return fixed(core) }
        }
        // Then any 17 in a row with a correct check digit.
        let squashed = Array(upper.filter { $0.isLetter || $0.isNumber })
        guard squashed.count >= 17 else { return nil }
        for start in 0...(squashed.count - 17) {
            let candidate = fixed(String(squashed[start..<(start + 17)]))
            if VINDecoder.isValid(candidate), VINDecoder.checkDigitOK(candidate) { return candidate }
        }
        return nil
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onFound: (String) -> Void
        private var done = false

        init(onFound: @escaping (String) -> Void) { self.onFound = onFound }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                let text: String?
                switch item {
                case let .barcode(code): text = code.payloadStringValue
                case let .text(words): text = words.transcript
                @unknown default: text = nil
                }
                if let text, let vin = VINScannerView.vin(in: text) {
                    done = true
                    dataScanner.stopScanning()
                    onFound(vin)
                    return
                }
            }
        }
    }
}
