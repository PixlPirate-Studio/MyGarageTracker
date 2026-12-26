import SwiftUI

// GarageTracker's look: Apple's San Francisco type, light gray background,
// white cards with a fine border and soft shadow, navy for selected chips,
// and our own blue. Every icon is an SF Symbol or one of our own.

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    /// Big bold screen titles ("Weekly driving report"), in Sentient Bold.
    static var hubTitle: Font { .system(size: 24, weight: .bold) }
    /// Card titles and names.
    static let hubHeadline = Font.system(size: 16, weight: .semibold)
    /// Section headings ("Upcoming service"), in Sentient Medium.
    static var hubSection: Font { .system(size: 17, weight: .semibold) }
    /// Big money and mileage figures, in Sentient Medium.
    static func figure(_ size: CGFloat) -> Font { .system(size: size * 0.78, weight: .semibold) }
}

extension Color {
    /// Card fill, a touch lighter than the background in dark mode.
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let hubBackground = Color(uiColor: .systemGroupedBackground)
    /// Soft fill for chips and quiet buttons.
    static let chip = Color(uiColor: .tertiarySystemFill)
    /// Strong button fill: near-black in light mode, white in dark mode.
    static let strong = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .white : UIColor(white: 0.12, alpha: 1) })
    static let onStrong = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
    /// Dark navy for selected chips, tabs and the main play button.
    static let navy = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.30, green: 0.45, blue: 0.70, alpha: 1) : UIColor(red: 0.11, green: 0.17, blue: 0.27, alpha: 1) })

    // Driving event colors (soft fills with a dark symbol on top).
    static let eventSpeeding = Color(hex: 0xEF8F82)
    static let eventPhone = Color(hex: 0x92DAF3)
    static let eventAccel = Color(hex: 0xEE90E6)
    static let eventBraking = Color(hex: 0xF5E183)
    static let eventTopSpeed = Color(hex: 0xDDF3E2)
}

struct CardModifier: ViewModifier {
    var padding: CGFloat = 14
    var radius: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(min(padding, 14))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: min(radius, 16), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: min(radius, 16), style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
            .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
    }
}

extension View {
    func card(padding: CGFloat = 14, radius: CGFloat = 14) -> some View {
        modifier(CardModifier(padding: padding, radius: radius))
    }
}

/// Big full-width pill button. Strong (dark), brand (blue) or soft (gray).
struct PillButtonStyle: ButtonStyle {
    enum Kind { case strong, brand, soft, danger }
    var kind: Kind = .strong

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rounded(15, .semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }

    private var background: Color {
        switch kind {
        case .strong: return .strong
        case .brand: return .brand
        case .soft: return .chip
        case .danger: return .red
        }
    }

    private var foreground: Color {
        switch kind {
        case .strong: return .onStrong
        case .brand, .danger: return .white
        case .soft: return .primary
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
    static func pill(_ kind: PillButtonStyle.Kind) -> PillButtonStyle { PillButtonStyle(kind: kind) }
}

/// A round floating map button (layers, add, settings).
struct FloatingCircleButton: View {
    let symbol: String
    let label: String
    /// Your own picture's name, if you've added one (see docs/ICONS.md).
    var custom: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            GTIcon(name: custom ?? "map-\(symbol)", symbol: symbol, size: 19)
                .frame(width: 50, height: 50)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A chip that can be picked (tabs on the hub, week pickers).
struct ChipButton<Label: View>: View {
    let selected: Bool
    var action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .font(.system(size: 15, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .frame(minWidth: 52)
                .foregroundStyle(selected ? Color.white : .primary)
                .background(selected ? Color.navy : Color.chip, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// A sheet header: a round close button and a centered title.
struct SheetHeader: View {
    let title: String
    var close: () -> Void

    var body: some View {
        ZStack {
            Text(title).font(.rounded(17, .semibold))
            HStack {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(Color.chip, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                Spacer()
            }
        }
        .padding(.horizontal)
        .padding(.top, 14)
    }
}

/// Battery chip shown on avatars and person cards.
struct BatteryChip: View {
    let percent: Double

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .foregroundStyle(percent <= 15 ? .red : percent <= 30 ? Color.brandDeep : Color.brand)
            Text("\(Int(percent))%")
        }
        .font(.rounded(12, .bold))
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Color.card, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
    }

    private var symbol: String {
        switch percent {
        case ..<15: return "battery.0percent"
        case ..<40: return "battery.25percent"
        case ..<65: return "battery.50percent"
        case ..<90: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

/// Draws a chart in from left to right when it appears (and again when `key`
/// changes), for lines and points.
struct ChartReveal<Key: Equatable>: ViewModifier {
    let key: Key
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .mask(alignment: .leading) {
                GeometryReader { geo in
                    Rectangle().frame(width: shown ? geo.size.width : 0)
                }
            }
            .onAppear { reveal() }
            .onChange(of: key) { _, _ in
                shown = false
                reveal()
            }
    }

    private func reveal() {
        withAnimation(.easeOut(duration: 0.9).delay(0.1)) { shown = true }
    }
}

extension View {
    func chartReveal<Key: Equatable>(key: Key) -> some View { modifier(ChartReveal(key: key)) }
    func chartReveal() -> some View { modifier(ChartReveal(key: 0)) }
}

/// For bar charts: a 0-to-1 value that springs up when the chart appears.
/// Multiply each bar's height by it.
struct GrowIn<Key: Equatable>: ViewModifier {
    let key: Key
    @Binding var grow: Double

    func body(content: Content) -> some View {
        content
            .onAppear { start() }
            .onChange(of: key) { _, _ in start() }
    }

    private func start() {
        grow = 0
        withAnimation(.spring(response: 0.8, dampingFraction: 0.75).delay(0.1)) { grow = 1 }
    }
}

extension View {
    func growIn<Key: Equatable>(_ grow: Binding<Double>, key: Key) -> some View { modifier(GrowIn(key: key, grow: grow)) }
}
