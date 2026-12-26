import CloudKit
import CoreLocation
import UIKit

/// Family sharing through iCloud, with no server needed.
///
/// Each group is an iCloud zone owned by whoever made it and shared with
/// everyone in it (like a shared album). Inside it:
///   • "Info": the group's name and who's hidden in it.
///   • "Member": one per person, written only by that person: where they are,
///     battery, the place they're at, and how they look on the map.
///   • "Place": saved places, for everyone in the group.
///   • "Alert": SOS, crash, "I'm safe", arrivals, drives, low battery and ring
///     requests, each with the people the sender picked ("who gets mine").
/// Only the people in a group can read it; Apple can't read the locations
/// either, because they're stored as encrypted fields.
@MainActor
final class CloudFamily {
    static let containerID = "iCloud.com.pixlpirate.garagetracker"
    static let zonePrefix = "group-"

    private lazy var container = CKContainer(identifier: Self.containerID)

    /// Whether this copy of the app is set up for iCloud. Touching iCloud
    /// without it stops the app, so everything checks this first.
    static let isEntitled: Bool = {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["GT_CLOUD"] == "1"
        #else
        // App Store copies have no profile file and always have iCloud.
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>", range: start.lowerBound..<text.endIndex),
              let plistData = String(text[start.lowerBound..<end.upperBound]).data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any]
        else {
            return Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") == nil
        }
        let containers = entitlements["com.apple.developer.icloud-container-identifiers"] as? [String] ?? []
        return containers.contains { $0 == containerID || $0.hasSuffix("*") }
        #endif
    }()
    private var privateDB: CKDatabase { container.privateCloudDatabase }
    private var sharedDB: CKDatabase { container.sharedCloudDatabase }

    struct Group {
        let zoneID: CKRecordZone.ID
        let isOwner: Bool
        var share: CKShare?
        var records: [String: CKRecord] = [:]
        var token: CKServerChangeToken?

        var id: Int { CloudFamily.number(zoneID.zoneName) }
        var info: CKRecord? { records["info"] }
        var name: String { info?["name"] as? String ?? share?[CKShare.SystemFieldKey.title] as? String ?? "Family" }
        var hidden: Set<String> { Set(info?["hidden"] as? [String] ?? []) }
        var members: [CKRecord] { records.values.filter { $0.recordType == "Member" } }
        var places: [CKRecord] { records.values.filter { $0.recordType == "Place" } }
        var alerts: [CKRecord] { records.values.filter { $0.recordType == "Alert" } }
        var ownerName: String? { zoneID.ownerName == CKCurrentUserDefaultName ? nil : zoneID.ownerName }
    }

    private(set) var groups: [Group] = []
    /// Your iCloud user record name, the same in everyone's groups.
    private(set) var me: String?
    private(set) var available = false
    private(set) var lastError: String?
    /// Our numbers for people (the app uses whole numbers) back to iCloud names.
    private var names: [Int: String] = [:]
    private var lastPublished: Date?
    private var myPlace: String?

    // MARK: - Your details (kept on this phone)

    static let nameKey = "cloud.name"
    var myName: String {
        get { UserDefaults.standard.string(forKey: Self.nameKey) ?? UIDevice.current.name.replacingOccurrences(of: "’s iPhone", with: "") }
        set { UserDefaults.standard.set(newValue, forKey: Self.nameKey) }
    }
    var hasName: Bool { UserDefaults.standard.string(forKey: Self.nameKey) != nil }

    /// A whole number for an iCloud name (stable across launches).
    nonisolated static func number(_ text: String) -> Int {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return Int(hash & 0x3fff_ffff) + 1_000_000
    }

    func number(for recordName: String) -> Int {
        let n = Self.number(recordName)
        names[n] = recordName
        return n
    }

    func recordName(for number: Int) -> String? { names[number] }
    var myNumber: Int? { me.map { number(for: $0) } }

    // MARK: - Loading

    /// Check iCloud, then load every group. Safe to call often.
    func refresh() async {
        guard Self.isEntitled else {
            available = false
            lastError = "Family sharing through iCloud isn't available on this phone right now."
            return
        }
        do {
            guard try await container.accountStatus() == .available else {
                available = false
                lastError = "Sign in to iCloud in iPhone Settings to share with your family."
                return
            }
            available = true
            if me == nil { me = try await container.userRecordID().recordName }
            try await loadZones()
            await subscribeOnce()
            for i in groups.indices { try await fetchChanges(i) }
            lastError = nil
        } catch {
            lastError = Self.describe(error)
        }
    }

    /// Ask iCloud to ping this phone when anything in the family changes.
    private func subscribeOnce() async {
        guard !UserDefaults.standard.bool(forKey: "cloud.subscribed") else { return }
        for (db, id) in [(privateDB, "family-private"), (sharedDB, "family-shared")] {
            let subscription = CKDatabaseSubscription(subscriptionID: id)
            let info = CKSubscription.NotificationInfo()
            info.shouldSendContentAvailable = true
            subscription.notificationInfo = info
            _ = try? await db.modifySubscriptions(saving: [subscription], deleting: [])
        }
        UserDefaults.standard.set(true, forKey: "cloud.subscribed")
    }

    private func loadZones() async throws {
        let mine = try await privateDB.allRecordZones().filter { $0.zoneID.zoneName.hasPrefix(Self.zonePrefix) }
        let shared = try await sharedDB.allRecordZones()
        var next: [Group] = []
        for zone in mine {
            next.append(groups.first { $0.zoneID == zone.zoneID } ?? Group(zoneID: zone.zoneID, isOwner: true))
        }
        for zone in shared {
            next.append(groups.first { $0.zoneID == zone.zoneID } ?? Group(zoneID: zone.zoneID, isOwner: false))
        }
        groups = next
    }

    private func db(_ group: Group) -> CKDatabase { group.isOwner ? privateDB : sharedDB }

    private func fetchChanges(_ index: Int) async throws {
        var group = groups[index]
        var more = true
        while more {
            let changes = try await db(group).recordZoneChanges(inZoneWith: group.zoneID, since: group.token)
            for (_, result) in changes.modificationResultsByID {
                if case .success(let mod) = result {
                    if let share = mod.record as? CKShare {
                        group.share = share
                    } else {
                        group.records[mod.record.recordID.recordName] = mod.record
                    }
                }
            }
            for deletion in changes.deletions {
                group.records.removeValue(forKey: deletion.recordID.recordName)
            }
            group.token = changes.changeToken
            more = changes.moreComing
        }
        if let i = groups.firstIndex(where: { $0.zoneID == group.zoneID }) { groups[i] = group }
    }

    // MARK: - Groups

    @discardableResult
    func createGroup(named name: String) async throws -> Int {
        try await requireAccount()
        let zone = CKRecordZone(zoneName: Self.zonePrefix + UUID().uuidString)
        _ = try await privateDB.modifyRecordZones(saving: [zone], deleting: [])
        let info = CKRecord(recordType: "Info", recordID: .init(recordName: "info", zoneID: zone.zoneID))
        info["name"] = name
        info["hidden"] = [String]()
        let share = CKShare(recordZoneID: zone.zoneID)
        share[CKShare.SystemFieldKey.title] = name
        // Anyone you send the invite link to can join; you can remove them any time.
        share.publicPermission = .readWrite
        _ = try await privateDB.modifyRecords(saving: [info, share], deleting: [])
        groups.append(Group(zoneID: zone.zoneID, isOwner: true, share: share, records: ["info": info]))
        if let location = CLLocationManager().location { await publish(location) }
        return Self.number(zone.zoneID.zoneName)
    }

    func renameGroup(_ id: Int, to name: String) async throws {
        guard let i = groups.firstIndex(where: { $0.id == id }) else { return }
        let info = groups[i].info ?? CKRecord(recordType: "Info", recordID: .init(recordName: "info", zoneID: groups[i].zoneID))
        info["name"] = name
        var saving = [info]
        if groups[i].isOwner, let share = groups[i].share {
            share[CKShare.SystemFieldKey.title] = name
            saving.append(share)
        }
        _ = try await db(groups[i]).modifyRecords(saving: saving, deleting: [], savePolicy: .allKeys)
        groups[i].records["info"] = info
    }

    /// Show or hide someone in one group.
    func setHidden(_ id: Int, person: Int, hidden: Bool) async throws {
        guard let i = groups.firstIndex(where: { $0.id == id }), let who = recordName(for: person) else { return }
        let info = groups[i].info ?? CKRecord(recordType: "Info", recordID: .init(recordName: "info", zoneID: groups[i].zoneID))
        var list = Set(info["hidden"] as? [String] ?? [])
        if hidden { list.insert(who) } else { list.remove(who) }
        info["hidden"] = Array(list)
        _ = try await db(groups[i]).modifyRecords(saving: [info], deleting: [], savePolicy: .allKeys)
        groups[i].records["info"] = info
    }

    /// Delete a group you made, or leave one you were invited to.
    func deleteOrLeave(_ id: Int) async throws {
        guard let i = groups.firstIndex(where: { $0.id == id }) else { return }
        let group = groups[i]
        if group.isOwner {
            _ = try await privateDB.modifyRecordZones(saving: [], deleting: [group.zoneID])
        } else {
            _ = try await sharedDB.modifyRecordZones(saving: [], deleting: [group.zoneID])
        }
        groups.remove(at: i)
    }

    /// Take someone out of every group you made.
    func removeEverywhere(_ person: Int) async throws {
        guard let who = recordName(for: person) else { return }
        for i in groups.indices where groups[i].isOwner {
            var deleting: [CKRecord.ID] = []
            if let record = groups[i].records["member-\(who)"] { deleting.append(record.recordID) }
            var saving: [CKRecord] = []
            if let share = groups[i].share,
               let participant = share.participants.first(where: { $0.userIdentity.userRecordID?.recordName == who }) {
                share.removeParticipant(participant)
                saving.append(share)
            }
            guard !saving.isEmpty || !deleting.isEmpty else { continue }
            _ = try await privateDB.modifyRecords(saving: saving, deleting: deleting, savePolicy: .allKeys)
            groups[i].records.removeValue(forKey: "member-\(who)")
        }
    }

    /// The link to send someone so they can join.
    func inviteLink(for id: Int?) async throws -> URL {
        try await requireAccount()
        var index = groups.firstIndex { $0.id == id && $0.isOwner } ?? groups.firstIndex { $0.isOwner }
        if index == nil {
            _ = try await createGroup(named: "Family")
            index = groups.indices.last
        }
        guard let i = index else { throw CloudError("Couldn't make an invite.") }
        if groups[i].share == nil {
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: groups[i].zoneID)
            groups[i].share = try await privateDB.record(for: shareID) as? CKShare
        }
        if let url = groups[i].share?.url { return url }
        throw CloudError("Couldn't make an invite link. Try again in a moment.")
    }

    /// Someone tapped an invite link: join that group.
    func accept(_ metadata: CKShare.Metadata) async throws {
        try await requireAccount()
        _ = try await container.accept(metadata)
        await refresh()
        if let location = CLLocationManager().location { await publish(location) }
    }

    func canRemove(_ person: Int) -> Bool {
        guard let who = recordName(for: person), who != me else { return false }
        return groups.contains { $0.isOwner && $0.records["member-\(who)"] != nil }
    }

    // MARK: - Your location

    /// Write where you are into every group. Called for each useful new spot.
    func publish(_ location: CLLocation, force: Bool = false, sharing: Bool = true) async {
        guard available, let me, !groups.isEmpty else { return }
        if !force, let lastPublished, Date().timeIntervalSince(lastPublished) < 20 { return }
        lastPublished = Date()
        let here = placeName(at: location)
        if here != myPlace {
            if let old = myPlace { await sendAlert(kind: "left", title: "\(firstName(myName)) left \(old)", category: "places") }
            if let new = here { await sendAlert(kind: "arrived", title: "\(firstName(myName)) arrived at \(new)", category: "places") }
            myPlace = here
        }
        let battery = UIDevice.current.batteryLevel
        let look = UserDefaults.standard
        // Low battery: tell the family once per charge.
        if battery >= 0, battery < 0.15, UIDevice.current.batteryState == .unplugged {
            if !look.bool(forKey: "cloud.lowBatterySent") {
                look.set(true, forKey: "cloud.lowBatterySent")
                await sendAlert(kind: "low_battery", title: "\(firstName(myName))'s phone battery is low", body: "\(Int(battery * 100))%", category: "low_battery")
            }
        } else if battery > 0.3 {
            look.set(false, forKey: "cloud.lowBatterySent")
        }
        for i in groups.indices {
            let id = CKRecord.ID(recordName: "member-\(me)", zoneID: groups[i].zoneID)
            let record = groups[i].records[id.recordName] ?? CKRecord(recordType: "Member", recordID: id)
            record["user"] = me
            record["name"] = myName
            record.encryptedValues["lat"] = location.coordinate.latitude
            record.encryptedValues["lon"] = location.coordinate.longitude
            record["at"] = location.timestamp
            record["speed"] = location.speed >= 0 ? location.speed * 3.6 : 0
            record["battery"] = battery >= 0 ? Double(battery * 100) : nil
            record["place"] = here
            record["sharing"] = sharing ? 1 : 0
            record["markerStyle"] = look.string(forKey: MyLook.styleKey)
            record["markerIcon"] = look.string(forKey: MyLook.iconKey)
            record["markerColor"] = look.string(forKey: MyLook.colorKey)
            do {
                _ = try await db(groups[i]).modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
                groups[i].records[id.recordName] = record
            } catch {
                lastError = Self.describe(error)
            }
        }
    }

    private func placeName(at location: CLLocation) -> String? {
        places().first { place in
            CLLocation(latitude: place.latitude, longitude: place.longitude).distance(from: location) <= Double(max(place.radiusM, 75))
        }?.name
    }

    private func firstName(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }

    // MARK: - Reading the family

    /// Everyone's latest spot (one per person, newest wins).
    func people() -> [LivePerson] {
        var latest: [String: CKRecord] = [:]
        for group in groups {
            for record in group.members {
                guard let user = record["user"] as? String else { continue }
                let at = record["at"] as? Date ?? .distantPast
                if let old = latest[user], (old["at"] as? Date ?? .distantPast) >= at { continue }
                latest[user] = record
            }
        }
        return latest.compactMap { user, record in
            guard let lat = record.encryptedValues["lat"] as? Double,
                  let lon = record.encryptedValues["lon"] as? Double else { return nil }
            let at = record["at"] as? Date ?? .now
            let paused = (record["sharing"] as? Int ?? 1) == 0
            return LivePerson(
                driver: driver(user, record, seen: at),
                latitude: lat, longitude: lon, timestamp: at,
                speedKmh: record["speed"] as? Double,
                batteryPct: record["battery"] as? Double,
                atPlace: record["place"] as? String,
                inVin: nil,
                paused: paused ? true : nil
            )
        }
    }

    private func driver(_ user: String, _ record: CKRecord, seen: Date?) -> Driver {
        Driver(
            userId: number(for: user),
            name: record["name"] as? String ?? "Someone",
            avatarUrl: nil,
            markerColor: record["markerColor"] as? String,
            seenAt: seen,
            markerStyle: record["markerStyle"] as? String,
            markerIcon: record["markerIcon"] as? String
        )
    }

    func circles() -> [CircleInfo] {
        groups.map { group in
            let hidden = group.hidden
            let members = group.members.compactMap { record -> CircleMember? in
                guard let user = record["user"] as? String, !hidden.contains(user) else { return nil }
                return CircleMember(userId: number(for: user), name: record["name"] as? String ?? "Someone")
            }
            return CircleInfo(id: group.id, name: group.name, members: members.sorted { $0.name < $1.name })
        }
    }

    func members() -> [FamilyMember] {
        var seen: [String: FamilyMember] = [:]
        for group in groups {
            for record in group.members {
                guard let user = record["user"] as? String, seen[user] == nil else { continue }
                let ownerHere = group.isOwner ? user == me : user == group.ownerName
                seen[user] = FamilyMember(
                    userId: number(for: user),
                    name: record["name"] as? String ?? "Someone",
                    avatarUrl: nil,
                    isAdmin: ownerHere,
                    isYou: user == me,
                    shareLocation: (record["sharing"] as? Int ?? 1) == 1,
                    phones: 1
                )
            }
        }
        if let me, seen[me] == nil {
            seen[me] = FamilyMember(userId: number(for: me), name: myName, avatarUrl: nil, isAdmin: true, isYou: true, shareLocation: true, phones: 1)
        }
        return seen.values.sorted { ($0.isYou ? 0 : 1, $0.name) < ($1.isYou ? 0 : 1, $1.name) }
    }

    // MARK: - Places

    func places() -> [Place] {
        var byName: [String: Place] = [:]
        for group in groups {
            for record in group.places {
                let key = record.recordID.recordName
                guard byName[key] == nil,
                      let lat = record.encryptedValues["lat"] as? Double,
                      let lon = record.encryptedValues["lon"] as? Double else { continue }
                byName[key] = Place(
                    id: Self.number(key),
                    name: record["name"] as? String ?? "Place",
                    latitude: lat, longitude: lon,
                    radiusM: record["radius"] as? Int ?? 150,
                    notify: (record["notify"] as? Int ?? 1) == 1
                )
            }
        }
        return byName.values.sorted { $0.name < $1.name }
    }

    func savePlace(_ place: Place) async throws {
        try await requireAccount()
        if groups.isEmpty { _ = try await createGroup(named: "Family") }
        let key = existingPlaceKey(place.id) ?? "place-\(UUID().uuidString)"
        for i in groups.indices {
            let id = CKRecord.ID(recordName: key, zoneID: groups[i].zoneID)
            let record = groups[i].records[key] ?? CKRecord(recordType: "Place", recordID: id)
            record["name"] = place.name
            record.encryptedValues["lat"] = place.latitude
            record.encryptedValues["lon"] = place.longitude
            record["radius"] = place.radiusM
            record["notify"] = place.notify ? 1 : 0
            _ = try await db(groups[i]).modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            groups[i].records[key] = record
        }
    }

    func deletePlace(_ place: Place) async throws {
        guard let key = existingPlaceKey(place.id) else { return }
        for i in groups.indices where groups[i].records[key] != nil {
            _ = try await db(groups[i]).modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: key, zoneID: groups[i].zoneID)])
            groups[i].records.removeValue(forKey: key)
        }
    }

    private func existingPlaceKey(_ id: Int) -> String? {
        for group in groups { for record in group.places where Self.number(record.recordID.recordName) == id { return record.recordID.recordName } }
        return nil
    }

    // MARK: - Alerts ("who gets mine")

    /// Send an alert to the people you picked for its kind (everyone if nobody).
    @discardableResult
    func sendAlert(kind: String, title: String, body: String = "", category: String,
                   location: CLLocation? = nil, to people: [Int]? = nil) async -> String? {
        guard let me else { return "Sign in to iCloud to alert your family." }
        let picked = people ?? AlertPicks.picks(for: category)
        let recipients = picked.compactMap { recordName(for: $0) }
        let key = "alert-\(UUID().uuidString)"
        var failed: Error?
        for i in groups.indices {
            let record = CKRecord(recordType: "Alert", recordID: .init(recordName: key, zoneID: groups[i].zoneID))
            record["kind"] = kind
            record["category"] = category
            record["sender"] = me
            record["senderName"] = myName
            record["title"] = title
            record["body"] = body
            record["at"] = Date()
            record["to"] = recipients
            if let location {
                record.encryptedValues["lat"] = location.coordinate.latitude
                record.encryptedValues["lon"] = location.coordinate.longitude
            }
            do {
                // Tidy up your own alerts older than two days while you're here.
                let old = groups[i].alerts.filter {
                    ($0["sender"] as? String) == me && ($0["at"] as? Date ?? .now) < Date().addingTimeInterval(-2 * 86400)
                }.map(\.recordID)
                _ = try await db(groups[i]).modifyRecords(saving: [record], deleting: old, savePolicy: .allKeys)
                groups[i].records[key] = record
                for id in old { groups[i].records.removeValue(forKey: id.recordName) }
            } catch {
                failed = error
            }
        }
        if groups.isEmpty { return "You're not in a group yet." }
        return failed.map(Self.describe)
    }

    /// Mark one of your alerts as over ("I'm OK").
    func resolve(_ eventId: Int) async {
        for i in groups.indices {
            for record in groups[i].alerts where Self.number(record.recordID.recordName) == eventId {
                record["resolvedAt"] = Date()
                _ = try? await db(groups[i]).modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            }
        }
    }

    /// Alerts meant for you (or sent by you), newest first, one per alert.
    private func alertsForMe(since: Date) -> [CKRecord] {
        var byKey: [String: CKRecord] = [:]
        for group in groups {
            for record in group.alerts {
                let at = record["at"] as? Date ?? .distantPast
                guard at >= since else { continue }
                let to = record["to"] as? [String] ?? []
                let sender = record["sender"] as? String
                guard sender == me || to.isEmpty || (me.map(to.contains) ?? false) else { continue }
                byKey[record.recordID.recordName] = record
            }
        }
        return byKey.values.sorted { ($0["at"] as? Date ?? .distantPast) > ($1["at"] as? Date ?? .distantPast) }
    }

    func safetyEvents(hours: Double = 24) -> [SafetyEvent] {
        alertsForMe(since: Date().addingTimeInterval(-hours * 3600))
            .filter { ["sos", "crash", "checkin", "ring"].contains($0["kind"] as? String ?? "") }
            .map { record in
                let kind = record["kind"] as? String ?? "sos"
                // Ring requests say who they're for, the way the server does.
                let target = (record["to"] as? [String])?.first.map { number(for: $0) } ?? 0
                return SafetyEvent(
                    id: Self.number(record.recordID.recordName),
                    userId: number(for: record["sender"] as? String ?? ""),
                    name: record["senderName"] as? String ?? "Someone",
                    avatarUrl: nil,
                    kind: kind,
                    latitude: record.encryptedValues["lat"] as? Double,
                    longitude: record.encryptedValues["lon"] as? Double,
                    message: kind == "ring" ? "@\(target) ring" : record["body"] as? String ?? "",
                    createdAt: record["at"] as? Date ?? .now,
                    resolvedAt: record["resolvedAt"] as? Date
                )
            }
    }

    func activity(since: Date) -> [ActivityItem] {
        alertsForMe(since: since).compactMap { record in
            guard let category = record["category"] as? String, category != "ring" else { return nil }
            return ActivityItem(
                id: record.recordID.recordName,
                category: category,
                userId: number(for: record["sender"] as? String ?? ""),
                name: record["senderName"] as? String ?? "Someone",
                title: record["title"] as? String ?? "",
                body: record["body"] as? String ?? "",
                at: record["at"] as? Date ?? .now
            )
        }
    }

    /// The ring you sent most recently (its id).
    func myLatestRing() -> Int? {
        groups.flatMap(\.alerts)
            .filter { ($0["kind"] as? String) == "ring" && ($0["sender"] as? String) == me }
            .max { ($0["at"] as? Date ?? .distantPast) < ($1["at"] as? Date ?? .distantPast) }
            .map { Self.number($0.recordID.recordName) }
    }

    /// Ring requests for this phone since then.
    func rings(since: Date) -> [String] {
        alertsForMe(since: since).filter {
            ($0["kind"] as? String) == "ring" && ($0["sender"] as? String) != me
        }.map { $0["senderName"] as? String ?? "Someone" }
    }

    // MARK: - Helpers

    private func requireAccount() async throws {
        guard Self.isEntitled else { throw CloudError("Family sharing through iCloud isn't available on this phone right now.") }
        if !available { await refresh() }
        guard available else { throw CloudError(lastError ?? "Sign in to iCloud in iPhone Settings first.") }
    }

    static func describe(_ error: Error) -> String {
        if let error = error as? CloudError { return error.message }
        if let ck = error as? CKError {
            switch ck.code {
            case .notAuthenticated: return "Sign in to iCloud in iPhone Settings to share with your family."
            case .networkUnavailable, .networkFailure: return "No internet right now. It'll catch up when you're back online."
            case .quotaExceeded: return "Your iCloud storage is full."
            default: break
            }
        }
        return error.localizedDescription
    }
}

struct CloudError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// "Who gets mine": the people you picked for each kind of alert, kept on
/// this phone (and sent to your server too if you have one).
enum AlertPicks {
    static func key(_ category: String) -> String { "picks.\(category)" }
    static func picks(for category: String) -> [Int] {
        UserDefaults.standard.array(forKey: key(category)) as? [Int] ?? []
    }
    static func set(_ people: [Int], for category: String) {
        UserDefaults.standard.set(people, forKey: key(category))
    }


}

extension CloudFamily {
    /// A short code for an invite link, kept in the app's public database for
    /// two days so someone can type it in instead of tapping the link.
    static func postInviteCode(_ code: String, link: String) async throws {
        let db = CKContainer(identifier: containerID).publicCloudDatabase
        let record = CKRecord(recordType: "InviteCode", recordID: CKRecord.ID(recordName: "code-\(code)"))
        record["link"] = link as CKRecordValue
        record["expires"] = Date().addingTimeInterval(172_800) as CKRecordValue
        _ = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
    }

    static func lookupInviteCode(_ code: String) async throws -> String? {
        let db = CKContainer(identifier: containerID).publicCloudDatabase
        do {
            let record = try await db.record(for: CKRecord.ID(recordName: "code-\(code)"))
            guard (record["expires"] as? Date ?? .distantFuture) > Date() else { return nil }
            return record["link"] as? String
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    /// Leave a group invite for a watch to pick up, in the app's public
    /// database under a random id only that watch knows (from its QR code).
    /// The watch deletes it once it has joined; it's cleared after a day anyway.
    static func postWatchInvite(pairId: String, invite: String, name: String) async throws {
        let db = CKContainer(identifier: containerID).publicCloudDatabase
        let record = CKRecord(recordType: "WatchInvite", recordID: CKRecord.ID(recordName: "watch-\(pairId)"))
        record["invite"] = invite as CKRecordValue
        record["name"] = name as CKRecordValue
        record["expires"] = Date().addingTimeInterval(86_400) as CKRecordValue
        _ = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
    }
}
