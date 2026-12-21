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
    /// "#4C84E6" to a colour; nil for anything else.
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
}

/// A photo from the signed-in server, with a placeholder while it loads.
struct ServerImage<Placeholder: View>: View {
    @Environment(AppModel.self) private var app
    let path: String?
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: path) { image = await app.image(path) }
    }
}

/// A person's round photo, or their initials on their colour.
struct PersonAvatar: View {
    let driver: Driver
    var size: CGFloat = 40
    var ring: Color = .white

    var body: some View {
        ServerImage(path: driver.avatarUrl) {
            ZStack {
                Circle().fill(Color(hex: driver.markerColor) ?? .indigo)
                Text(driver.initials)
                    .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(ring, lineWidth: max(2, size * 0.07)))
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        .accessibilityLabel(driver.name)
    }
}

/// An SF Symbol for a vehicle type.
func vehicleSymbol(_ type: String?) -> String {
    switch type?.lowercased() {
    case "truck": return "truck.pickup.side.fill"
    case "suv": return "suv.side.fill"
    case "motorcycle": return "motorcycle"
    case "van", "minivan": return "bus.fill"
    case "rv", "fifthwheel", "travel trailer", "trailer": return "box.truck.fill"
    default: return "car.side.fill"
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
