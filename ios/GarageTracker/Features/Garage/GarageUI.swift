import SwiftUI
import UIKit
import Vision

// Small pieces shared by the garage screens, in the same rounded card look
// as the map hub.

/// An icon that uses your own picture when there's one in the app's
/// images with this name (like "svc-engine_oil_filter"), otherwise the
/// built-in symbol. See docs/ICONS.md for every name.
struct GTIcon: View {
    let name: String
    let symbol: String
    var size: CGFloat = 20
    var weight: Font.Weight = .semibold
    /// Draw your picture in the surrounding color instead of its own (the
    /// red SOS sign).
    var template = false

    @MainActor private static var known: [String: Bool] = [:]

    @MainActor static func hasCustom(_ name: String) -> Bool {
        if let cached = known[name] { return cached }
        let found = UIImage(named: name) != nil
        known[name] = found
        return found
    }

    var body: some View {
        if Self.hasCustom(name) {
            Image(name).resizable().renderingMode(template ? .template : .original).scaledToFit().frame(width: size * 1.3, height: size * 1.3)
        } else {
            Image(systemName: symbol).font(.system(size: size, weight: weight))
        }
    }
}

/// A job's icon on its color, in a soft rounded square.
struct KindIcon: View {
    let kind: ServiceCatalog.Kind
    var size: CGFloat = 44

    var body: some View {
        GTIcon(name: "svc-\(kind.code)", symbol: kind.symbol, size: size * 0.42)
            .foregroundStyle(kind.color)
            .frame(width: size, height: size)
            .background(kind.color.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
    }
}

/// A ring showing how much life is left, with the job's icon inside.
struct LifeRing: View {
    let life: Double?
    let kind: ServiceCatalog.Kind
    let status: DueStatus
    var size: CGFloat = 48

    var body: some View {
        ZStack {
            Circle().stroke(Color.chip, lineWidth: size * 0.09)
            Circle()
                .trim(from: 0, to: max(0.03, life ?? 0))
                .stroke(ringColor, style: StrokeStyle(lineWidth: size * 0.09, lineCap: .round))
                .rotationEffect(.degrees(-90))
            GTIcon(name: "svc-\(kind.code)", symbol: kind.symbol, size: size * 0.34)
                .foregroundStyle(status == .off ? Color.secondary : kind.color)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(life.map { "\(Int($0 * 100)) percent left" } ?? status.label)
    }

    private var ringColor: Color {
        switch status {
        case .overdue: return .red
        case .soon: return Color.brandDeep
        case .off: return .secondary
        case .good: return kind.color
        }
    }
}

/// "OVERDUE", "DUE SOON", "GOOD".
struct StatusTag: View {
    let status: DueStatus

    var body: some View {
        Text(status.label.uppercased())
            .font(.rounded(11, .heavy))
            .tracking(0.6)
            .foregroundStyle(status == .good ? Color.brand : .white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(status == .good ? Color.brand.opacity(0.16) : status.color, in: Capsule())
    }
}

/// A small text chip ("2021", "ABC 123").
struct InfoChip: View {
    let text: String
    var symbol: String?
    var onDark = false

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.rounded(12, .bold))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(onDark ? Color.white : .primary)
        .background(onDark ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.chip), in: Capsule())
    }
}

/// A square tile with an icon, a big number and a label.
struct GarageTile: View {
    let title: String
    let value: String
    let detail: String
    let symbol: String
    let color: Color
    var badge: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.rounded(15, .semibold)).foregroundStyle(.secondary)
                Spacer()
                GTIcon(name: "tile-\(title.lowercased().replacingOccurrences(of: " ", with: "_"))", symbol: symbol, size: 17).foregroundStyle(color)
            }
            Text(value).font(.rounded(26, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
            Text(detail).font(.rounded(13)).foregroundStyle(.secondary).lineLimit(1)
        }
        .card(padding: 14, radius: 22)
        .overlay(alignment: .bottomTrailing) {
            if badge > 0 {
                Text("\(badge)")
                    .font(.rounded(13, .heavy))
                    .foregroundStyle(.white)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(Color.red, in: Circle())
                    .padding(10)
            }
        }
    }
}

/// A heading above a group of cards, with an optional action on the right.
struct CardHeader: View {
    let title: String
    var action: String?
    var tap: (() -> Void)?

    var body: some View {
        HStack {
            Text(title).font(.rounded(20, .heavy))
            Spacer()
            if let action, let tap {
                Button(action, action: tap).font(.rounded(15, .bold))
            }
        }
        .padding(.top, 6)
    }
}

/// A big number with its unit in smaller type: "22,820 mi".
struct BigNumber: View {
    let value: String
    let unit: String
    var size: CGFloat = 32

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value).font(.rounded(size, .heavy)).monospacedDigit()
            Text(unit).font(.rounded(size * 0.5, .semibold)).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Camera, and reading the odometer from a photo

/// The plain camera, for a photo of the dash or a receipt.
struct CameraPicker: UIViewControllerRepresentable {
    let onPhoto: (UIImage?) -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPhoto: onPhoto) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPhoto: (UIImage?) -> Void
        init(onPhoto: @escaping (UIImage?) -> Void) { self.onPhoto = onPhoto }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onPhoto(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onPhoto(nil)
        }
    }
}

/// Finds the odometer reading in a photo of the dash, on the phone.
enum OdometerReader {
    /// The most likely reading (in the units shown on the dash), near the
    /// last one we know when there's a choice.
    static func read(_ image: UIImage, near last: Double?) async -> Double? {
        guard let cg = image.cgImage else { return nil }
        let strings: [String] = await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                try? VNImageRequestHandler(cgImage: cg, orientation: OdometerReader.orientation(image.imageOrientation)).perform([request])
                let found = (request.results ?? []).flatMap { $0.topCandidates(3).map(\.string) }
                done.resume(returning: found)
            }
        }
        var numbers: [Double] = []
        for text in strings {
            let cleaned = text.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "O", with: "0").replacingOccurrences(of: "o", with: "0")
            guard let regex = try? NSRegularExpression(pattern: #"\d{3,7}(\.\d)?"#) else { continue }
            for match in regex.matches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)) {
                if let range = Range(match.range, in: cleaned), let value = Double(cleaned[range]) { numbers.append(value) }
            }
        }
        guard !numbers.isEmpty else { return nil }
        if let last, last > 0 {
            // Readings at or a little past the last one, closest first.
            let likely = numbers.filter { $0 >= last * 0.98 && $0 <= last + 20000 }
            if let best = likely.min(by: { abs($0 - last) < abs($1 - last) }) { return best }
        }
        // Otherwise the longest number (speedometer marks are short).
        return numbers.max { String(Int($0)).count < String(Int($1)).count || (String(Int($0)).count == String(Int($1)).count && $0 < $1) }
    }

    private static func orientation(_ o: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch o {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}

/// An odometer text field with a camera button that reads the dash.
struct OdometerField: View {
    let label: String
    @Binding var text: String
    /// The last reading we know (in display units), to show and to pick the right number.
    let latest: Double?
    @State private var camera = false
    @State private var reading = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.rounded(14, .semibold)).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                TextField("0", text: $text)
                    .font(.rounded(20, .semibold))
                    .keyboardType(.decimalPad)
                Text(Units.distanceUnit).font(.rounded(15, .semibold)).foregroundStyle(.secondary)
                if CameraPicker.isAvailable {
                    Button {
                        camera = true
                    } label: {
                        if reading { ProgressView() } else { Image(systemName: "camera.viewfinder").font(.title3) }
                    }
                    .accessibilityLabel("Read the odometer from a photo")
                }
            }
            .padding(14)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if let note {
                Text(note).font(.rounded(13)).foregroundStyle(.secondary)
            } else if let latest, latest > 0 {
                Text("Latest reading: \(Units.number(latest)) \(Units.distanceUnit)").font(.rounded(13)).foregroundStyle(.secondary)
            }
        }
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { image in
                camera = false
                guard let image else { return }
                reading = true
                Task {
                    let value = await OdometerReader.read(image, near: latest)
                    reading = false
                    if let value {
                        text = numberText(value)
                        note = "Read \(Units.number(value)) from the photo. Check it's right."
                    } else {
                        note = "Couldn't read the odometer. Try closer, or type it."
                    }
                }
            }
            .ignoresSafeArea()
        }
    }
}

/// A labelled text box in the card style.
struct CardField: View {
    let label: String
    var prompt = ""
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var unit: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.rounded(14, .semibold)).foregroundStyle(.secondary)
            HStack {
                TextField(prompt, text: $text, axis: keyboard == .default ? .vertical : .horizontal)
                    .font(.rounded(17))
                    .keyboardType(keyboard)
                if let unit { Text(unit).font(.rounded(15, .semibold)).foregroundStyle(.secondary) }
            }
            .padding(14)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

/// Money without the cents when it's a round number: "$1,580", "$84.50".
func moneyShort(_ value: Double) -> String {
    let code = Units.currencyCode
    if abs(value - value.rounded()) < 0.005 || value >= 1000 {
        return value.formatted(.currency(code: code).precision(.fractionLength(0)))
    }
    return value.formatted(.currency(code: code))
}
