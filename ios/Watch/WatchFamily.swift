import CloudKit
import CoreLocation
import Foundation
import Observation
import Security
import WatchKit

/// Someone on the family map, as the watch sees them.
struct WatchPerson: Identifiable, Hashable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
    let at: Date
    let place: String?
    let battery: Double?
    let paused: Bool
    let isMe: Bool

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
    var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        return parts.map { String($0.prefix(1)) }.joined().uppercased()
    }
    var whereText: String {
        if paused { return "Paused sharing" }
        if let place { return "At \(place)" }
        return "Updated " + at.formatted(.relative(presentation: .named))
    }
}

/// The watch's whole job: join a family, share where it is, show everyone,
/// and send SOS. Works with an iCloud family (the usual) or your own server.
@MainActor
@Observable
final class WatchFamily {
    enum Mode: String { case none, cloud, server }
    enum Phase: Equatable { case start, showingCode, joining, joined }

    static let containerID = "iCloud.com.pixlpirate.garagetracker"
    private let defaults = UserDefaults.standard
    private let container = CKContainer(identifier: WatchFamily.containerID)

    private(set) var mode: Mode
    var phase: Phase
    private(set) var people: [WatchPerson] = []
    private(set) var problem: String?
    private(set) var pairId: String
    var myName: String {
        get { defaults.string(forKey: "watch.name") ?? "Me" }
        set { defaults.set(newValue, forKey: "watch.name") }
    }
    var sharing: Bool {
        get { defaults.object(forKey: "watch.sharing") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "watch.sharing") }
    }

    let location = WatchLocation()
    private var me: String?
    private var zones: [CKRecordZone.ID] = []
    private var members: [CKRecordZone.ID: [CKRecord]] = [:]
    private var lastPublished: Date?
    private var server: APIClient?

    init() {
        let mode = Mode(rawValue: UserDefaults.standard.string(forKey: "watch.mode") ?? "") ?? .none
        self.mode = mode
        self.phase = mode == .none ? .start : .joined
        if let id = UserDefaults.standard.string(forKey: "watch.pairId") {
            pairId = id
        } else {
            pairId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            UserDefaults.standard.set(pairId, forKey: "watch.pairId")
        }
        location.onUpdate = { [weak self] spot in
            Task { await self?.publish(spot) }
        }
        if mode != .none { location.start() }
    }

    /// What the phone scans.
    var pairCode: String { "garagetracker://watch?id=\(pairId)" }

    // MARK: - Joining

    /// Show the code, then wait for a family phone to scan it.
    func waitForInvite() async {
        phase = .showingCode
        problem = nil
        let db = container.publicCloudDatabase
        let recordID = CKRecord.ID(recordName: "watch-\(pairId)")
        while phase == .showingCode && !Task.isCancelled {
            if let record = try? await db.record(for: recordID),
               let invite = record["invite"] as? String,
               (record["expires"] as? Date ?? .distantFuture) > Date() {
                if let name = record["name"] as? String, !name.isEmpty { myName = name }
                await join(invite)
                return
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private func join(_ invite: String) async {
        phase = .joining
        do {
            guard let url = URL(string: invite) else { throw WatchError("That invite didn't work. Try scanning again.") }
            if url.scheme == "garagetracker", url.host == "pair" {
                try await joinServer(url)
            } else {
                try await joinCloud(url)
            }
            defaults.set(mode.rawValue, forKey: "watch.mode")
            phase = .joined
            WKInterfaceDevice.current().play(.success)
            location.start()
            await refresh()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            phase = .start
            WKInterfaceDevice.current().play(.failure)
        }
    }

    private func joinCloud(_ url: URL) async throws {
        guard try await container.accountStatus() == .available else {
            throw WatchError("Sign in to iCloud on this watch first (Settings on the watch, or Family Setup on the iPhone that manages it).")
        }
        let metadata = try await container.shareMetadata(for: url, shouldFetchRootRecord: false)
        _ = try await container.accept(metadata)
        mode = .cloud
    }

    private func joinServer(_ url: URL) async throws {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let serverText = items.first(where: { $0.name == "server" })?.value,
              let server = URL(string: serverText),
              let code = items.first(where: { $0.name == "code" })?.value
        else { throw WatchError("That invite didn't work. Try scanning again.") }
        let client = APIClient(server: server, deviceKey: nil)
        let signed = try await client.pair(code: code, deviceName: "\(myName)'s Apple Watch")
        WatchKeychain.set(signed.deviceKey, for: "watch.deviceKey")
        defaults.set(server.absoluteString, forKey: "watch.server")
        let made: TrackerCreated = try await client.send(
            "POST", "/api/profile/me/trackers", body: ["label": "GarageTracker on Apple Watch"]
        )
        WatchKeychain.set(made.identifier, for: "watch.tracker")
        self.server = client
        mode = .server
    }

    /// Leave the family on this watch (the family can add it again any time).
    func leave() async {
        if mode == .cloud {
            for zone in zones {
                _ = try? await container.sharedCloudDatabase.modifyRecordZones(saving: [], deleting: [zone])
            }
        }
        location.stop()
        WatchKeychain.remove("watch.deviceKey")
        WatchKeychain.remove("watch.tracker")
        for key in ["watch.mode", "watch.server", "watch.pairId"] { defaults.removeObject(forKey: key) }
        pairId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        defaults.set(pairId, forKey: "watch.pairId")
        mode = .none
        people = []
        zones = []
        members = [:]
        server = nil
        phase = .start
    }

    // MARK: - Reading

    func refresh() async {
        switch mode {
        case .none: return
        case .cloud: await refreshCloud()
        case .server: await refreshServer()
        }
    }

    private func refreshCloud() async {
        do {
            if me == nil { me = try await container.userRecordID().recordName }
            let db = container.sharedCloudDatabase
            zones = try await db.allRecordZones().map(\.zoneID)
            var found: [CKRecordZone.ID: [CKRecord]] = [:]
            for zone in zones {
                var records: [CKRecord] = []
                var token: CKServerChangeToken?
                var more = true
                while more {
                    let changes = try await db.recordZoneChanges(inZoneWith: zone, since: token)
                    for (_, result) in changes.modificationResultsByID {
                        if case .success(let mod) = result, mod.record.recordType == "Member" { records.append(mod.record) }
                    }
                    token = changes.changeToken
                    more = changes.moreComing
                }
                found[zone] = records
            }
            members = found
            var latest: [String: CKRecord] = [:]
            for record in found.values.flatMap({ $0 }) {
                guard let user = record["user"] as? String else { continue }
                if let old = latest[user], (old["at"] as? Date ?? .distantPast) >= (record["at"] as? Date ?? .distantPast) { continue }
                latest[user] = record
            }
            people = latest.compactMap { user, record in
                guard let lat = record.encryptedValues["lat"] as? Double,
                      let lon = record.encryptedValues["lon"] as? Double else { return nil }
                return WatchPerson(
                    id: user,
                    name: record["name"] as? String ?? "Someone",
                    latitude: lat, longitude: lon,
                    at: record["at"] as? Date ?? .now,
                    place: record["place"] as? String,
                    battery: record["battery"] as? Double,
                    paused: (record["sharing"] as? Int ?? 1) == 0,
                    isMe: user == me
                )
            }
            .sorted { ($0.isMe ? 0 : 1, $0.name) < ($1.isMe ? 0 : 1, $1.name) }
            problem = nil
        } catch {
            problem = "Couldn't reach iCloud. Check the watch's connection."
        }
    }

    private func serverClient() -> APIClient? {
        if let server { return server }
        guard let text = defaults.string(forKey: "watch.server"), let url = URL(string: text),
              let key = WatchKeychain.get("watch.deviceKey") else { return nil }
        server = APIClient(server: url, deviceKey: key)
        return server
    }

    private func refreshServer() async {
        guard let client = serverClient() else { return }
        do {
            let data = try await client.data("/api/tracking/live")
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let list = object?["people"] as? [[String: Any]] ?? []
            let mine = await client.userId
            people = list.compactMap { row in
                guard let driver = row["driver"] as? [String: Any],
                      let lat = row["latitude"] as? Double, let lon = row["longitude"] as? Double else { return nil }
                let userId = driver["user_id"] as? Int ?? 0
                return WatchPerson(
                    id: String(userId),
                    name: driver["name"] as? String ?? "Someone",
                    latitude: lat, longitude: lon,
                    at: (row["timestamp"] as? String).flatMap(ServerDates.parse) ?? .now,
                    place: row["at_place"] as? String,
                    battery: row["battery_pct"] as? Double,
                    paused: row["paused"] as? Bool ?? false,
                    isMe: userId == mine
                )
            }
            .sorted { ($0.isMe ? 0 : 1, $0.name) < ($1.isMe ? 0 : 1, $1.name) }
            problem = nil
        } catch {
            problem = "Couldn't reach your family's server."
        }
    }

    // MARK: - Sharing where you are

    func publish(_ spot: CLLocation, force: Bool = false) async {
        guard mode != .none else { return }
        if !force, let lastPublished, Date().timeIntervalSince(lastPublished) < 30 { return }
        lastPublished = Date()
        let device = WKInterfaceDevice.current()
        device.isBatteryMonitoringEnabled = true
        let battery = device.batteryLevel
        switch mode {
        case .cloud:
            guard let me else { await refreshCloud(); return }
            let db = container.sharedCloudDatabase
            for zone in zones {
                let id = CKRecord.ID(recordName: "member-\(me)", zoneID: zone)
                let record = members[zone]?.first { $0.recordID == id } ?? CKRecord(recordType: "Member", recordID: id)
                record["user"] = me
                record["name"] = myName
                record.encryptedValues["lat"] = spot.coordinate.latitude
                record.encryptedValues["lon"] = spot.coordinate.longitude
                record["at"] = spot.timestamp
                record["speed"] = spot.speed >= 0 ? spot.speed * 3.6 : 0
                record["battery"] = battery >= 0 ? Double(battery * 100) : nil
                record["sharing"] = sharing ? 1 : 0
                record["markerIcon"] = "applewatch"
                _ = try? await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            }
        case .server:
            guard sharing, let text = defaults.string(forKey: "watch.server"),
                  let ingest = URL(string: text + "/api/v1/traccar"),
                  let identifier = WatchKeychain.get("watch.tracker"),
                  var parts = URLComponents(url: ingest, resolvingAgainstBaseURL: false) else { return }
            var items = [
                URLQueryItem(name: "id", value: identifier),
                URLQueryItem(name: "lat", value: String(format: "%.6f", spot.coordinate.latitude)),
                URLQueryItem(name: "lon", value: String(format: "%.6f", spot.coordinate.longitude)),
                URLQueryItem(name: "timestamp", value: String(Int(spot.timestamp.timeIntervalSince1970))),
                URLQueryItem(name: "accuracy", value: String(format: "%.0f", spot.horizontalAccuracy)),
            ]
            if spot.speed >= 0 { items.append(URLQueryItem(name: "speed", value: String(format: "%.2f", spot.speed * 1.943844))) }
            if battery >= 0 { items.append(URLQueryItem(name: "batt", value: String(format: "%.0f", battery * 100))) }
            parts.queryItems = items
            guard let url = parts.url else { return }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            _ = try? await URLSession.shared.data(for: request)
        case .none:
            break
        }
    }

    // MARK: - SOS

    /// Tell the family you need help, with where you are.
    func sendSOS() async -> Bool {
        let spot = await location.current()
        let first = myName.split(separator: " ").first.map(String.init) ?? "Someone"
        switch mode {
        case .cloud:
            guard let me else { return false }
            let db = container.sharedCloudDatabase
            let key = "alert-\(UUID().uuidString)"
            var sent = false
            for zone in zones {
                let record = CKRecord(recordType: "Alert", recordID: .init(recordName: key, zoneID: zone))
                record["kind"] = "sos"
                record["category"] = "safety"
                record["sender"] = me
                record["senderName"] = myName
                record["title"] = "\(first) needs help"
                record["body"] = "Sent from their Apple Watch"
                record["at"] = Date()
                record["to"] = [String]()
                if let spot {
                    record.encryptedValues["lat"] = spot.coordinate.latitude
                    record.encryptedValues["lon"] = spot.coordinate.longitude
                }
                if (try? await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)) != nil { sent = true }
            }
            return sent
        case .server:
            guard let client = serverClient() else { return false }
            do {
                try await client.sendNoContent("POST", "/api/safety/sos", body: [
                    "kind": "sos", "message": "Sent from their Apple Watch",
                    "latitude": spot?.coordinate.latitude, "longitude": spot?.coordinate.longitude,
                ])
                return true
            } catch {
                return false
            }
        case .none:
            return false
        }
    }
}

struct WatchError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Where the watch is, all day, kept light on the battery.
final class WatchLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var onUpdate: ((CLLocation) -> Void)?
    private(set) var last: CLLocation?
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 75
    }

    func start() {
        if manager.authorizationStatus == .notDetermined { manager.requestAlwaysAuthorization() }
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
    }

    func stop() { manager.stopUpdatingLocation() }

    /// One fresh spot (for SOS and background refreshes).
    func current() async -> CLLocation? {
        if let last, Date().timeIntervalSince(last.timestamp) < 60 { return last }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let spot = locations.last else { return }
        last = spot
        for c in waiting { c.resume(returning: spot) }
        waiting = []
        onUpdate?(spot)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        for c in waiting { c.resume(returning: last) }
        waiting = []
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse {
            manager.startUpdatingLocation()
        }
    }
}

/// The server sign-in key, kept in the watch's keychain.
enum WatchKeychain {
    static func set(_ value: String, for key: String) {
        remove(key)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func remove(_ key: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
    }
}
