import SwiftUI

/// The four kinds of risky driving moments, with their colors, symbols and
/// a plain explanation (shown when you tap one).
enum DriveEventKind: String, CaseIterable, Identifiable {
    case speeding, phone, accel, braking

    var id: String { rawValue }

    var title: String {
        switch self {
        case .speeding: return "Speeding"
        case .phone: return "Phone use"
        case .accel: return "Rapid acceleration"
        case .braking: return "Hard braking"
        }
    }

    /// Short label for chips: "Speeding", "Phone use", "Rapid accel", "Hard braking".
    var short: String { self == .accel ? "Rapid accel" : title }

    var symbol: String {
        switch self {
        case .speeding: return "gauge.with.needle"
        case .phone: return "iphone.gen3.radiowaves.left.and.right"
        case .accel: return "bolt.fill"
        case .braking: return "exclamationmark.octagon"
        }
    }

    var color: Color {
        switch self {
        case .speeding: return .eventSpeeding
        case .phone: return .eventPhone
        case .accel: return .eventAccel
        case .braking: return .eventBraking
        }
    }

    var explanation: String {
        switch self {
        case .speeding:
            return "Counted when the vehicle goes over the posted speed limit, or over your speeding alert speed (\(Format.speed(kmh: DriveService.speedingSetting))), for at least 30 seconds. Change the alert speed in Settings › Driving & vehicles."
        case .phone:
            return "Counted when the phone is picked up and used (texting, apps, holding it for a call) while the vehicle is moving. Hands-free calls and use while stopped don't count."
        case .accel:
            return "Counted when the vehicle speeds up very quickly in a short time, like flooring it from a stop. It can be a sign of rushing or reckless driving."
        case .braking:
            return "Counted when the vehicle slows down very suddenly, like slamming on the brakes. It can be a sign of following too closely, speeding or not paying attention."
        }
    }

    /// How many in a drive or a week.
    func count(hardBrakes: Int, rapidAccels: Int, speedingSeconds: Int, phoneSeconds: Int) -> Int {
        switch self {
        case .speeding: return speedingSeconds <= 0 ? 0 : max(1, speedingSeconds / 60)
        case .phone: return phoneSeconds <= 0 ? 0 : max(1, phoneSeconds / 60)
        case .accel: return rapidAccels
        case .braking: return hardBrakes
        }
    }
}

/// A soft colored circle with a dark symbol.
struct DriveEventBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 40
    var glyph: Color = Color(hex: 0x1C1B22)

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(glyph)
            .frame(width: size, height: size)
            .background(color, in: Circle())
    }
}

/// "What is Speeding?": the sheet that opens when you tap a kind of event.
struct DriveEventExplainer: View {
    @Environment(\.dismiss) private var dismiss
    let kind: DriveEventKind
    let count: Int
    var period = "this week"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                DriveEventBadge(symbol: kind.symbol, color: kind.color, size: 46)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)
                        .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
                }
                .accessibilityLabel("Close")
            }
            Text(kind.title).font(.rounded(25, .bold)).padding(.top, 18)
            (Text("\(count)").bold() + Text(count == 1 ? " time \(period)" : " times \(period)"))
                .font(.rounded(16)).padding(.top, 6)
            Text("What is \(kind.title.lowercased())?").font(.rounded(17, .bold)).padding(.top, 26)
            Text(kind.explanation).font(.rounded(14)).foregroundStyle(.secondary).padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 20)
            Button { dismiss() } label: {
                Text("Got it").font(.rounded(15, .bold)).frame(maxWidth: .infinity).frame(height: 46)
                    .foregroundStyle(Color.onStrong)
                    .background(Color.strong, in: Capsule())
            }
        }
        .padding(20)
        .presentationDetents([.height(470)])
        .presentationCornerRadius(34)
    }
}
