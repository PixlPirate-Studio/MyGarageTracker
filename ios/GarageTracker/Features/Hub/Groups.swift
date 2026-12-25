import SwiftUI

// Adding people (pick who they are to you, then share a code), making groups
// with a sharing level, and the group settings page behind the gear button.

// MARK: - Add a person

struct AddPersonFlow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var role: Role?
    @State private var name = ""
    @State private var invite: Invite?
    @State private var working = false
    @State private var error: String?
    @FocusState private var nameFocused: Bool

    struct Role: Identifiable, Hashable {
        let id: String
        let title: String
        let emoji: String
        var detail: String = ""
        var tint: UInt32 = 0xE8EEF7
    }

    static let roles: [Role] = [
        Role(id: "mom", title: "Mom", emoji: "👩", detail: "Mother or maternal guardian", tint: 0xFBE3DA),
        Role(id: "dad", title: "Dad", emoji: "👨", detail: "Father or paternal guardian", tint: 0xDCEBFA),
        Role(id: "child", title: "Son, daughter or child", emoji: "🧒", detail: "Kids, teens and dependents", tint: 0xFCF0C8),
        Role(id: "grandparent", title: "Grandparent", emoji: "👵", detail: "Grandmother or grandfather", tint: 0xFBE6D3),
        Role(id: "partner", title: "Partner or spouse", emoji: "💑", detail: "Husband, wife or significant other", tint: 0xFBDDE6),
        Role(id: "friend", title: "Friend", emoji: "🙌", detail: "A friend or close contact", tint: 0xE5F2EA),
        Role(id: "other", title: "Someone else", emoji: "🙂", detail: "Extended family, sitter or other", tint: 0xE6EAF2),
    ]

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: invite == nil ? "Add to Group" : "Invite") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let invite {
                        codeStep(invite)
                    } else if let role {
                        nameStep(role)
                    } else {
                        roleStep
                    }
                }
                .padding(16)
            }
        }
        .background(Color.hubBackground)
        .animation(.snappy, value: role)
        .animation(.snappy, value: invite)
    }

    private var roleStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Who are you adding?").font(.rounded(26, .bold))
            Text("Pick a role to help label them in your group. You can change it any time in settings.")
                .font(.rounded(14))
                .foregroundStyle(.secondary)
                .padding(.bottom, 4)
            ForEach(Self.roles) { option in
                Button {
                    role = option
                    nameFocused = true
                } label: {
                    HStack(spacing: 16) {
                        Text(option.emoji).font(.system(size: 28))
                            .frame(width: 51, height: 51)
                            .background(Color(hex: option.tint), in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(option.title).font(.rounded(16, .semibold)).foregroundStyle(.primary)
                            Text(option.detail).font(.rounded(12)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(11)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                    .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
            }
            Button("Skip for now") { role = Role(id: "", title: "", emoji: "") }
                .font(.rounded(14, .medium))
                .foregroundStyle(Color.navy.opacity(0.8))
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
        }
    }

    private func nameStep(_ role: Role) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What's their name?").font(.hubTitle)
            VStack(alignment: .leading, spacing: 6) {
                Text("Name").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                TextField("First and last name", text: $name)
                    .font(.rounded(16, .semibold))
                    .textContentType(.name)
                    .focused($nameFocused)
                    .submitLabel(.next)
                    .onSubmit(makeCode)
                    .padding(13)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            if let error {
                Text(error).foregroundStyle(.red).font(.footnote)
            }
            Button(action: makeCode) {
                if working { ProgressView().tint(Color.onStrong) } else { Text(app.usesCloud ? "Get an invite link" : "Get an invite code") }
            }
            .buttonStyle(.pill(.strong))
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || working)
            Button("Back") { self.role = nil }
                .font(.rounded(13, .semibold))
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func codeStep(_ invite: Invite) -> some View {
        if invite.code.hasPrefix("https://"), let link = URL(string: invite.code) {
            linkStep(invite, link)
        } else {
            serverCodeStep(invite)
        }
    }

    /// iCloud: one link they tap to join.
    private func linkStep(_ invite: Invite, _ link: URL) -> some View {
        let first = invite.name.split(separator: " ").first.map(String.init) ?? invite.name
        return VStack(spacing: 18) {
            Text("Send \(first) your invite")
                .font(.hubTitle)
                .multilineTextAlignment(.center)
            ShareLink(item: link, message: Text("Join me on GarageTracker so we can see each other on the map. Tap this link on your iPhone.")) {
                Label("Send the invite", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.pill(.strong))
            Text("\(first) taps the link on their iPhone, and GarageTracker opens and adds them. The link keeps working until you remove them.")
                .font(.rounded(12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let qr = QRCode.image(for: link.absoluteString) {
                Image(uiImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 148, height: 148)
                    .padding(10)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18))
                    .accessibilityLabel("QR code to join, for scanning in person")
                Text("Together? They can scan this with their iPhone's Camera.").font(.rounded(11)).foregroundStyle(.secondary)
            }
            Button("Done") { dismiss() }
                .buttonStyle(.pill(.soft))
        }
    }

    private func serverCodeStep(_ invite: Invite) -> some View {
        VStack(spacing: 18) {
            Text("Share this code with \(invite.name.split(separator: " ").first.map(String.init) ?? invite.name)")
                .font(.hubTitle)
                .multilineTextAlignment(.center)
            Text(Self.pretty(invite.code))
                .font(.system(size: 33, weight: .heavy))
                .tracking(4)
                .monospaced()
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .textSelection(.enabled)
                .accessibilityLabel("Code \(invite.code.map(String.init).joined(separator: " "))")
            Text("They install GarageTracker, tap \"Use my own server\" and enter it, or just tap the link you send. It works once, for \(invite.expiresIn / 3600) hours.")
                .font(.rounded(12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let link = app.inviteLink(invite) {
                ShareLink(item: link, message: Text("Join our family on GarageTracker. Install the app, then tap this link. Code: \(Self.pretty(invite.code))")) {
                    Label("Share invite", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.pill(.strong))
                if let qr = QRCode.image(for: link.absoluteString) {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 148, height: 148)
                        .padding(10)
                        .background(.white, in: RoundedRectangle(cornerRadius: 18))
                        .accessibilityLabel("QR code to join, for scanning in person")
                    Text("Or scan it in person").font(.rounded(11)).foregroundStyle(.secondary)
                }
            }
            Button("Done") { dismiss() }
                .buttonStyle(.pill(.soft))
        }
    }

    static func pretty(_ code: String) -> String {
        guard code.count == 8 else { return code }
        return "\(code.prefix(4))-\(code.suffix(4))"
    }

    private func makeCode() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !working else { return }
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                invite = try await app.invite(name: trimmed, role: (role?.id).flatMap { $0.isEmpty ? nil : $0 })
            } catch {
                self.error = errorText(error)
            }
        }
    }
}

// MARK: - New group

struct NewGroupFlow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var made: (CircleInfo) -> Void
    @State private var name = ""
    @State private var sharing = "full"
    @State private var temporary = false
    @State private var endsAt = Calendar.current.date(byAdding: .day, value: 3, to: Date()) ?? Date()
    @State private var working = false
    @State private var error: String?

    private let suggestions = ["Family", "Friends", "Grandparents", "Siblings", "Road trip", "Sports team", "Roommates"]

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "New group") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Name your group").font(.hubTitle)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Group name").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                        TextField("Like \"Family\"", text: $name)
                            .font(.rounded(16, .semibold))
                            .padding(13)
                            .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    FlowChips(options: suggestions, selected: name) { name = $0 }

                    Text("What do they see?").font(.rounded(16, .heavy)).padding(.top, 8)
                    sharingOption("full", "Everything", "Live location, the day's history and driving reports.", "person.2.wave.2.fill")
                    sharingOption("light", "Live location only", "Where you are now. No history, no driving.", "location.fill")

                    Toggle(isOn: $temporary.animation()) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Temporary").font(.rounded(14, .bold))
                            Text("The group ends by itself, good for a trip or a night out.")
                                .font(.rounded(11)).foregroundStyle(.secondary)
                        }
                    }
                    .card()
                    if temporary {
                        DatePicker("Ends", selection: $endsAt, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                            .font(.rounded(13, .semibold))
                            .card()
                    }
                    if let error { Text(error).foregroundStyle(.red).font(.footnote) }
                    Button(action: save) {
                        if working { ProgressView().tint(Color.onStrong) } else { Text("Make the group") }
                    }
                    .buttonStyle(.pill(.strong))
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || working)
                    Text("Next, pick who's in it from the group's settings.")
                        .font(.rounded(11))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                .padding(16)
            }
        }
        .background(Color.hubBackground)
    }

    private func sharingOption(_ id: String, _ title: String, _ detail: String, _ symbol: String) -> some View {
        Button {
            sharing = id
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.brand)
                    .frame(width: 36, height: 36)
                    .background(Color.brand.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.rounded(14, .bold))
                    Text(detail).font(.rounded(11)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: sharing == id ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(sharing == id ? Color.brand : .secondary)
            }
            .card(padding: 14, radius: 22)
        }
        .buttonStyle(.plain)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        working = true
        Task {
            defer { working = false }
            do {
                let group = try await app.saveCircle(id: nil, name: trimmed, sharing: sharing, endsAt: temporary ? .some(endsAt) : nil)
                made(group)
                dismiss()
            } catch {
                self.error = errorText(error)
            }
        }
    }
}

/// Tappable suggestion chips that wrap onto more lines.
struct FlowChips: View {
    let options: [String]
    let selected: String
    var pick: (String) -> Void

    var body: some View {
        WrapLayout(spacing: 8) {
            ForEach(options, id: \.self) { option in
                Button(option) { pick(option) }
                    .font(.rounded(12, .semibold))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .foregroundStyle(selected == option ? Color.onStrong : .primary)
                    .background(selected == option ? Color.strong : Color.card, in: Capsule())
                    .buttonStyle(.plain)
            }
        }
    }
}

/// Lays children out left to right, wrapping to new lines.
struct WrapLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0
                y += line + spacing
                line = 0
            }
            x += size.width + spacing
            line = max(line, size.height)
        }
        return CGSize(width: width, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += line + spacing
                line = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}

// MARK: - Group settings (the gear)

/// The family part of Settings: the group you're looking at, notifications,
/// location sharing, people and places, and settings for everyone.
struct FamilySettingsSections: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let group: CircleInfo?
    var changed: () async -> Void
    @State private var alerts: FamilyAlertSettings?
    @State private var members: [FamilyMember] = []
    @State private var error: String?
    @State private var showAddPerson = false
    @State private var showSOSIntro = false
    @AppStorage("map.placeSuggestions") private var placeSuggestions = true

    private var connected: Bool { app.hasFamily }

    var body: some View {
                Section {
                    HStack(spacing: 12) {
                        AvatarStack(drivers: members.map(\.asDriver), size: 31)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group?.name ?? "Everyone").font(.rounded(16, .heavy))
                            Text(group.map { $0.isLight ? "Live location only" : "Everything shared" } ?? "Your whole family")
                                .font(.rounded(11)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if connected {
                    Section("Family") {
                        NavigationLink {
                            MyNotificationsView(group: group)
                        } label: {
                            Label("Notifications", systemImage: "bell.badge.fill")
                        }
                        NavigationLink {
                            PrivacyScreen()
                        } label: {
                            Label("Location sharing", systemImage: "location.fill")
                        }
                        if let group {
                            NavigationLink {
                                GroupManageView(group: group, changed: changed)
                            } label: {
                                Label("Group management", systemImage: "person.3.fill")
                            }
                        }
                        Button {
                            showAddPerson = true
                        } label: {
                            Label("Add people", systemImage: "person.badge.plus")
                        }
                        NavigationLink {
                            FamilyScreen()
                        } label: {
                            Label("People, places and arrival rules", systemImage: "list.bullet.rectangle")
                        }
                    }
                }

                Section {
                    if connected, alerts != nil {
                        Toggle(isOn: alertBinding(\.notifyFlights)) {
                            Label("Flight landings", systemImage: "airplane.arrival")
                        }
                    }
                    Toggle(isOn: $placeSuggestions) {
                        Label("Place suggestions", systemImage: "star.fill")
                    }
                    Button {
                        showSOSIntro = true
                    } label: {
                        Label("How SOS works", systemImage: "sos")
                    }
                } header: {
                    Text("For everyone")
                } footer: {
                    Text("Flight landings: when someone's phone lands after a flight, the family gets a \"landed safely\" alert. Place suggestions: stars on spots your family visits often, so you can save them.")
                }


                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            Color.clear.frame(height: 0).listRowBackground(Color.clear)
            .sheet(isPresented: $showAddPerson) { AddPersonFlow() }
            .fullScreenCover(isPresented: $showSOSIntro) { SOSIntroView() }
            .task {
                guard connected else { return }
                alerts = try? await app.alertSettings()
                let all = (try? await app.members()) ?? []
                if let group {
                    let ids = Set(group.members.map(\.userId))
                    members = all.filter { ids.contains($0.userId) }
                } else {
                    members = all
                }
            }
    }

    private func alertBinding(_ key: WritableKeyPath<FamilyAlertSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { alerts?[keyPath: key] ?? true },
            set: { on in
                guard var next = alerts else { return }
                next[keyPath: key] = on
                alerts = next
                Task {
                    do { try await app.saveAlertSettings(next) } catch { self.error = errorText(error) }
                }
            }
        )
    }
}

/// Which alerts the family gets, grouped on cards, one switch each.
struct NotificationsSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var alerts: FamilyAlertSettings?
    @State private var error: String?
    @AppStorage("ring.allowed") private var ringAllowed = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if alerts != nil {
                    SettingsCard(title: "Places") {
                        row(\.notifyPlaceAlerts, "Arriving and leaving", "When someone gets to or leaves a saved place", "mappin.and.ellipse")
                        divider
                        row(\.notifyArrivalAlerts, "Place alerts", "When someone isn't somewhere by a set time, like school by 8:00", "clock.badge.exclamationmark")
                    }
                    SettingsCard(title: "Family") {
                        row(\.notifySafetyAlerts, "SOS and crash alerts", "When someone needs help or may have crashed", "sos", tint: .important)
                        divider
                        row(\.notifyLowBattery, "Low battery", "When someone's phone battery is low", "battery.25percent")
                        divider
                        row(\.notifyInactivity, "Phone gone quiet", "When someone's phone stops checking in for hours", "moon.zzz.fill")
                        divider
                        row(\.notifyDriveCompleted, "Completed drives", "When someone finishes a drive", "car.fill")
                        divider
                        row(\.notifyWeatherAlerts, "Severe weather", "Warnings from the National Weather Service where your family is", "cloud.bolt.rain.fill")
                        divider
                        row(\.notifyFlights, "Flight landings", "When someone's flight lands", "airplane.arrival")
                    }
                    SettingsCard(title: "Pets") {
                        row(\.notifyPetRoutines, "Pet reminders", "Walks, meals and medicine at their times", "pawprint.fill")
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(33)
                }
                SettingsCard(title: "This phone") {
                    SettingSwitchRow(title: "Let family ring this phone", detail: "Plays a loud sound for 30 seconds so they can help you find it",
                                     symbol: "bell.and.waves.left.and.right.fill", isOn: $ringAllowed)
                }
                Text("These alerts are for your whole family: turning one off turns it off for everyone.")
                    .font(.rounded(11)).foregroundStyle(.secondary).padding(.horizontal, 8)
                if let error {
                    Text(error).font(.rounded(11, .semibold)).foregroundStyle(Color.important).padding(.horizontal, 8)
                }
            }
            .padding(16)
        }
        .background(Color.hubBackground)
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.default)
        .task { alerts = try? await app.alertSettings() }
    }

    private var divider: some View { Divider().padding(.leading, 74) }

    private func row(_ key: WritableKeyPath<FamilyAlertSettings, Bool>, _ title: String, _ detail: String, _ symbol: String, tint: Color = .brand) -> some View {
        SettingSwitchRow(title: title, detail: detail, symbol: symbol, tint: tint, isOn: Binding(
            get: { alerts?[keyPath: key] ?? true },
            set: { on in
                guard var next = alerts else { return }
                next[keyPath: key] = on
                alerts = next
                Task {
                    do { try await app.saveAlertSettings(next) } catch { self.error = errorText(error) }
                }
            }
        ))
    }
}

/// Rename, change what's shared, pick who's in it, or leave.
struct GroupManageView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var group: CircleInfo
    var changed: () async -> Void
    @State private var name: String
    @State private var members: [FamilyMember] = []
    @State private var error: String?
    @State private var confirmLeave = false
    @State private var removing: FamilyMember?
    private var isAdmin: Bool { app.isDemo || app.profile?.isAdmin == true }

    init(group: CircleInfo, changed: @escaping () async -> Void) {
        _group = State(initialValue: group)
        _name = State(initialValue: group.name)
        self.changed = changed
    }

    var body: some View {
        Form {
            Section("Group name") {
                TextField("Name", text: $name)
                    .submitLabel(.done)
                    .onSubmit { save(name: name) }
            }
            Section {
                Picker("What they see", selection: Binding(
                    get: { group.sharing ?? "full" },
                    set: { save(sharing: $0) }
                )) {
                    Text("Everything").tag("full")
                    Text("Live location only").tag("light")
                }
                if let ends = group.endsAt {
                    LabeledContent("Ends", value: ends.formatted(date: .abbreviated, time: .shortened))
                    Button("Keep this group (don't end it)") { save(endsAt: .some(nil)) }
                }
            } footer: {
                Text("\"Everything\" includes the day's history and driving reports. If someone is in two groups, they see the most that either group allows.")
            }
            Section {
                ForEach(members) { member in
                    HStack(spacing: 12) {
                        Toggle("", isOn: Binding(
                            get: { group.members.contains { $0.userId == member.userId } },
                            set: { setMember(member, in: $0) }
                        ))
                        .labelsHidden()
                        .tint(Color.brand)
                        .disabled(member.isYou)
                        memberLabel(member)
                        Spacer(minLength: 0)
                        if !member.isYou && isAdmin {
                            Button {
                                removing = member
                            } label: {
                                Image(systemName: "trash.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 30, height: 30)
                                    .background(Color.red, in: Circle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(member.name)")
                        }
                    }
                    .opacity(group.members.contains { $0.userId == member.userId } ? 1 : 0.55)
                }
            } header: {
                Text("People")
            } footer: {
                Text(isAdmin
                    ? "The switch shows or hides someone in this group. The red button removes them completely: they leave every group and stop seeing everyone."
                    : "The switch shows or hides someone in this group.")
            }
            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
            Section {
                Button("Leave this group", role: .destructive) { confirmLeave = true }
            }
        }
        .settingsLook()
        .navigationTitle("Group management")
        .fontDesign(.default)
        .task { members = (try? await app.members()) ?? [] }
        .onDisappear { save(name: name) }
        .confirmationDialog(
            "Remove \(removing?.name ?? "them") completely?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { member in
            Button("Remove \(member.name)", role: .destructive) {
                Task {
                    do {
                        try await app.removeFromFamily(member)
                        members.removeAll { $0.userId == member.userId }
                        group = CircleInfo(id: group.id, name: group.name, members: group.members.filter { $0.userId != member.userId }, sharing: group.sharing, endsAt: group.endsAt)
                        await changed()
                    } catch { self.error = errorText(error) }
                }
            }
        } message: { member in
            Text("\(member.name) leaves every group, their phone stops sharing, and they won't see anyone anymore. You can invite them again later.")
        }
        .confirmationDialog("Leave \(group.name)?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) {
                Task {
                    do {
                        try await app.leaveCircle(group)
                        await changed()
                        dismiss()
                    } catch { self.error = errorText(error) }
                }
            }
        } message: {
            Text("You stay in the family. You just won't be in this group anymore.")
        }
    }

    private func memberLabel(_ member: FamilyMember) -> some View {
        HStack(spacing: 10) {
            PersonAvatar(driver: member.asDriver, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(member.isYou ? "\(member.name) (you)" : member.name)
                let role = [member.role, member.isAdmin ? "Admin" : nil].compactMap { $0 }.joined(separator: " · ")
                if !role.isEmpty {
                    Text(role).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func setMember(_ member: FamilyMember, in inGroup: Bool) {
        Task {
            do {
                group = try await app.setCircleMember(group, member: member, inCircle: inGroup)
                await changed()
            } catch { self.error = errorText(error) }
        }
    }

    private func save(name: String? = nil, sharing: String? = nil, endsAt: Date?? = nil) {
        let newName = (name ?? group.name).trimmingCharacters(in: .whitespaces)
        if name != nil && (newName.isEmpty || newName == group.name) { return }
        Task {
            do {
                group = try await app.saveCircle(id: group.id, name: newName, sharing: sharing, endsAt: endsAt)
                await changed()
            } catch { self.error = errorText(error) }
        }
    }
}
