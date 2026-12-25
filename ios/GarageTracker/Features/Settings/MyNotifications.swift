import SwiftUI

/// What this phone gets notified about, for each kind and each person (like
/// Life360: every family member picks their own). Kept on this phone.
enum NotifyPrefs {
    struct Category: Identifiable, Hashable {
        let id: String
        let title: String
        let detail: String
        let symbol: String
        /// Whether "You" is in the list (your own drives, weather where you are).
        let includesYou: Bool
        let defaultOn: Bool
    }

    static let categories: [Category] = [
        Category(id: "places", title: "Places", detail: "When someone arrives at or leaves a saved place", symbol: "mappin.and.ellipse", includesYou: false, defaultOn: true),
        Category(id: "low_battery", title: "Low battery", detail: "When someone's phone battery is low", symbol: "battery.25percent", includesYou: false, defaultOn: true),
        Category(id: "drives", title: "Completed drives", detail: "When someone finishes a drive", symbol: "car.fill", includesYou: true, defaultOn: false),
        Category(id: "weather", title: "Severe weather", detail: "National Weather Service warnings where someone is", symbol: "cloud.bolt.rain.fill", includesYou: true, defaultOn: true),
        Category(id: "flights", title: "Flight landings", detail: "When someone's phone lands after a flight", symbol: "airplane.arrival", includesYou: false, defaultOn: true),
        Category(id: "quiet", title: "Phone gone quiet", detail: "When someone's phone stops checking in for hours", symbol: "moon.zzz.fill", includesYou: false, defaultOn: true),
    ]

    static func key(_ category: String, _ userId: Int) -> String { "notify.\(category).\(userId)" }

    static func isOn(_ category: String, _ userId: Int) -> Bool {
        let fallback = categories.first { $0.id == category }?.defaultOn ?? true
        return UserDefaults.standard.object(forKey: key(category, userId)) as? Bool ?? fallback
    }

    static func set(_ category: String, _ userId: Int, _ on: Bool) {
        UserDefaults.standard.set(on, forKey: key(category, userId))
    }

    /// "Ring my phone": who may make this phone ring.
    static func ringAllowed(from userId: Int) -> Bool {
        UserDefaults.standard.object(forKey: "ring.allowed.\(userId)") as? Bool
            ?? (UserDefaults.standard.object(forKey: "ring.allowed") as? Bool ?? true)
    }
}

/// One item from the server's family activity feed.
struct ActivityItem: Decodable {
    let id: String
    let category: String
    let userId: Int
    let name: String
    let title: String
    let body: String
    let at: Date

    enum CodingKeys: String, CodingKey {
        case id, category, name, title, body, at
        case userId = "user_id"
    }
}

/// Reads the family's activity and shows the notifications this phone wants.
@MainActor
enum ActivityNotifier {
    private static let lastKey = "activity.last"
    private static let seenKey = "activity.seen"

    static func check(_ app: AppModel) async {
        guard !app.isDemo, let me = app.profile?.userId else { return }
        let defaults = UserDefaults.standard
        let last = defaults.object(forKey: lastKey) as? Date
        let items: [ActivityItem]
        if app.usesCloud {
            items = app.cloud.activity(since: (last ?? Date()).addingTimeInterval(-120))
        } else {
            guard let client = app.client else { return }
            var path = "/api/activity"
            if let last {
                path += "?since=" + (ISO8601DateFormatter().string(from: last.addingTimeInterval(-120))
                    .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
            }
            guard let got: [ActivityItem] = try? await client.get(path) else { return }
            items = got
        }
        var seen = Set(defaults.stringArray(forKey: seenKey) ?? [])
        // The first time, just remember what's there; don't replay old news.
        if last != nil {
            for item in items where !seen.contains(item.id) && item.category != "safety" {
                let wants = item.userId == me
                    ? (NotifyPrefs.categories.first { $0.id == item.category }?.includesYou == true && NotifyPrefs.isOn(item.category, me))
                    : NotifyPrefs.isOn(item.category, item.userId)
                if wants {
                    Notifier.now(id: "activity-\(item.id)", title: item.title, body: item.body)
                }
            }
        }
        seen.formUnion(items.map(\.id))
        defaults.set(Array(seen.suffix(400)), forKey: seenKey)
        defaults.set(Date(), forKey: lastKey)
    }
}

/// Settings > Notifications: the kinds of notifications; tap one to choose
/// who you hear about.
struct MyNotificationsView: View {
    @Environment(AppModel.self) private var app
    let group: CircleInfo?
    @State private var members: [FamilyMember] = []

    var body: some View {
        List {
            Section {
                ForEach(NotifyPrefs.categories) { category in
                    NavigationLink {
                        NotifyCategoryView(category: category, groupName: group?.name ?? "Everyone", members: members)
                    } label: {
                        row(category.symbol, category.title, category.detail)
                    }
                }
            } header: {
                Text("Member notifications")
            } footer: {
                Text("Your choices are just for you. Everyone in the family picks their own.")
            }
            Section {
                NavigationLink {
                    RingPermissionView(groupName: group?.name ?? "Everyone", members: members)
                } label: {
                    row("speaker.wave.3.fill", "Ring my phone", "Who can make your phone ring loudly to help find it")
                }
            }
            Section {
                NavigationLink {
                    SafetySettingsView()
                } label: {
                    row("exclamationmark.triangle.fill", "SOS and crash alerts", "Always on. Each person picks who gets theirs")
                }
            }
            if app.profile?.isAdmin == true {
                Section {
                    NavigationLink {
                        NotificationsSettingsView()
                    } label: {
                        Label("Family-wide alerts (admin)", systemImage: "person.3.sequence.fill")
                    }
                } footer: {
                    Text("Turns a kind of alert off for the whole family, including your website and smart home alerts.")
                }
            }
        }
        .settingsLook()
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let all = (try? await app.members()) ?? []
            if let group {
                let ids = Set(group.members.map(\.userId))
                members = all.filter { ids.contains($0.userId) }
            } else {
                members = all
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.brand)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(17, .bold))
                Text(detail).font(.rounded(14)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// One kind of notification: a switch for each person.
struct NotifyCategoryView: View {
    let category: NotifyPrefs.Category
    let groupName: String
    let members: [FamilyMember]
    @State private var tick = 0

    private var shown: [FamilyMember] {
        members.filter { category.includesYou || !$0.isYou }
            .sorted { $0.isYou && !$1.isYou }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: category.symbol)
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Color.brand)
                        .frame(width: 58, height: 58)
                        .background(Color.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text(category.title).font(.rounded(24, .heavy))
                    Text(category.detail).font(.rounded(16)).foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }
            Section {
                if shown.count > 1 {
                    HStack {
                        Spacer()
                        Button("All off") { setAll(false) }.buttonStyle(.borderless)
                        Text("|").foregroundStyle(.secondary)
                        Button("All on") { setAll(true) }.buttonStyle(.borderless)
                    }
                    .font(.rounded(16, .bold))
                }
                ForEach(shown) { member in
                    Toggle(isOn: Binding(
                        get: { _ = tick; return NotifyPrefs.isOn(category.id, member.userId) },
                        set: { NotifyPrefs.set(category.id, member.userId, $0); tick += 1 }
                    )) {
                        HStack(spacing: 12) {
                            PersonAvatar(driver: member.asDriver, size: 44)
                            Text(member.isYou ? "You" : member.name).font(.rounded(17, .bold))
                        }
                    }
                }
                if shown.isEmpty {
                    Text("No one else is in this group yet.").foregroundStyle(.secondary)
                }
            } header: {
                Text("What I hear about")
            }
            WhoGetsMineSection(category: category.id, members: members)
        }
        .settingsLook()
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func setAll(_ on: Bool) {
        for member in shown { NotifyPrefs.set(category.id, member.userId, on) }
        tick += 1
    }
}

/// "Ring my phone": who may ring it.
struct RingPermissionView: View {
    let groupName: String
    let members: [FamilyMember]
    @State private var tick = 0

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "speaker.wave.3.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Color.brand)
                        .frame(width: 58, height: 58)
                        .background(Color.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text("Ring my phone").font(.rounded(24, .heavy))
                    Text("Let these people make your phone play a loud sound for 30 seconds, to help you find it.")
                        .font(.rounded(16)).foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }
            Section(groupName) {
                ForEach(members.filter { !$0.isYou }) { member in
                    Toggle(isOn: Binding(
                        get: { _ = tick; return NotifyPrefs.ringAllowed(from: member.userId) },
                        set: { UserDefaults.standard.set($0, forKey: "ring.allowed.\(member.userId)"); tick += 1 }
                    )) {
                        HStack(spacing: 12) {
                            PersonAvatar(driver: member.asDriver, size: 44)
                            Text(member.name).font(.rounded(17, .bold))
                        }
                    }
                }
            }
        }
        .settingsLook()
        .navigationTitle("Ring my phone")
        .navigationBarTitleDisplayMode(.inline)
    }
}


/// "Who gets mine": pick which people get this kind of your alerts.
/// Nobody picked means everyone in your groups does.
struct WhoGetsMineSection: View {
    @Environment(AppModel.self) private var app
    let category: String
    let members: [FamilyMember]
    @State private var picked: Set<Int> = []
    @State private var problem: String?

    private var others: [FamilyMember] { members.filter { !$0.isYou } }

    var body: some View {
        Section {
            ForEach(others) { member in
                Button {
                    if picked.contains(member.userId) { picked.remove(member.userId) } else { picked.insert(member.userId) }
                    Task { await save() }
                } label: {
                    HStack(spacing: 12) {
                        PersonAvatar(driver: member.asDriver, size: 36)
                        Text(member.name).font(.rounded(17, .semibold)).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: picked.isEmpty || picked.contains(member.userId) ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(picked.isEmpty ? Color.brand.opacity(0.45) : picked.contains(member.userId) ? Color.brand : Color.secondary)
                    }
                }
            }
            if others.isEmpty {
                Text("Invite someone first.").foregroundStyle(.secondary)
            }
            if let problem {
                Text(problem).foregroundStyle(Color.red)
            }
        } header: {
            Text("Who gets mine")
        } footer: {
            Text(picked.isEmpty
                 ? "Everyone in your groups gets these alerts about you. Tap people to send them only to those people."
                 : "Only the checked people get these alerts about you.")
        }
        .task { picked = Set(await app.alertPicks(category)) }
    }

    private func save() async {
        do {
            try await app.saveAlertPicks(Array(picked).sorted(), for: category)
            problem = nil
        } catch {
            problem = "Couldn't save that. Try again in a moment."
        }
    }
}
