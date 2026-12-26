import SwiftUI

/// "Whose is it?": pick the family member a vehicle belongs to, so it shows
/// up with them on the map (and their map look can use it).
struct WhosePicker: View {
    @Environment(AppModel.self) private var app
    @Binding var userId: Int?
    @Binding var name: String
    /// Light text on the dark add-a-vehicle screens.
    var onDark = false
    var columns = 3
    @State private var members: [FamilyMember] = []

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 12) {
            ForEach(members) { member in
                choice(selected: userId == member.userId, title: member.isYou ? "Me" : member.name.split(separator: " ").first.map(String.init) ?? member.name) {
                    userId = member.userId
                    name = member.name
                } icon: {
                    PersonAvatar(driver: member.asDriver, size: 58, ring: .clear)
                }
            }
            choice(selected: userId == nil, title: "No one") {
                userId = nil
                name = ""
            } icon: {
                Image(systemName: "person.2.slash")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .background((onDark ? Color.white.opacity(0.12) : Color.chip), in: Circle())
            }
        }
        .task { members = (try? await app.members()) ?? [] }
    }

    private func choice<Icon: View>(selected: Bool, title: String, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                icon()
                    .overlay(Circle().stroke(Color.brandDeep, lineWidth: selected ? 4 : 0).padding(-5))
                Text(title).font(.rounded(12, selected ? .bold : .semibold)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundStyle(onDark ? .white : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
