import SwiftUI

/// Settings rows with their icon on a little blue tile, like the rest of the
/// app. Red tiles are for what's important (SOS, erasing).
struct TileLabelStyle: LabelStyle {
    var tint: Color = .brand

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 14) {
            configuration.icon
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(
                    LinearGradient(colors: [tint.opacity(0.85), tint], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
            configuration.title
                .font(.rounded(17, .medium))
        }
    }
}

extension View {
    /// The app's settings look: soft background, card rows, blue icon tiles.
    func settingsLook() -> some View {
        self
            .labelStyle(TileLabelStyle())
            .scrollContentBackground(.hidden)
            .background(Color.hubBackground)
            .listSectionSpacing(18)
            .fontDesign(.default)
            .tint(.brand)
    }
}

/// One switch in a card: icon tile, bold title, a line saying what it does.
struct SettingSwitchRow: View {
    let title: String
    let detail: String
    let symbol: String
    var tint: Color = .brand
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 44, height: 44)
                    .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.rounded(17, .bold))
                    Text(detail).font(.rounded(14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(.brand)
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
    }
}

/// A titled group of rows on a rounded card.
struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.sentient(22, .bold)).padding(.leading, 6)
            VStack(spacing: 0) {
                content()
            }
            .background(Color.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
        }
    }
}
