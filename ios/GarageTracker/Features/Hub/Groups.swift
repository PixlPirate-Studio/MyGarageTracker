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
        let symbol: String
        var detail: String = ""
    }

    /// Adding someone who only has a cellular Apple Watch.
    enum WatchStep { case intro, install, scan, done }
    @State private var watchStep: WatchStep?
    @State private var watchError: String?
    @State private var watchWorking = false
    @State private var scanAttempt = 0

    static let roles: [Role] = [
        Role(id: "mom", title: "Mom", symbol: "figure.stand.dress", detail: "Mother or maternal guardian"),
        Role(id: "dad", title: "Dad", symbol: "figure.stand", detail: "Father or paternal guardian"),
        Role(id: "child", title: "Son, daughter or child", symbol: "figure.child", detail: "Kids, teens and dependents"),
        Role(id: "grandparent", title: "Grandparent", symbol: "figure.walk", detail: "Grandmother or grandfather"),
        Role(id: "partner", title: "Partner or spouse", symbol: "heart.fill", detail: "Husband, wife or significant other"),
        Role(id: "friend", title: "Friend", symbol: "person.2.fill", detail: "A friend or close contact"),
        Role(id: "other", title: "Someone else", symbol: "person.fill", detail: "Extended family, sitter or other"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: watchStep != nil ? "Apple Watch" : invite == nil ? "Add to Group" : "Add a person") {
                if watchStep != nil && watchStep != .done { withAnimation(.snappy) { watchStep = nil } } else { dismiss() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let watchStep {
                        watchView(watchStep)
                    } else if let invite {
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
        .animation(.snappy, value: watchStep)
    }

    private var roleStep: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                    HStack(spacing: 12) {
                        Image(systemName: option.symbol)
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(Color.brand)
                            .frame(width: 51, height: 51)
                            .background(Color.brand.opacity(0.13), in: Circle())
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
            Button("Skip for now") { role = Role(id: "", title: "", symbol: "") }
                .font(.rounded(14, .medium))
                .foregroundStyle(Color.navy.opacity(0.8))
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
        }
    }

    private func nameStep(_ role: Role) -> some View {
        VStack(alignment: .leading, spacing: 10) {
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

    private func codeStep(_ invite: Invite) -> some View {
        InvitePanel(invite: invite, onWatch: { watchStep = .intro }, onDone: { dismiss() })
    }

    // MARK: Apple Watch

    private var firstName: String {
        let n = (invite?.name ?? name).split(separator: " ").first.map(String.init) ?? ""
        return n.isEmpty || n == "them" ? "them" : n
    }

    @ViewBuilder private func watchView(_ step: WatchStep) -> some View {
        switch step {
        case .intro: watchIntro
        case .install: watchInstall
        case .scan: watchScan
        case .done: watchDone
        }
    }

    private func stepHeader(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(Color.brand)
                .frame(width: 104, height: 104)
                .background(Color.brand.opacity(0.12), in: Circle())
            Text(title).font(.hubTitle).multilineTextAlignment(.center)
            Text(text).font(.rounded(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private func pointRow(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.brand)
                .frame(width: 30, height: 30)
                .background(Color.brand.opacity(0.12), in: Circle())
            Text(text).font(.rounded(14)).foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
    }

    private var watchIntro: some View {
        VStack(spacing: 18) {
            stepHeader("applewatch", "Keep up with \(firstName) on an Apple Watch", "No iPhone needed. A cellular Apple Watch with GarageTracker puts \(firstName) on your family map.")
            VStack(alignment: .leading, spacing: 14) {
                pointRow("location.fill", "Their spot on the map, updated through the day")
                pointRow("bell.badge.fill", "Arrive and leave alerts for your places")
                pointRow("sos", "An SOS button on their wrist that alerts the family")
                pointRow("lock.fill", "Private like everything else here. Nothing is sold or shared.")
            }
            .padding(16)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text("You'll need a cellular Apple Watch with a data plan, set up through Family Setup or paired to an iPhone.")
                .font(.rounded(12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Get started") { watchStep = .install }
                .buttonStyle(.pill(.strong))
        }
    }

    private var watchInstall: some View {
        VStack(spacing: 18) {
            stepHeader("arrow.down.app.fill", "First, put GarageTracker on the watch", "")
            VStack(alignment: .leading, spacing: 14) {
                pointRow("1.circle.fill", "On the watch, open the App Store and search for GarageTracker.")
                pointRow("2.circle.fill", "Install it, then open it.")
                pointRow("3.circle.fill", "Tap \"Join a family\". The watch shows a QR code.")
            }
            .padding(16)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text("Using Family Setup? You can also install it from the Watch app on your iPhone, under their watch's App Store.")
                .font(.rounded(12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("I see the QR code") { watchError = nil; watchStep = .scan }
                .buttonStyle(.pill(.strong))
        }
    }

    private var watchScan: some View {
        VStack(spacing: 16) {
            Text("Scan the code on the watch").font(.hubTitle).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            Text("Hold your iPhone over the watch so the code fits in the box.")
                .font(.rounded(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            ZStack {
                if QRScannerView.isAvailable && !watchWorking {
                    QRScannerView { found in linkWatch(found) }
                        .id(scanAttempt)
                } else {
                    Color.black.opacity(0.85)
                    if watchWorking {
                        VStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text("Adding \(firstName)…").font(.rounded(13, .semibold)).foregroundStyle(.white)
                        }
                    } else {
                        Text("The camera isn't available.").font(.rounded(13)).foregroundStyle(.white)
                    }
                }
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(.white.opacity(0.9), style: StrokeStyle(lineWidth: 3, dash: [18, 10]))
                    .padding(40)
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            if let watchError {
                Text(watchError).font(.rounded(13, .semibold)).foregroundStyle(.red).multilineTextAlignment(.center)
                Button("Try again") { self.watchError = nil; scanAttempt += 1 }
                    .buttonStyle(.pill(.soft))
            }
        }
    }

    private var watchDone: some View {
        VStack(spacing: 18) {
            stepHeader("checkmark.circle.fill", "\(firstName.capitalized) is all set", "The watch joins your group in a moment. Leave GarageTracker open on it until their spot shows up on your map.")
            Button("Done") { dismiss() }
                .buttonStyle(.pill(.strong))
        }
    }

    private func linkWatch(_ code: String) {
        guard !watchWorking else { return }
        watchWorking = true
        watchError = nil
        Task {
            defer { watchWorking = false }
            do {
                try await app.linkWatch(code: code, name: invite?.name ?? name)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                watchStep = .done
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                watchError = errorText(error)
            }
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
                VStack(alignment: .leading, spacing: 12) {
                    Text("Name your group").font(.hubTitle)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Group name").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                        TextField("Like \"Family\"", text: $name)
                            .font(.rounded(16, .semibold))
                            .padding(13)
                            .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    FlowChips(options: suggestions, selected: name) { name = $0 }

                    Text("What do they see?").font(.rounded(16, .bold)).padding(.top, 8)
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
            HStack(spacing: 10) {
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
                            Text(group?.name ?? "Everyone").font(.rounded(16, .bold))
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
            VStack(alignment: .leading, spacing: 18) {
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
    @State private var removingEverywhere: FamilyMember?
    @State private var inviting = false
    private var isAdmin: Bool { app.isDemo || app.profile?.isAdmin == true }
    /// Only the people in this group (and you).
    private var inGroup: [FamilyMember] {
        members.filter { member in member.isYou || group.members.contains { $0.userId == member.userId } }
            .sorted { ($0.isYou ? 0 : 1, $0.name) < ($1.isYou ? 0 : 1, $1.name) }
    }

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
                ForEach(inGroup) { member in
                    HStack(spacing: 12) {
                        memberLabel(member)
                        Spacer(minLength: 0)
                        if !member.isYou {
                            Button {
                                removing = member
                            } label: {
                                Image(systemName: "minus")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                                    .background(Color.red, in: Circle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(member.name) from this group")
                        }
                    }
                }
                Button {
                    app.inviteGroup = group.id
                    inviting = true
                } label: {
                    Label("Invite someone to \(group.name)", systemImage: "person.badge.plus")
                        .foregroundStyle(Color.brand)
                }
            } header: {
                Text("People in this group")
            } footer: {
                Text("Only people in \(group.name) see each other here. Someone in another group only shows up if you invite them to this one too.")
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
        .sheet(isPresented: $inviting, onDismiss: { Task { await changed(); members = (try? await app.members()) ?? members } }) {
            AddPersonFlow()
        }
        .confirmationDialog(
            "Remove \(removing?.name ?? "them")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { member in
            Button("Remove from \(group.name)", role: .destructive) { setMember(member, in: false) }
            if isAdmin {
                Button("Remove from every group", role: .destructive) { removingEverywhere = member }
            }
        } message: { member in
            Text("Removing \(member.name) from \(group.name) keeps them in your other groups.")
        }
        .confirmationDialog(
            "Remove \(removingEverywhere?.name ?? "them") completely?",
            isPresented: Binding(get: { removingEverywhere != nil }, set: { if !$0 { removingEverywhere = nil } }),
            titleVisibility: .visible,
            presenting: removingEverywhere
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
