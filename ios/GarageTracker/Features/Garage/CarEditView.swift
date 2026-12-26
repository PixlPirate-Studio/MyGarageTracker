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
    @State private var pairingDongle = false
    @State private var pairedFromHere = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var lookingUp = false
    @State private var message: String?
    @State private var scanning = false

    private let types = ["Car", "Truck", "SUV", "Van", "Motorcycle", "Other"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    photoBanner

                    group {
                        field("Nickname", prompt: "Optional, like The Truck", text: $name, symbol: "pencil")
                        HStack(spacing: 8) {
                            field("Year", text: $year, keyboard: .numberPad)
                            field("Make", text: $make)
                            field("Model", text: $model)
                        }
                        field("Trim", prompt: "Optional", text: $trim)
                        HStack(spacing: 8) {
                            field("License plate", prompt: "Optional", text: $plate)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Type").font(.system(size: 12)).foregroundStyle(.secondary)
                                Menu {
                                    ForEach(types + (types.contains(vehicleType) || vehicleType.isEmpty ? [] : [vehicleType]), id: \.self) { t in
                                        Button(t) { vehicleType = t }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "car.side.fill").font(.system(size: 12))
                                        Text(vehicleType.isEmpty ? "Choose" : vehicleType).font(.system(size: 16))
                                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                                        Spacer(minLength: 0)
                                    }
                                    .foregroundStyle(.primary)
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("VIN").font(.system(size: 12)).foregroundStyle(.secondary)
                                TextField("17-character VIN", text: $vin)
                                    .textInputAutocapitalization(.characters)
                                    .autocorrectionDisabled()
                                    .font(.system(size: 16).monospaced())
                            }
                            if VINScannerView.isAvailable {
                                Button { scanning = true } label: {
                                    Label("Scan VIN", systemImage: "barcode.viewfinder").font(.system(size: 15, weight: .semibold))
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        HStack(spacing: 8) {
                            Button { Task { await lookUp() } } label: {
                                HStack(spacing: 4) {
                                    if lookingUp { ProgressView().controlSize(.mini) } else { Image(systemName: "magnifyingglass") }
                                    Text("Look up VIN")
                                }
                                .font(.system(size: 13, weight: .medium))
                                .padding(.horizontal, 10).frame(height: 28)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                            }
                            .disabled(!VINDecoder.isValid(vin) || lookingUp)
                            if let message {
                                Text(message).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }

                    if app.hasFamily {
                        group {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Whose is it?").font(.system(size: 17, weight: .semibold))
                                Text("It shows up with them on the family map.").font(.system(size: 13)).foregroundStyle(.secondary)
                            }
                            WhosePicker(userId: $personUserId, name: $personName, columns: 4)
                        }
                    }

                    if let car { dongleCard(car) }

                    group {
                        Text("Card color").font(.system(size: 17, weight: .semibold))
                        CardColorPicker(choice: $cardColor, kind: "car")
                    }

                    VStack(spacing: 0) {
                        HStack {
                            Text("Odometer").font(.system(size: 16))
                            Spacer()
                            HStack(spacing: 6) {
                                TextField("0", text: $odometer)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 110)
                                Text(Units.distanceUnit).foregroundStyle(.secondary)
                                Image(systemName: "gauge.with.dots.needle.33percent").foregroundStyle(.secondary)
                            }
                            .font(.system(size: 16))
                            .padding(.horizontal, 10).frame(height: 36)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        Divider().padding(.leading, 14)
                        HStack {
                            Text("Oil change interval").font(.system(size: 16))
                            Spacer()
                            HStack(spacing: 4) {
                                Text("Every").foregroundStyle(.secondary)
                                TextField("5,000", text: $oilInterval)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 70)
                                Text(Units.distanceUnit).foregroundStyle(.secondary)
                            }
                            .font(.system(size: 16))
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                    }
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                    Label("A connected OBD2 dongle keeps the mileage up to date automatically.", systemImage: "checkmark")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 30)
            }
            .background(Color.hubBackground)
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

    /// The photo across the top, with buttons to change or remove it.
    private var photoBanner: some View {
        VStack(spacing: 6) {
            Color.clear.frame(height: 150).frame(maxWidth: .infinity)
                .overlay {
                    if let photo, let image = UIImage(data: photo) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        LinearGradient(colors: [Color.brand.opacity(0.8), Color.navy], startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay(VehicleGlyph(type: vehicleType).frame(width: 140, height: 80).foregroundStyle(.white.opacity(0.85)).offset(y: -14))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .bottom) {
                    HStack(spacing: 8) {
                        PhotosPicker(selection: $pickedPhoto, matching: .images) {
                            Label(photo == nil ? "Add photo" : "Change photo", systemImage: "camera.fill")
                        }
                        if photo != nil {
                            Button { photo = nil } label: { Label("Remove", systemImage: "trash") }
                        }
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 2)
                    .background(Color.clear)
                    .padding(10)
                    .environment(\.colorScheme, .dark)
                    .modifier(GlassPills())
                }
            Text("The photo shows on the family map and in your garage.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    /// The OBD2 dongle that lives in this vehicle: connect one, or unlink it.
    private func dongleCard(_ car: Car) -> some View {
        let obd = app.drive.obd
        let linked = car.obdPeripheralID != nil
        let connectedHere = obd.state == .connected && obd.connectedID?.uuidString == car.obdPeripheralID
        return group {
            HStack(spacing: 12) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.brand)
                    .frame(width: 40, height: 40)
                    .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("OBD2 dongle").font(.system(size: 17, weight: .semibold))
                    Text(linked ? "\(car.obdName ?? "Dongle") • \(connectedHere ? "Connected" : "Connects when the car starts")" : "Not set up")
                        .font(.system(size: 13)).foregroundStyle(connectedHere ? Color.green : .secondary)
                }
                Spacer()
            }
            if !linked {
                if obd.state == .connected, let dongle = obd.connectedID {
                    Button { app.drive.assign(dongle: dongle, to: car) } label: {
                        Label("Use \(obd.connectedName ?? "the connected dongle") in this vehicle", systemImage: "link")
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.brand)
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button { pairedFromHere = true; pairingDongle = true } label: {
                        Label("Connect a dongle", systemImage: "plus.circle")
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .background(Color.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Text("Plug a Bluetooth LE OBD2 dongle into the port under the dashboard, turn the car on, then connect. It reads engine codes, the battery, fuel and the odometer, and connects by itself after that.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                Button(role: .destructive) {
                    car.obdPeripheralID = nil
                    car.obdName = nil
                    try? context.save()
                } label: {
                    Label("Remove the dongle from this vehicle", systemImage: "xmark.circle")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $pairingDongle) { DonglePairingView() }
        .onChange(of: obd.connectedID) { _, id in
            // Connected from here: it lives in this vehicle.
            if let id, pairedFromHere { app.drive.assign(dongle: id, to: car); pairedFromHere = false }
        }
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func field(_ label: String, prompt: String = "", text: Binding<String>, keyboard: UIKeyboardType = .default, symbol: String? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
                TextField(prompt, text: text).font(.system(size: 16)).keyboardType(keyboard)
            }
            if let symbol { Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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


/// Each button inside gets its own glass pill (for buttons over a photo).
private struct GlassPills: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14).frame(height: 36)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 1))
    }
}
