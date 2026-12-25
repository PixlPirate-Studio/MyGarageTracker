import SwiftUI

// GarageTracker's look: soft rounded type (Apple's SF Rounded), big friendly
// cards, pill buttons and our own blue. Every icon is an SF Symbol or emoji.

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Big bold screen titles ("Weekly driving report").
    static let hubTitle = Font.system(size: 30, weight: .heavy, design: .rounded)
    /// Card titles and names.
    static let hubHeadline = Font.system(size: 19, weight: .bold, design: .rounded)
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

    // Driving event colours.
    static let eventSpeeding = Color(red: 0.95, green: 0.45, blue: 0.40)
    static let eventPhone = Color(red: 0.36, green: 0.72, blue: 0.95)
    static let eventAccel = Color(red: 0.75, green: 0.47, blue: 0.95)
    static let eventBraking = Color(red: 0.96, green: 0.78, blue: 0.30)
}

struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    var radius: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
    }
}

extension View {
    func card(padding: CGFloat = 16, radius: CGFloat = 24) -> some View {
        modifier(CardModifier(padding: padding, radius: radius))
    }
}

/// Big full-width pill button. Strong (dark), brand (blue) or soft (grey).
struct PillButtonStyle: ButtonStyle {
    enum Kind { case strong, brand, soft, danger }
    var kind: Kind = .strong

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rounded(17, .bold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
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
                .font(.rounded(15, .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .frame(minWidth: 52)
                .foregroundStyle(selected ? Color.onStrong : .primary)
                .background(selected ? Color.strong : Color.card, in: Capsule())
                .shadow(color: .black.opacity(selected ? 0.15 : 0.06), radius: 5, y: 2)
        }
        .buttonStyle(.plain)
    }
}

/// A sheet header: a round close button and a centred title.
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
                .foregroundStyle(percent <= 15 ? .red : percent <= 30 ? .orange : .green)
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
