import SwiftData
import SwiftUI

// Small pieces several screens use.

enum Format {
    static var usesMiles: Bool { Locale.current.measurementSystem != .metric }

    private static func formatter() -> MeasurementFormatter {
        let f = MeasurementFormatter()
        f.unitOptions = .providedUnit
        f.unitStyle = .medium
        f.numberFormatter.maximumFractionDigits = 0
        return f
    }

    /// "42 mph" or "68 km/h", following the phone's region.
    static func speed(kmh: Double) -> String {
        let m = Measurement(value: kmh, unit: UnitSpeed.kilometersPerHour)
        return formatter().string(from: usesMiles ? m.converted(to: .milesPerHour) : m)
    }

    /// "61,152 mi" or "98,412 km".
    static func distance(km: Double) -> String {
        let m = Measurement(value: km, unit: UnitLength.kilometers)
        return formatter().string(from: usesMiles ? m.converted(to: .miles) : m)
    }

    /// "18.0 mpg" (US), or "13.1 L/100 km" elsewhere.
    static func economy(lPer100km: Double) -> String {
        guard lPer100km > 0 else { return "-" }
        if Locale.current.measurementSystem == .us {
            return String(format: "%.1f mpg", 235.214583 / lPer100km)
        }
        return String(format: "%.1f L/100 km", lPer100km)
    }

    /// "just now", "5 min. ago".
    static func ago(_ date: Date, now: Date = Date()) -> String {
        if now.timeIntervalSince(date) < 60 { return "just now" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: now)
    }
}

extension Color {
    /// "#4C84E6" to a color; nil for anything else.
    init?(hex: String?) {
        guard var text = hex?.trimmingCharacters(in: .whitespaces), text.hasPrefix("#") else { return nil }
        text.removeFirst()
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    static let brand = Color.accentColor

    // Our shades of blue, for icons and colored text. Red is kept for what's important.
    static let brandDeep = Color(red: 0.12, green: 0.31, blue: 0.70)
    static let brandNavy = Color(red: 0.09, green: 0.19, blue: 0.42)
    static let brandSky = Color(red: 0.50, green: 0.70, blue: 0.96)
    static let brandMist = Color(red: 0.86, green: 0.91, blue: 0.99)
    static let important = Color.red
}

/// A photo from the signed-in server, with a placeholder while it loads.
struct ServerImage<Placeholder: View>: View {
    /// Optional on purpose: map pins and pop-up screens don't always pass the
    /// app's data along, and a missing photo is better than a crash.
    @Environment(AppModel.self) private var app: AppModel?
    let path: String?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: path) { image = await app?.image(path) }
    }
}

/// A person's round photo, or their initials on their color.
struct PersonAvatar: View {
    let driver: Driver
    var size: CGFloat = 40
    var ring: Color = .white

    @Environment(AppModel.self) private var app: AppModel?

    var body: some View {
        Group {
            if let app, driver.userId == app.profile?.userId, let mine = app.myPhoto {
                Image(uiImage: mine).resizable().scaledToFill()
            } else {
                avatar
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(ring, lineWidth: max(2, size * 0.07)))
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        .accessibilityLabel(driver.name)
    }

    private var avatar: some View {
        ServerImage(path: driver.avatarUrl) {
            ZStack {
                Circle().fill(Color(hex: driver.markerColor) ?? Color.brandNavy)
                Text(driver.initials)
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
    }
}

/// The icon picture (in Assets) for a vehicle type or map icon choice.
func vehicleAsset(_ type: String?) -> String {
    let t = (type ?? "").lowercased()
    if t.contains("truck") || t.contains("pickup") { return "vehicle-pickup" }
    if t.contains("suv") { return "vehicle-suv" }
    if t.contains("motor") { return "vehicle-motorcycle" }
    if t.contains("bus") || t == "rv" || t.contains("fifthwheel") || t.contains("trailer") { return "vehicle-bus" }
    if t.contains("van") { return "vehicle-van" }
    if t.contains("bicycle") || t.contains("bike") { return "vehicle-bicycle" }
    if t.contains("walk") { return "vehicle-walk" }
    return "vehicle-car"
}

/// A vehicle icon that takes the color around it (black in light mode, white
/// in dark mode, or white on a colored marker).
struct VehicleGlyph: View {
    let type: String?

    var body: some View {
        Image(vehicleAsset(type))
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

/// One stat in a tile: an icon, a number, a label.
struct StatPill: View {
    let symbol: String
    let value: String
    let label: String
    var tint: Color = .secondary

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(value).font(.headline)
            Text(label).font(.caption2).foregroundStyle(.secondary).textCase(.uppercase)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// How someone appears on the map: their own map icon, a vehicle icon or
/// their initials on their color, their vehicle's photo or make, or their photo.
struct DriverMapIcon: View {
    @Environment(AppModel.self) private var app: AppModel?
    let driver: Driver
    var size: CGFloat = 40
    /// The vehicle they're in, for the vehicle photo and make looks.
    var vin: String? = nil

    private var color: Color { Color(hex: driver.markerColor) ?? Color.brandNavy }
    private var vehicle: GarageVehicle? { vin.flatMap { app?.vehicle($0) } }

    var body: some View {
        if let app, driver.userId == app.profile?.userId {
            // You: always how you set yourself up on this phone.
            MyMapMarker(app: app, cars: myCars(app), size: size)
        } else {
            othersIcon
        }
    }

    private func myCars(_ app: AppModel) -> [Car] {
        (try? app.store.mainContext.fetch(FetchDescriptor<Car>())) ?? []
    }

    private var othersIcon: some View {
        Group {
            switch driver.markerStyle ?? "" {
            case "custom" where driver.markerImageUrl != nil:
                ServerImage(path: driver.markerImageUrl, contentMode: .fit) {
                    PersonAvatar(driver: driver, size: size)
                }
                .frame(width: size * 1.15, height: size * 1.15)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            case "icon":
                IconMarker(icon: driver.markerIcon ?? "auto", color: color, size: size)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            case "avatar":
                // Initials on their color, even if they have a photo.
                PersonAvatar(driver: Driver(userId: driver.userId, name: driver.name, avatarUrl: nil, markerColor: driver.markerColor, seenAt: nil), size: size)
            case "make":
                if let make = vehicle?.make, !make.isEmpty {
                    MakeBadge(make: make, color: color, size: size)
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                } else {
                    IconMarker(icon: driver.markerIcon ?? "auto", color: color, size: size)
                }
            case "vehicle_photo":
                if let photo = vehicle?.mainPhotoUrl {
                    ServerImage(path: photo) { IconMarker(icon: "auto", color: color, size: size) }
                        .frame(width: size, height: size)
                        .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).stroke(.white, lineWidth: max(2, size * 0.07)))
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                } else {
                    IconMarker(icon: driver.markerIcon ?? "auto", color: color, size: size)
                }
            default:
                PersonAvatar(driver: driver, size: size)
            }
        }
        .accessibilityLabel(driver.name)
    }
}

/// Your own map icon, kept on this phone (and sent to a family server when connected).
enum MyMapIcon {
    static var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("my-map-icon.png")
    }

    static func load() -> UIImage? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return UIImage(data: data)
    }

    /// Fit within 256 px, keep transparency, save as PNG.
    static func save(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 256 / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        try? png.write(to: file, options: .atomic)
        return png
    }

    static func remove() {
        try? FileManager.default.removeItem(at: file)
    }
}

/// A text field with its name shown above it, so a filled-in value still says
/// what it is ("Odometer (mi)" over "5,000").
struct LabeledField: View {
    let label: String
    var prompt: String? = nil
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var axis: Axis = .horizontal

    init(_ label: String, prompt: String? = nil, text: Binding<String>, keyboard: UIKeyboardType = .default, axis: Axis = .horizontal) {
        self.label = label
        self.prompt = prompt
        self._text = text
        self.keyboard = keyboard
        self.axis = axis
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(label, text: $text, prompt: Text(prompt ?? ""), axis: axis)
                .keyboardType(keyboard)
        }
        .padding(.vertical, 2)
    }
}

/// Features people can turn off in Settings > Features (this phone only).
enum FeatureFlag: String, CaseIterable, Identifiable {
    case timeline, mileageLog, driveCost, recalls, bluetoothTags

    var id: String { rawValue }
    var key: String { "feature.\(rawValue)" }

    var title: String {
        switch self {
        case .timeline: return "Day timelines"
        case .mileageLog: return "Mileage log for taxes"
        case .driveCost: return "Fuel cost of each drive"
        case .recalls: return "Recall alerts"
        case .bluetoothTags: return "Bluetooth tags"
        }
    }

    var detail: String {
        switch self {
        case .timeline: return "Each person's stops for the day, like Home, then Work at 8:12."
        case .mileageLog: return "Mark drives as business or personal, and export a log."
        case .driveCost: return "Roughly what each drive cost in fuel, from your fill-ups."
        case .recalls: return "Checks your vehicles for safety recalls (US government list) about once a week."
        case .bluetoothTags: return "Use cheap Bluetooth key finders to ring your things and get a left-behind alert."
        }
    }

    var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}
