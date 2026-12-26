import CloudKit
import Foundation
import CoreLocation
import Observation
import SwiftData
import UIKit
import UserNotifications

/// Everything the screens share. The garage on this phone always works on its
/// own; a family server is optional and adds family tracking on top.
/// (iCloud family sharing comes later, with the developer account.)
@MainActor
@Observable
final class AppModel {
    enum Phase { case starting, welcome, ready }

    /// What a sign-in QR code holds: garagetracker://pair?server=...&code=...
    struct PairLink: Equatable {
        let server: URL
        let code: String
    }

    var phase: Phase = .starting
    private(set) var isDemo = false
    private(set) var serverURL: URL?
    private(set) var client: APIClient?

    private(set) var live = LiveResponse(positions: [], serverTime: Date(), drivers: [:], people: [])
    private(set) var vehicles: [GarageVehicle] = []
    private(set) var profile: Profile?
    /// "Connected to garage.example.com", shown briefly after connecting.
    var connectedMessage: String?
    /// Saved places (Home, Work...) from the family server.
    private(set) var places: [Place] = []
    private(set) var lastRefresh: Date?
    private(set) var refreshError: String?
    private(set) var trackerVin: String?

    /// Your own map icon (on this phone; also on the family server when connected).
    private(set) var myMapIcon: UIImage? = MyMapIcon.load()
    /// Your profile photo, kept on this phone too.
    private(set) var myPhoto: UIImage? = MyPhoto.load()

    /// A QR code or link that arrived while the app was open or launching.
    var pendingPair: PairLink?

    let tracking = TrackingService()
    let drive = DriveService()
    let safety = SafetyCenter()
    /// Family sharing through iCloud, used whenever there's no server.
    @ObservationIgnored let cloud = CloudFamily()

    /// The garage on this phone, and a throwaway one for Demo mode.
    @ObservationIgnored let localStore = LocalStore.main()
    @ObservationIgnored private(set) var demoStore = LocalStore.memory()

    var store: ModelContainer { isDemo ? demoStore : localStore }

    /// Signed in to your own server (optional)?
    var isConnected: Bool { client != nil }
    /// Family features work: through iCloud, your own server, or the demo.
    var hasFamily: Bool { true }
    /// Sharing through iCloud (no server)?
    var usesCloud: Bool { !isDemo && client == nil }

    @ObservationIgnored private let images = NSCache<NSString, UIImage>()
    private var defaults: UserDefaults { .standard }

    private enum Key {
        static let server = "server.url"
        static let demo = "demo.on"
        static let deviceId = "app.deviceId"
        static let trackerId = "tracker.deviceId"
        static let trackerVin = "tracker.vin"
        static let deviceKey = "app.deviceKey"
        static let trackerIdentifier = "tracker.identifier"
        static let onboarded = "app.onboarded"
    }

    // MARK: - Starting up

    func start() {
        guard phase == .starting else { return }
        // For automated screenshots: "-demo" opens the demo, "-welcome" the first screen.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-welcome") {
            for key in [Key.server, Key.demo, Key.onboarded] { defaults.removeObject(forKey: key) }
            phase = .welcome
            return
        }
        tracking.extraItems = { [weak self] in self?.drive.telemetryItems() ?? [] }
        safety.app = self
        drive.onPossibleCrash = { [weak self] spot in self?.safety.possibleCrash(at: spot) }
        tracking.onLocation = { [weak self] location in
            guard let self, self.usesCloud else { return }
            Task { await self.cloud.publish(location, sharing: self.profile?.shareLocation ?? true) }
        }
        drive.onTripSaved = { [weak self] trip in
            guard let self else { return }
            Task { await self.upload(trip) }
        }
        if arguments.contains("-demo") || defaults.bool(forKey: Key.demo) {
            enterDemo()
            return
        }
        if let text = defaults.string(forKey: Key.server), let url = URL(string: text),
           let key = Keychain.get(Key.deviceKey) {
            serverURL = url
            client = APIClient(server: url, deviceKey: key)
            trackerVin = defaults.string(forKey: Key.trackerVin)
            defaults.set(true, forKey: Key.onboarded)
        }
        configureTracking()
        drive.attach(localStore.mainContext, demo: false)
        phase = defaults.bool(forKey: Key.onboarded) ? .ready : .welcome
        Task { await refresh() }
    }

    /// "Get started": use the app on this phone, no server.
    func startOnPhone() {
        defaults.set(true, forKey: Key.onboarded)
        if isDemo { leaveDemo() }
        tracking.configureCloud(true)
        drive.attach(localStore.mainContext, demo: false)
        Notifier.askPermission()
        phase = .ready
    }

    private func configureTracking() {
        tracking.configureCloud(!isDemo)
        guard let serverURL, let identifier = Keychain.get(Key.trackerIdentifier) else {
            tracking.configure(ingestURL: nil, identifier: nil)
            return
        }
        tracking.configure(ingestURL: Self.ingestURL(for: serverURL), identifier: identifier)
    }

    nonisolated static func ingestURL(for server: URL) -> URL? {
        URL(string: server.absoluteString + "/api/v1/traccar")
    }

    // MARK: - Pairing links

    nonisolated static func parsePairLink(_ url: URL) -> PairLink? {
        guard url.scheme?.lowercased() == "garagetracker",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        let query = parts.queryItems ?? []
        guard let serverText = query.first(where: { $0.name == "server" })?.value,
              let code = query.first(where: { $0.name == "code" })?.value, !code.isEmpty,
              let server = APIClient.normalize(serverText)
        else { return nil }
        return PairLink(server: server, code: code)
    }

    func open(_ url: URL) {
        if let link = Self.parsePairLink(url) {
            // An invite made in the demo opens the demo family.
            if link.server.host == "garage.example.com" {
                if !isDemo { startDemo() }
                selectedTab = .map
                return
            }
            pendingPair = link
            return
        }
        guard url.scheme == "garagetracker" else { return }
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        func query(_ name: String) -> String? { parts?.queryItems?.first { $0.name == name }?.value }
        let id = url.pathComponents.dropFirst().first
        switch url.host {
        case "person":
            selectedTab = .map
            if let id, let value = Int(id) { route = .person(value) }
        case "car":
            selectedTab = .garage
            if let id, let uuid = UUID(uuidString: id) { route = .car(uuid) }
        case "log":
            selectedTab = .garage
            route = .log(query("car").flatMap(UUID.init(uuidString:)), query("code"))
        case "fuel":
            selectedTab = .garage
            route = .fuel(query("car").flatMap(UUID.init(uuidString:)), scan: query("scan") == "1")
        case "document":
            selectedTab = .garage
            route = .document(query("car").flatMap(UUID.init(uuidString:)))
        case "addvehicle":
            selectedTab = .garage
            route = .addVehicle
        case "garage":
            selectedTab = .garage
        case "map":
            selectedTab = .map
        default:
            break
        }
    }

    /// Where a widget (or link) asked to go. The screen that shows it clears it.
    enum Route: Equatable {
        case person(Int)
        case car(UUID)
        case log(UUID?, String?)
        case fuel(UUID?, scan: Bool = false)
        case document(UUID?)
        case addVehicle
    }

    var route: Route?

    // MARK: - Signing in

    var deviceName: String { UIDevice.current.name }

    /// Check a typed address is a GarageTracker server that's ready for the app.
    func check(serverText: String) async throws -> URL {
        guard let url = APIClient.normalize(serverText) else {
            throw APIError(status: 0, message: "Type your server's address, like garage.example.com")
        }
        let info = try await APIClient.info(server: url)
        if info.apiVersion > 1 {
            throw APIError(status: 0, message: "Your server is newer than this app. Update GarageTracker from the App Store.")
        }
        if !info.signInReady {
            throw APIError(
                status: 0,
                message: "Sign-in is turned off on that server. On the website, open Settings, System, Authentication Mode, and choose Local. Then try again."
            )
        }
        return url
    }

    func signIn(server: URL, username: String, password: String) async throws {
        let client = APIClient(server: server, deviceKey: nil)
        let signed = try await client.login(username: username, password: password, deviceName: deviceName)
        await finishSignIn(server: server, client: client, signed: signed)
    }

    func pair(_ link: PairLink) async throws {
        _ = try await check(serverText: link.server.absoluteString)
        let client = APIClient(server: link.server, deviceKey: nil)
        let signed = try await client.pair(code: link.code, deviceName: deviceName)
        await finishSignIn(server: link.server, client: client, signed: signed)
    }

    private func finishSignIn(server: URL, client: APIClient, signed: SignedIn) async {
        Keychain.set(signed.deviceKey, for: Key.deviceKey)
        defaults.set(server.absoluteString, forKey: Key.server)
        defaults.set(signed.deviceId, forKey: Key.deviceId)
        defaults.set(false, forKey: Key.demo)
        defaults.set(true, forKey: Key.onboarded)
        if isDemo { leaveDemo() }
        drive.attach(localStore.mainContext, demo: false)
        isDemo = false
        serverURL = server
        self.client = client

        // This phone's own tracker, so it can share your location.
        if Keychain.get(Key.trackerIdentifier) == nil {
            let made: TrackerCreated? = try? await client.send(
                "POST", "/api/profile/me/trackers", body: ["label": "GarageTracker app (\(deviceName))"]
            )
            if let made {
                Keychain.set(made.identifier, for: Key.trackerIdentifier)
                defaults.set(made.deviceId, forKey: Key.trackerId)
            }
        }
        configureTracking()
        phase = .ready
        await refresh()
        let host = server.host() ?? server.absoluteString
        if let name = profile?.name, !name.isEmpty {
            connectedMessage = "Connected to \(host) as \(name)"
        } else {
            connectedMessage = "Connected to \(host)"
        }
    }

    func startDemo() {
        defaults.set(true, forKey: Key.demo)
        enterDemo()
    }

    private func enterDemo() {
        isDemo = true
        serverURL = nil
        client = nil
        tracking.configure(ingestURL: nil, identifier: nil)
        // Left last time: start the demo garage fresh. (Erasing it while it
        // was still on screen crashed, so it's done here instead.)
        if defaults.bool(forKey: "demo.reset") {
            demoStore = LocalStore.memory()
            LocalStore.eraseDemo()
            defaults.set(false, forKey: "demo.reset")
        }
        demoStore = LocalStore.demo()
        // Fill it with the made-up family's garage the first time only.
        let existing = (try? demoStore.mainContext.fetchCount(FetchDescriptor<Car>())) ?? 0
        if existing == 0 { DemoData.seed(demoStore.mainContext) }
        drive.attach(demoStore.mainContext, demo: true)
        profile = DemoData.profile
        vehicles = DemoData.vehicles
        live = DemoData.live()
        lastRefresh = Date()
        refreshError = nil
        phase = .ready
    }

    /// Leave the demo and go back to the first screen.
    func leaveDemo() {
        // The demo garage is wiped the next time the demo starts.
        defaults.set(true, forKey: "demo.reset")
        defaults.set(false, forKey: Key.demo)
        isDemo = false
        drive.attach(localStore.mainContext, demo: false)
        profile = nil
        vehicles = []
        live = LiveResponse(positions: [], serverTime: Date(), drivers: [:], people: [])
    }

    /// Disconnect from the family server. The garage on this phone stays.
    func signOut() async {
        if let client {
            if let tracker = defaults.string(forKey: Key.trackerId) {
                try? await client.sendNoContent("PUT", "/api/profile/me/trackers/\(tracker)/vehicle", body: ["vin": nil])
                try? await client.sendNoContent("DELETE", "/api/profile/me/trackers/\(tracker)")
            }
            let deviceId = defaults.integer(forKey: Key.deviceId)
            if deviceId > 0 { try? await client.sendNoContent("DELETE", "/api/app/devices/\(deviceId)") }
        }
        tracking.reset()
        Keychain.set(nil, for: Key.deviceKey)
        Keychain.set(nil, for: Key.trackerIdentifier)
        for key in [Key.server, Key.demo, Key.deviceId, Key.trackerId, Key.trackerVin] {
            defaults.removeObject(forKey: key)
        }
        let wasDemo = isDemo
        if wasDemo { leaveDemo() }
        client = nil
        serverURL = nil
        profile = nil
        vehicles = []
        live = LiveResponse(positions: [], serverTime: Date(), drivers: [:], people: [])
        trackerVin = nil
        places = []
        images.removeAllObjects()
        // Signed out: this phone stops sharing and goes back to the start.
        // The garage on this phone stays.
        tracking.configureCloud(false)
        defaults.set(false, forKey: Key.onboarded)
        phase = .welcome
    }

    /// Disconnect from your own server and go back to iCloud family sharing,
    /// without signing out of the app. The server keeps its own copy.
    func forgetServer() async {
        guard let client else { return }
        if let tracker = defaults.string(forKey: Key.trackerId) {
            try? await client.sendNoContent("PUT", "/api/profile/me/trackers/\(tracker)/vehicle", body: ["vin": nil])
            try? await client.sendNoContent("DELETE", "/api/profile/me/trackers/\(tracker)")
        }
        let deviceId = defaults.integer(forKey: Key.deviceId)
        if deviceId > 0 { try? await client.sendNoContent("DELETE", "/api/app/devices/\(deviceId)") }
        Keychain.set(nil, for: Key.deviceKey)
        Keychain.set(nil, for: Key.trackerIdentifier)
        for key in [Key.server, Key.deviceId, Key.trackerId, Key.trackerVin] {
            defaults.removeObject(forKey: key)
        }
        self.client = nil
        serverURL = nil
        vehicles = []
        live = LiveResponse(positions: [], serverTime: Date(), drivers: [:], people: [])
        trackerVin = nil
        places = []
        images.removeAllObjects()
        configureTracking()
        tracking.configureCloud(true)
        phase = .ready
        await refresh()
    }

    /// Erase everything GarageTracker keeps on this phone: the garage, trips,
    /// emergency contacts, settings and the map icon. Also disconnects from a
    /// family server first. (Apple asks apps to offer this.)
    func eraseEverything() async {
        if isConnected || isDemo { await signOut() }
        MyMapIcon.remove()
        myMapIcon = nil
        safety.eraseAll()
        let context = localStore.mainContext
        try? context.delete(model: Trip.self)
        try? context.delete(model: FuelEntry.self)
        try? context.delete(model: ServiceEntry.self)
        try? context.delete(model: ReminderItem.self)
        try? context.delete(model: Car.self)
        try? context.save()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        drive.speedingKmh = 128.75
        if let domain = Bundle.main.bundleIdentifier {
            defaults.removePersistentDomain(forName: domain)
        }
        isDemo = false
        drive.attach(localStore.mainContext, demo: false)
        phase = .welcome
    }

    // MARK: - Data

    func refresh() async {
        await safety.refresh()
        if isDemo {
            live = DemoData.live()
            if places.isEmpty { places = demoPlaces }
            lastRefresh = Date()
            return
        }
        guard let client else {
            await refreshCloud()
            return
        }
        do {
            async let liveCall: LiveResponse = client.get("/api/tracking/live")
            async let garageCall: Dashboard = client.get("/api/dashboard")
            async let profileCall: Profile = client.get("/api/profile/me")
            let (newLive, garage, me) = try await (liveCall, garageCall, profileCall)
            live = newLive
            vehicles = garage.vehicles
            profile = me
            if let saved: [Place] = try? await client.get("/api/places") { places = saved }
            lastRefresh = Date()
            refreshError = nil
            tracking.flush()
            await uploadPendingTrips()
            await GarageSync.run(client: client, context: localStore.mainContext)
        } catch let error as APIError where error.status == 401 {
            refreshError = "This phone was signed out of your server. Sign in again in Settings."
        } catch {
            refreshError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Load the family from iCloud.
    private func refreshCloud() async {
        await cloud.refresh()
        let me = cloud.myNumber ?? 0
        let sharing = defaults.object(forKey: "cloud.sharing") as? Bool ?? true
        profile = Profile(userId: me, name: cloud.myName, avatarUrl: nil, shareLocation: sharing,
                          markerStyle: defaults.string(forKey: MyLook.styleKey),
                          markerIcon: defaults.string(forKey: MyLook.iconKey),
                          markerColor: defaults.string(forKey: MyLook.colorKey),
                          isAdmin: true)
        live = LiveResponse(positions: [], serverTime: Date(), drivers: [:], people: cloud.people())
        places = cloud.places()
        lastRefresh = Date()
        refreshError = cloud.lastError
    }

    /// Start a family (a first group) in iCloud.
    func startFamily(named name: String, yourName: String) async throws {
        let trimmed = yourName.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { cloud.myName = trimmed }
        try await cloud.createGroup(named: name.isEmpty ? "Family" : name)
        tracking.setEnabled(true)
        await refresh()
    }

    /// Someone tapped an iCloud invite link to join a group.
    func acceptInvite(_ metadata: CKShare.Metadata) {
        Task {
            if isDemo { leaveDemo() }
            defaults.set(true, forKey: Key.onboarded)
            do {
                try await cloud.accept(metadata)
                tracking.setEnabled(true)
                connectedMessage = "You joined \(metadata.share[CKShare.SystemFieldKey.title] as? String ?? "the family")"
                phase = .ready
                await refresh()
            } catch {
                refreshError = CloudFamily.describe(error)
            }
        }
    }

    /// Change the name your family sees.
    func setName(_ name: String) async throws {
        let clean = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !clean.isEmpty else { return }
        if isDemo {
            profile?.name = clean
            return
        }
        if usesCloud {
            cloud.myName = clean
            profile?.name = clean
            if let spot = CLLocationManager().location {
                await cloud.publish(spot, force: true, sharing: profile?.shareLocation ?? true)
            }
            return
        }
        guard let client else { return }
        profile = try await client.send("PUT", "/api/profile/me/name", body: ["display_name": clean])
    }

    func setSharing(_ on: Bool) async throws {
        if isDemo {
            profile?.shareLocation = on
            return
        }
        if usesCloud {
            defaults.set(on, forKey: "cloud.sharing")
            profile?.shareLocation = on
            if let spot = CLLocationManager().location { await cloud.publish(spot, force: true, sharing: on) }
            return
        }
        guard let client else { return }
        profile = try await client.send("PUT", "/api/profile/me/sharing", body: ["share_location": on])
    }

    /// Let this phone also move a vehicle while you drive it (nil for none).
    func setTrackerVehicle(_ vin: String?) async throws {
        if isDemo {
            trackerVin = vin
            return
        }
        guard let client, let tracker = defaults.string(forKey: Key.trackerId) else {
            throw APIError(status: 0, message: "This phone isn't set up to share its location yet.")
        }
        let info: TrackerInfo = try await client.send(
            "PUT", "/api/profile/me/trackers/\(tracker)/vehicle", body: ["vin": vin]
        )
        trackerVin = info.vin
        defaults.set(info.vin, forKey: Key.trackerVin)
    }

    // MARK: - Driving reports

    /// Send a finished drive's safety numbers to the family server.
    func upload(_ trip: Trip) async {
        if usesCloud, !trip.uploaded, trip.end != nil {
            let first = cloud.myName.split(separator: " ").first.map(String.init) ?? "Someone"
            let distance = Units.miles ? String(format: "%.1f mi", trip.distanceKm / 1.609344) : String(format: "%.1f km", trip.distanceKm)
            await cloud.sendAlert(kind: "drive", title: "\(first) finished a drive", body: "\(distance) · score \(trip.score)", category: "drives")
            trip.uploaded = true
            return
        }
        guard let client, !isDemo, !trip.uploaded, let end = trip.end else { return }
        let iso = ISO8601DateFormatter()
        let body: [String: Any?] = [
            "client_id": trip.id.uuidString,
            "vin": (trip.car?.serverVIN ?? trip.car?.vin).flatMap { $0.isEmpty || $0.hasPrefix("DEMO") ? nil : $0 },
            "started_at": iso.string(from: trip.start),
            "ended_at": iso.string(from: end),
            "distance_km": min(5000, trip.distanceKm),
            "max_speed_kmh": min(400, trip.maxSpeedKmh),
            "hard_brakes": trip.hardBrakes,
            "rapid_accels": trip.rapidAccels,
            "speeding_seconds": Int(trip.speedingSeconds),
            "phone_seconds": Int(trip.phoneSeconds),
            "score": trip.score,
        ]
        do {
            try await client.sendNoContent("POST", "/api/driving/trips", body: body)
            trip.uploaded = true
            try? localStore.mainContext.save()
        } catch {
            // Tried again on the next refresh.
        }
    }

    private func uploadPendingTrips() async {
        let pending = (try? localStore.mainContext.fetch(FetchDescriptor<Trip>()))?.filter { !$0.uploaded && $0.end != nil } ?? []
        for trip in pending.prefix(20) { await upload(trip) }
    }

    /// A family member's driving report from the server.
    func drivingReport(userId: Int?) async -> DrivingReport? {
        if isDemo { return DrivingReport.demo }
        guard let client else { return nil }
        let path = userId.map { "/api/driving/report?user_id=\($0)" } ?? "/api/driving/report"
        return try? await client.get(path)
    }

    /// A person's route on a day, from the server.
    func history(userId: Int, date: Date) async -> [CLLocationCoordinate2D] {
        (await historyDay(userId: userId, date: date))?.points.map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        } ?? []
    }

    /// A person's route and stops for a day.
    func historyDay(userId: Int, date: Date) async -> HistoryDay? {
        if isDemo {
            let start = Calendar.current.startOfDay(for: date)
            // Two drives: to work in the morning, and home again after an errand.
            func drive(_ route: [[Double]], from: Double, to: Double) -> [HistoryDay.Point] {
                route.enumerated().map { i, p in
                    let t = start.addingTimeInterval((from + (to - from) * Double(i) / Double(max(1, route.count - 1))) * 3600)
                    return HistoryDay.Point(latitude: p[0], longitude: p[1], timestamp: t, speedKmh: 35 + Double((i * 17) % 40))
                }
            }
            let points = drive(DemoData.demoRoute, from: 7.5, to: 7.95) + drive(Array(DemoData.demoRoute.reversed()), from: 17.75, to: 18.2)
            let stops = [
                HistoryDay.Stop(latitude: DemoData.home.latitude, longitude: DemoData.home.longitude, startedAt: start, endedAt: start.addingTimeInterval(7.5 * 3600), placeName: "Home"),
                HistoryDay.Stop(latitude: 39.7905, longitude: -86.1580, startedAt: start.addingTimeInterval(8 * 3600), endedAt: start.addingTimeInterval(16.5 * 3600), placeName: "Work"),
                HistoryDay.Stop(latitude: 39.7930, longitude: -86.1380, startedAt: start.addingTimeInterval(17 * 3600), endedAt: start.addingTimeInterval(17.75 * 3600), placeName: nil),
                HistoryDay.Stop(latitude: DemoData.home.latitude, longitude: DemoData.home.longitude, startedAt: start.addingTimeInterval(18.2 * 3600), endedAt: min(Date(), start.addingTimeInterval(23.9 * 3600)), placeName: "Home"),
            ]
            return HistoryDay(points: points, stops: stops)
        }
        guard let client else { return nil }
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        let offset = -TimeZone.current.secondsFromGMT(for: date) / 60
        let path = "/api/tracking/history?user_id=\(userId)&date=\(day.string(from: date))&tz_offset_minutes=\(offset)"
        return try? await client.get(path)
    }

    /// Circles on the family server.
    // MARK: - Family management

    /// Whether this person can invite people and change family alert settings.
    var isFamilyAdmin: Bool { isDemo || (profile?.isAdmin ?? false) }

    @ObservationIgnored private var demoCircles: [CircleInfo] = [
        CircleInfo(id: 1, name: "Family", members: [CircleMember(userId: 1, name: "Alex Rivera"), CircleMember(userId: 2, name: "Sam Rivera"), CircleMember(userId: 3, name: "Jordan Rivera")]),
    ]
    @ObservationIgnored private var demoAlerts = FamilyAlertSettings(speedAlertKmh: 0, notifySafetyAlerts: true, notifyLowBattery: true)
    private var demoPlaces: [Place] {
        DemoData.places
    }
    @ObservationIgnored private var demoRemoved: Set<Int> = []
    private var demoMembers: [FamilyMember] {
        [
            FamilyMember(userId: 1, name: "Alex Rivera", avatarUrl: nil, isAdmin: true, isYou: true, shareLocation: true, phones: 1),
            FamilyMember(userId: 2, name: "Sam Rivera", avatarUrl: nil, isAdmin: false, isYou: false, shareLocation: true, phones: 1),
            FamilyMember(userId: 3, name: "Jordan Rivera", avatarUrl: nil, isAdmin: false, isYou: false, shareLocation: true, phones: 0),
        ].filter { !demoRemoved.contains($0.userId) }
    }

    private func requireClient() throws -> APIClient {
        guard let client else { throw APIError(status: 0, message: "Sign in to your family first, in Settings.") }
        return client
    }

    func loadPlaces() async {
        if isDemo { if places.isEmpty { places = demoPlaces }; return }
        guard let client else { places = []; return }
        if let saved: [Place] = try? await client.get("/api/places") { places = saved }
    }

    func savePlace(_ place: Place, isNew: Bool) async throws {
        if isDemo {
            var copy = place
            if isNew { copy.id = (places.map(\.id).max() ?? 0) + 1; places.append(copy) }
            else if let i = places.firstIndex(where: { $0.id == place.id }) { places[i] = copy }
            return
        }
        if usesCloud { try await cloud.savePlace(place); places = cloud.places(); return }
        let client = try requireClient()
        let body: [String: Any?] = [
            "name": place.name, "latitude": place.latitude, "longitude": place.longitude,
            "radius_m": place.radiusM, "notify": place.notify,
            "alert_days": place.alertDays,
            "alert_start_min": place.alertStartMin,
            "alert_end_min": place.alertEndMin,
        ]
        let _: Place = isNew
            ? try await client.send("POST", "/api/places", body: body)
            : try await client.send("PUT", "/api/places/\(place.id)", body: body)
        await loadPlaces()
    }

    func deletePlace(_ place: Place) async throws {
        if isDemo { places.removeAll { $0.id == place.id }; return }
        if usesCloud { try await cloud.deletePlace(place); places = cloud.places(); return }
        try await requireClient().sendNoContent("DELETE", "/api/places/\(place.id)")
        await loadPlaces()
    }

    func members() async throws -> [FamilyMember] {
        if isDemo { return demoMembers }
        if usesCloud { return cloud.members() }
        return try await requireClient().get("/api/app/members")
    }

    /// Take someone out of the family completely: every group, and they stop seeing everyone.
    func removeFromFamily(_ member: FamilyMember) async throws {
        if isDemo {
            demoRemoved.insert(member.userId)
            demoCircles = demoCircles.map { c in
                CircleInfo(id: c.id, name: c.name, members: c.members.filter { $0.userId != member.userId }, sharing: c.sharing, endsAt: c.endsAt)
            }
            return
        }
        if usesCloud {
            try await cloud.removeEverywhere(member.userId)
            await refresh()
            return
        }
        try await requireClient().sendNoContent("DELETE", "/api/app/members/\(member.userId)")
        await refresh()
    }

    // MARK: - Who gets mine

    private struct PicksOut: Decodable { let picks: [String: [Int]] }

    /// The people you picked to get one kind of your alerts (empty = everyone).
    func alertPicks(_ category: String) async -> [Int] {
        if isDemo { return AlertPicks.picks(for: "demo.\(category)") }
        if let client, let got: PicksOut = try? await client.get("/api/alerts/recipients") {
            let ids = got.picks[category] ?? []
            AlertPicks.set(ids, for: category)
            return ids
        }
        return AlertPicks.picks(for: category)
    }

    func saveAlertPicks(_ ids: [Int], for category: String) async throws {
        if isDemo { AlertPicks.set(ids, for: "demo.\(category)"); return }
        AlertPicks.set(ids, for: category)
        if let client {
            let _: PicksOut = try await client.send("PUT", "/api/alerts/recipients", body: ["picks": [category: ids]])
        }
    }

    /// Which group a new invite is for (the one you're looking at).
    var inviteGroup: Int?

    /// Invite someone new by name, or make a new join code for someone already in the family.
    func invite(name: String? = nil, userId: Int? = nil, role: String? = nil) async throws -> Invite {
        if isDemo {
            return Invite(userId: userId ?? 9, name: name ?? "Jordan Rivera", code: "DEMO2345", expiresIn: 172_800,
                          link: "https://www.icloud.com/share/0DemoRiveraFamily", groupName: "Rivera family")
        }
        if usesCloud {
            // An iCloud invite to your group (works until you remove them), plus
            // a short code that points at it, for typing in or reading aloud.
            let url = try await cloud.inviteLink(for: inviteGroup)
            let code = Self.makeInviteCode()
            let posted = (try? await CloudFamily.postInviteCode(code, link: url.absoluteString)) != nil
            let groups = cloud.circles()
            let group = groups.first { $0.id == inviteGroup }?.name ?? groups.first?.name
            return Invite(userId: userId ?? 0, name: name ?? "them", code: posted ? code : "", expiresIn: 172_800,
                          link: url.absoluteString, groupName: group)
        }
        var body: [String: Any?] = [:]
        if let name { body["name"] = name }
        if let userId { body["user_id"] = userId }
        if let role { body["role"] = role }
        if let inviteGroup { body["circle_id"] = inviteGroup }
        return try await requireClient().send("POST", "/api/app/invite", body: body)
    }

    /// Add someone who only has a cellular Apple Watch. Their watch shows a
    /// QR code (garagetracker://watch?id=…); this phone scans it and leaves
    /// the group's invite where only that watch knows to look. The watch
    /// picks it up, joins, and shares its location like a phone.
    func linkWatch(code: String, name: String) async throws {
        guard let url = URL(string: code), url.scheme == "garagetracker", url.host == "watch",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
              id.count >= 16
        else { throw WatchLinkError.notAWatchCode }
        if isDemo { return }
        let made = try await invite(name: name)
        guard let link = inviteLink(made) else { throw WatchLinkError.noInvite }
        try await CloudFamily.postWatchInvite(pairId: id, invite: link.absoluteString, name: name)
    }

    enum WatchLinkError: LocalizedError {
        case notAWatchCode, noInvite
        var errorDescription: String? {
            switch self {
            case .notAWatchCode: return "That isn't the code from GarageTracker on an Apple Watch. Open GarageTracker on the watch and scan the code it shows."
            case .noInvite: return "Couldn't make an invite for the watch. Try again in a moment."
            }
        }
    }

    /// Eight letters and numbers that are hard to mix up (no 0/O, 1/I/L).
    nonisolated static func makeInviteCode() -> String {
        let letters = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        return String((0..<8).map { _ in letters.randomElement()! })
    }

    /// Someone typed an invite code (no server): find that family's invite and join.
    func joinWithCode(_ text: String) async throws {
        let code = text.uppercased().filter { $0.isLetter || $0.isNumber }
        guard code.count == 8 else { throw CloudError("Invite codes are 8 letters and numbers, like ABCD-2345.") }
        if code == "DEMO2345" { startDemo(); return }
        guard let link = try await CloudFamily.lookupInviteCode(code), let url = URL(string: link) else {
            throw CloudError("That code didn't work. Check it, or ask them to send a new invite.")
        }
        let metadata = try await CKContainer(identifier: CloudFamily.containerID).shareMetadata(for: url)
        acceptInvite(metadata)
    }

    /// A link that opens nicely anywhere: a web page with the app's icon that
    /// hands off to the app (server), or the iCloud invite itself.
    func shareLink(_ invite: Invite) -> URL? {
        if let link = invite.link { return URL(string: link) }
        guard let server = isDemo ? URL(string: "https://garage.example.com") : serverURL else { return nil }
        var parts = URLComponents(url: server.appendingPathComponent("join"), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "code", value: invite.code)]
        if let group = invite.groupName { parts?.queryItems?.append(URLQueryItem(name: "name", value: group)) }
        return parts?.url
    }

    /// The link (and QR code) a family member opens to join.
    func inviteLink(_ invite: Invite) -> URL? {
        if let link = invite.link { return URL(string: link) }
        if invite.code.hasPrefix("https://") { return URL(string: invite.code) }
        guard let server = isDemo ? URL(string: "https://garage.example.com") : serverURL else { return nil }
        var parts = URLComponents()
        parts.scheme = "garagetracker"
        parts.host = "pair"
        parts.queryItems = [
            URLQueryItem(name: "server", value: server.absoluteString),
            URLQueryItem(name: "code", value: invite.code),
        ]
        return parts.url
    }

    func saveCircle(id: Int?, name: String, sharing: String? = nil, endsAt: Date?? = nil) async throws -> CircleInfo {
        if isDemo {
            if let id, let i = demoCircles.firstIndex(where: { $0.id == id }) {
                var next = CircleInfo(id: id, name: name, members: demoCircles[i].members)
                next.sharing = sharing ?? demoCircles[i].sharing
                next.endsAt = endsAt ?? demoCircles[i].endsAt
                demoCircles[i] = next
                return next
            }
            // A new group starts with just you; invite people into it.
            var made = CircleInfo(id: (demoCircles.map(\.id).max() ?? 0) + 1, name: name,
                                  members: [CircleMember(userId: 1, name: profile?.name ?? "Alex Rivera")])
            made.sharing = sharing
            made.endsAt = endsAt ?? nil
            demoCircles.append(made)
            return made
        }
        if usesCloud {
            if let id {
                try await cloud.renameGroup(id, to: name)
            } else {
                let made = try await cloud.createGroup(named: name)
                return cloud.circles().first { $0.id == made } ?? CircleInfo(id: made, name: name, members: [])
            }
            return cloud.circles().first { $0.id == id } ?? CircleInfo(id: id ?? 0, name: name, members: [])
        }
        let client = try requireClient()
        var body: [String: Any?] = ["name": name]
        if let sharing { body["sharing"] = sharing }
        if let endsAt { body.updateValue(endsAt.map { ISO8601DateFormatter().string(from: $0) }, forKey: "ends_at") }
        if let id { return try await client.send("PUT", "/api/circles/\(id)", body: body) }
        return try await client.send("POST", "/api/circles", body: body)
    }

    func leaveCircle(_ circle: CircleInfo) async throws {
        guard let me = profile?.userId else { return }
        if isDemo { demoCircles.removeAll { $0.id == circle.id }; return }
        if usesCloud { try await cloud.deleteOrLeave(circle.id); return }
        let _: CircleInfo = try await requireClient().send("DELETE", "/api/circles/\(circle.id)/members/\(me)", body: [:])
    }

    // MARK: - Tabs

    enum Tab: Hashable { case map, garage, drive }
    var selectedTab: Tab = .map

    // MARK: - Pets

    @ObservationIgnored private var demoPets: [Pet] = [Pet(id: 1, name: "Biscuit", kind: "dog", description: "Red collar with a bone tag")]
    @ObservationIgnored private var demoRoutines: [PetRoutine] = [
        PetRoutine(id: 1, petId: 1, title: "Morning walk", minute: 7 * 60, days: "1111111", notes: "", enabled: true),
        PetRoutine(id: 2, petId: 1, title: "Dinner", minute: 18 * 60, days: "1111111", notes: "1 cup of dry food", enabled: true),
    ]
    @ObservationIgnored private var demoItems: [TrackedItem] = [
        TrackedItem(id: 1, name: "Truck keys", icon: "keys", latitude: DemoData.home.latitude, longitude: DemoData.home.longitude, seenAt: Date().addingTimeInterval(-3600)),
    ]
    // Without a family server, pets, routines and items live on this phone.
    private var isLocalOnly: Bool { isDemo || client == nil }
    @ObservationIgnored private var localLoaded = false

    private func loadLocal() {
        localLoaded = true
        let d = UserDefaults.standard
        let decoder = JSONDecoder()
        demoPets = d.data(forKey: "local.pets").flatMap { try? decoder.decode([Pet].self, from: $0) } ?? []
        demoRoutines = d.data(forKey: "local.routines").flatMap { try? decoder.decode([PetRoutine].self, from: $0) } ?? []
        demoItems = d.data(forKey: "local.items").flatMap { try? decoder.decode([TrackedItem].self, from: $0) } ?? []
    }

    private func saveLocal() {
        guard !isDemo else { return }
        let d = UserDefaults.standard
        let encoder = JSONEncoder()
        d.set(try? encoder.encode(demoPets), forKey: "local.pets")
        d.set(try? encoder.encode(demoRoutines), forKey: "local.routines")
        d.set(try? encoder.encode(demoItems), forKey: "local.items")
    }

    private(set) var pets: [Pet] = []
    private(set) var items: [TrackedItem] = []

    func loadPetsAndItems() async {
        if isLocalOnly {
            if !isDemo && !localLoaded { loadLocal() }
            pets = demoPets
            items = demoItems
            return
        }
        guard let client else { return }
        if let found: [Pet] = try? await client.get("/api/pets") { pets = found }
        if let found: [TrackedItem] = try? await client.get("/api/items") { items = found }
    }

    private func petBody(_ pet: Pet) -> [String: Any?] {
        [
            "name": pet.name, "kind": pet.kind, "description": pet.description, "breed": pet.breed,
            "color": pet.color, "weight_kg": pet.weightKg, "sex": pet.sex, "birthday": pet.birthday,
        ]
    }

    @discardableResult
    func savePet(_ pet: Pet, isNew: Bool, photo: Data? = nil) async throws -> Pet {
        if isLocalOnly {
            var copy = pet
            if isNew { copy.id = (demoPets.map(\.id).max() ?? 0) + 1; demoPets.append(copy) }
            else if let i = demoPets.firstIndex(where: { $0.id == pet.id }) { demoPets[i] = copy }
            pets = demoPets
            saveLocal()
            return copy
        }
        let client = try requireClient()
        var saved: Pet = isNew
            ? try await client.send("POST", "/api/pets", body: petBody(pet))
            : try await client.send("PUT", "/api/pets/\(pet.id)", body: petBody(pet))
        if let photo, let jpeg = UIImage(data: photo)?.jpegData(compressionQuality: 0.85) {
            saved = try await client.upload("/api/pets/\(saved.id)/photo", file: jpeg, filename: "pet.jpg", mime: "image/jpeg")
        }
        await loadPetsAndItems()
        return saved
    }

    func deletePet(_ pet: Pet) async throws {
        if isLocalOnly { demoPets.removeAll { $0.id == pet.id }; pets = demoPets; saveLocal(); return }
        try await requireClient().sendNoContent("DELETE", "/api/pets/\(pet.id)")
        await loadPetsAndItems()
    }

    func setPetLost(_ pet: Pet, lost: Bool) async throws {
        if isLocalOnly {
            if let i = demoPets.firstIndex(where: { $0.id == pet.id }) { demoPets[i].lostSince = lost ? Date() : nil }
            pets = demoPets
            saveLocal()
            return
        }
        let client = try requireClient()
        if lost {
            let spot = await safety.currentLocation()
            let _: Pet = try await client.send("POST", "/api/pets/\(pet.id)/lost", body: [
                "latitude": spot?.coordinate.latitude, "longitude": spot?.coordinate.longitude,
            ])
        } else {
            let _: Pet = try await client.send("POST", "/api/pets/\(pet.id)/found", body: [:])
        }
        await loadPetsAndItems()
    }

    func routines(for pet: Pet) async -> [PetRoutine] {
        if isLocalOnly { return demoRoutines.filter { $0.petId == pet.id } }
        return (try? await requireClient().get("/api/pets/\(pet.id)/routines")) ?? []
    }

    func saveRoutine(_ routine: PetRoutine, isNew: Bool) async throws {
        if isLocalOnly {
            var copy = routine
            if isNew { copy.id = (demoRoutines.map(\.id).max() ?? 0) + 1; demoRoutines.append(copy) }
            else if let i = demoRoutines.firstIndex(where: { $0.id == routine.id }) { demoRoutines[i] = copy }
            saveLocal()
            return
        }
        let body: [String: Any?] = [
            "title": routine.title, "minute": routine.minute, "days": routine.days,
            "notes": routine.notes, "enabled": routine.enabled,
        ]
        let client = try requireClient()
        let _: PetRoutine = isNew
            ? try await client.send("POST", "/api/pets/\(routine.petId)/routines", body: body)
            : try await client.send("PUT", "/api/pets/\(routine.petId)/routines/\(routine.id)", body: body)
    }

    func deleteRoutine(_ routine: PetRoutine) async throws {
        if isLocalOnly { demoRoutines.removeAll { $0.id == routine.id }; saveLocal(); return }
        try await requireClient().sendNoContent("DELETE", "/api/pets/\(routine.petId)/routines/\(routine.id)")
    }

    // MARK: - Items

    @discardableResult
    func saveItem(_ item: TrackedItem, isNew: Bool) async throws -> TrackedItem {
        if isLocalOnly {
            var copy = item
            if isNew { copy.id = (demoItems.map(\.id).max() ?? 0) + 1; demoItems.append(copy) }
            else if let i = demoItems.firstIndex(where: { $0.id == item.id }) { demoItems[i] = copy }
            items = demoItems
            saveLocal()
            return copy
        }
        let client = try requireClient()
        let body: [String: Any?] = ["name": item.name, "icon": item.icon]
        let saved: TrackedItem = isNew
            ? try await client.send("POST", "/api/items", body: body)
            : try await client.send("PUT", "/api/items/\(item.id)", body: body)
        await loadPetsAndItems()
        return saved
    }

    func deleteItem(_ item: TrackedItem) async throws {
        if isLocalOnly { demoItems.removeAll { $0.id == item.id }; items = demoItems; saveLocal(); return }
        try await requireClient().sendNoContent("DELETE", "/api/items/\(item.id)")
        await loadPetsAndItems()
    }

    /// Mark where an item is (here and now), from this phone.
    func markItem(_ item: TrackedItem, at spot: CLLocationCoordinate2D) async throws {
        if isLocalOnly {
            if let i = demoItems.firstIndex(where: { $0.id == item.id }) {
                demoItems[i].latitude = spot.latitude
                demoItems[i].longitude = spot.longitude
                demoItems[i].seenAt = Date()
            }
            items = demoItems
            saveLocal()
            return
        }
        let _: TrackedItem = try await requireClient().send("POST", "/api/items/\(item.id)/here", body: [
            "latitude": spot.latitude, "longitude": spot.longitude,
        ])
        await loadPetsAndItems()
    }

    func itemTracker(_ item: TrackedItem) async throws -> ItemTrackerSetup {
        if isDemo { return ItemTrackerSetup(serverUrl: "https://garage.example.com/api/v1/traccar", identifier: "DEMO-TRACKER-1234") }
        let setup: ItemTrackerSetup = try await requireClient().send("POST", "/api/items/\(item.id)/tracker", body: [:])
        await loadPetsAndItems()
        return setup
    }

    // MARK: - Ringing

    /// Ring someone's phone. Returns the request's id, for stopping it.
    @discardableResult
    func ring(_ userId: Int) async throws -> Int? {
        if isDemo { return -1 }
        if usesCloud {
            if let problem = await cloud.sendAlert(kind: "ring", title: "Ring", category: "ring", to: [userId]) {
                throw CloudError(problem)
            }
            return cloud.myLatestRing()
        }
        let event: SafetyEvent = try await requireClient().send("POST", "/api/safety/ring", body: ["user_id": userId])
        return event.id
    }

    /// Stop a ring you started.
    func stopRing(_ id: Int?) async {
        guard let id, !isDemo else { return }
        if usesCloud {
            await cloud.resolve(id)
            return
        }
        let _: SafetyEvent? = try? await requireClient().send("POST", "/api/safety/events/\(id)/ok", body: [:])
    }

    // MARK: - Driving reports and suggestions

    func familyWeek(weeksAgo: Int) async -> FamilyWeek? {
        if isDemo { return DemoData.familyWeek(weeksAgo: weeksAgo) }
        guard let client else { return nil }
        return try? await client.get("/api/driving/family?weeks_ago=\(weeksAgo)")
    }

    func placeSuggestions() async -> [PlaceSuggestion] {
        if isDemo { return [PlaceSuggestion(latitude: 39.7860, longitude: -86.1450, days: 5, names: ["Sam Rivera"])] }
        guard let client else { return localPlaceSuggestions() }
        return (try? await client.get("/api/places/suggestions")) ?? []
    }

    /// Without a server: spots this phone's drives keep ending at (3 or more
    /// different days in the last 30) that aren't saved places yet.
    private func localPlaceSuggestions() -> [PlaceSuggestion] {
        let since = Date().addingTimeInterval(-30 * 86_400)
        let trips = (try? localStore.mainContext.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.start > since }))) ?? []
        var spots: [(coordinate: CLLocation, days: Set<Date>)] = []
        for trip in trips {
            guard trip.end != nil, let last = trip.route.last, last.count >= 2 else { continue }
            let here = CLLocation(latitude: last[0], longitude: last[1])
            let day = Calendar.current.startOfDay(for: trip.start)
            if let i = spots.firstIndex(where: { $0.coordinate.distance(from: here) < 150 }) {
                spots[i].days.insert(day)
            } else {
                spots.append((here, [day]))
            }
        }
        let saved = places.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        let me = profile?.name ?? "You"
        return spots
            .filter { spot in spot.days.count >= 3 && !saved.contains(where: { $0.distance(from: spot.coordinate) < 200 }) }
            .sorted { $0.days.count > $1.days.count }
            .prefix(3)
            .map { PlaceSuggestion(latitude: $0.coordinate.coordinate.latitude, longitude: $0.coordinate.coordinate.longitude, days: $0.days.count, names: [me]) }
    }

    func setCircleMember(_ circle: CircleInfo, member: FamilyMember, inCircle: Bool) async throws -> CircleInfo {
        if isDemo {
            guard let i = demoCircles.firstIndex(where: { $0.id == circle.id }) else { return circle }
            var list = demoCircles[i].members.filter { $0.userId != member.userId }
            if inCircle { list.append(CircleMember(userId: member.userId, name: member.name)) }
            demoCircles[i] = CircleInfo(id: circle.id, name: circle.name, members: list)
            return demoCircles[i]
        }
        if usesCloud {
            try await cloud.setHidden(circle.id, person: member.userId, hidden: !inCircle)
            return cloud.circles().first { $0.id == circle.id } ?? circle
        }
        let client = try requireClient()
        if inCircle {
            return try await client.send("POST", "/api/circles/\(circle.id)/members", body: ["user_id": member.userId])
        }
        return try await client.send("DELETE", "/api/circles/\(circle.id)/members/\(member.userId)", body: [:])
    }

    func deleteCircle(_ circle: CircleInfo) async throws {
        if isDemo { demoCircles.removeAll { $0.id == circle.id }; return }
        if usesCloud { try await cloud.deleteOrLeave(circle.id); return }
        try await requireClient().sendNoContent("DELETE", "/api/circles/\(circle.id)")
    }

    func alertSettings() async throws -> FamilyAlertSettings {
        if isDemo { return demoAlerts }
        return try await requireClient().get("/api/safety/settings")
    }

    func saveAlertSettings(_ settings: FamilyAlertSettings) async throws {
        if isDemo { demoAlerts = settings; return }
        let _: FamilyAlertSettings = try await requireClient().send("PUT", "/api/safety/settings", body: settings.body)
    }

    // MARK: - Privacy: pause, area only, guest links, who looked

    @ObservationIgnored private var demoPrivacy = PrivacyState()
    @ObservationIgnored private var demoLinks: [GuestLink] = []
    @ObservationIgnored private var demoRules: [ArrivalRule] = [
        ArrivalRule(id: 1, userId: 3, placeId: 3, kind: "arrive_by", days: "1111100", minute: 8 * 60, enabled: true, personName: "Jordan Rivera", placeName: "School"),
        ArrivalRule(id: 2, userId: 3, placeId: 1, kind: "be_at", days: "1111111", minute: 22 * 60, enabled: true, personName: "Jordan Rivera", placeName: "Home"),
    ]

    func privacyState() async throws -> PrivacyState {
        if isDemo { return demoPrivacy }
        return try await requireClient().get("/api/privacy/me")
    }

    /// what: "pause" or "area". minutes: 0 = stop now, -1 = until turned back on.
    func setPrivacy(_ what: String, minutes: Int) async throws -> PrivacyState {
        if isDemo {
            let until: Date? = minutes > 0 ? Date().addingTimeInterval(Double(minutes) * 60) : nil
            if what == "pause" {
                demoPrivacy.paused = minutes != 0
                demoPrivacy.pausedUntil = until
            } else {
                demoPrivacy.approximate = minutes != 0
                demoPrivacy.approxUntil = until
            }
            return demoPrivacy
        }
        let state: PrivacyState = try await requireClient().send("POST", "/api/privacy/me", body: ["what": what, "minutes": minutes])
        await refresh()
        return state
    }

    func whoLooked(days: Int = 7) async throws -> [LocationViewer] {
        if isDemo {
            return [
                LocationViewer(userId: 2, name: "Sam Rivera", avatarUrl: nil, lastAt: Date().addingTimeInterval(-600), times: 4),
                LocationViewer(userId: 3, name: "Jordan Rivera", avatarUrl: nil, lastAt: Date().addingTimeInterval(-7_200), times: 1),
            ]
        }
        return try await requireClient().get("/api/privacy/views?days=\(days)")
    }

    func guestLinks() async throws -> [GuestLink] {
        if isDemo { return demoLinks.filter { $0.expiresAt > Date() } }
        return try await requireClient().get("/api/privacy/links")
    }

    /// Make a guest link; returns it with the full web address to send.
    func makeGuestLink(hours: Double, label: String) async throws -> (GuestLink, URL) {
        if isDemo {
            let link = GuestLink(id: (demoLinks.map(\.id).max() ?? 0) + 1, label: label, createdAt: Date(), expiresAt: Date().addingTimeInterval(hours * 3600), path: "/share/demo")
            demoLinks.append(link)
            return (link, URL(string: "https://garage.example.com/share/demo")!)
        }
        let link: GuestLink = try await requireClient().send("POST", "/api/privacy/links", body: ["hours": hours, "label": label])
        guard let path = link.path, let server = serverURL,
              let url = URL(string: path, relativeTo: server)?.absoluteURL else {
            throw APIError(status: 0, message: "The server didn't send a link.")
        }
        return (link, url)
    }

    func stopGuestLink(_ link: GuestLink) async throws {
        if isDemo { demoLinks.removeAll { $0.id == link.id }; return }
        try await requireClient().sendNoContent("DELETE", "/api/privacy/links/\(link.id)")
    }

    // MARK: - Arrival and curfew alerts

    func arrivalRules() async throws -> [ArrivalRule] {
        if isDemo { return demoRules }
        return try await requireClient().get("/api/arrival-rules")
    }

    func saveArrivalRule(_ rule: ArrivalRule, isNew: Bool) async throws {
        if isDemo {
            var copy = rule
            copy.personName = (try? await members())?.first { $0.userId == rule.userId }?.name ?? rule.personName
            copy.placeName = places.first { $0.id == rule.placeId }?.name ?? rule.placeName
            if isNew {
                copy.id = (demoRules.map(\.id).max() ?? 0) + 1
                demoRules.append(copy)
            } else if let i = demoRules.firstIndex(where: { $0.id == rule.id }) {
                demoRules[i] = copy
            }
            return
        }
        let body: [String: Any?] = [
            "user_id": rule.userId, "place_id": rule.placeId, "kind": rule.kind,
            "days": rule.days, "minute": rule.minute, "enabled": rule.enabled,
        ]
        let _: ArrivalRule = isNew
            ? try await requireClient().send("POST", "/api/arrival-rules", body: body)
            : try await requireClient().send("PUT", "/api/arrival-rules/\(rule.id)", body: body)
    }

    func deleteArrivalRule(_ rule: ArrivalRule) async throws {
        if isDemo { demoRules.removeAll { $0.id == rule.id }; return }
        try await requireClient().sendNoContent("DELETE", "/api/arrival-rules/\(rule.id)")
    }

    func circles() async -> [CircleInfo] {
        if isDemo { return demoCircles }
        guard let client else { return cloud.circles() }
        return (try? await client.get("/api/circles")) ?? []
    }

    /// Use a picture as your map icon. Shown at your spot on the map, and to
    /// your family when a server is connected.
    func setMyMapIcon(_ data: Data) async throws {
        guard let png = MyMapIcon.save(data) else {
            throw APIError(status: 0, message: "That picture couldn't be read.")
        }
        myMapIcon = UIImage(data: png)
        if let client, !isDemo {
            profile = try await client.upload("/api/profile/me/marker-image", file: png, filename: "map-icon.png", mime: "image/png")
        }
    }

    /// Your profile photo: saved here, and sent to your family server.
    func setMyPhoto(_ data: Data) async throws {
        guard let jpeg = MyPhoto.save(data) else {
            throw APIError(status: 0, message: "That photo couldn't be read.")
        }
        myPhoto = UIImage(data: jpeg)
        if let client, !isDemo {
            profile = try await client.upload("/api/profile/me/avatar", file: jpeg, filename: "photo.jpg", mime: "image/jpeg")
        }
    }

    func removeMyPhoto() async {
        MyPhoto.remove()
        myPhoto = nil
        if let client, !isDemo {
            profile = try? await client.send("DELETE", "/api/profile/me/avatar", body: [:])
        }
    }

    /// How you look on the map, for your family server.
    func setMarker(style: String, icon: String, color: String?) async throws {
        guard let client, !isDemo else { return }
        profile = try await client.send("PUT", "/api/profile/me/marker", body: [
            "marker_style": style, "marker_icon": icon, "marker_color": color,
        ])
    }

    func removeMyMapIcon() async {
        MyMapIcon.remove()
        myMapIcon = nil
        if let client, !isDemo {
            profile = try? await client.send("DELETE", "/api/profile/me/marker-image", body: [:])
        }
    }

    /// The website address for something ("/vehicles/VIN"), to open in Safari.
    func webURL(_ path: String = "") -> URL? {
        guard let serverURL else { return nil }
        return URL(string: serverURL.absoluteString + path)
    }

    /// A photo from the server, signed in, cached for this run.
    func image(_ path: String?) async -> UIImage? {
        guard let path, !path.isEmpty, let client else { return nil }
        if let cached = images.object(forKey: path as NSString) { return cached }
        guard let data = try? await client.data(path), let image = UIImage(data: data) else { return nil }
        images.setObject(image, forKey: path as NSString)
        return image
    }

    // MARK: - Lookups for the screens

    func vehicle(_ vin: String) -> GarageVehicle? { vehicles.first { $0.vin == vin } }

    func position(_ vin: String) -> LivePosition? { live.positions.first { $0.vin == vin } }

    func driver(for vin: String) -> Driver? { live.drivers[vin] ?? position(vin)?.driver }

    /// People to draw on the map: always one icon per person, like Life360.
    var peopleOnMap: [LivePerson] { live.people }

    /// Vehicles to draw on their own: only ones away from their person (a car
    /// parked at home while they're at work). A car that's with its driver is
    /// just the person's icon.
    var vehiclesOnMap: [LivePosition] {
        live.positions.filter { ride in
            !live.people.contains { person in
                let together = CLLocationShim.distance(person.latitude, person.longitude, ride.latitude, ride.longitude) < 150
                return person.inVin == ride.vin || (together && driver(for: ride.vin)?.userId == person.driver.userId)
            }
        }
    }
}

/// Great-circle distance in meters, without making CLLocation objects.
enum CLLocationShim {
    static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = Double.pi / 180
        let dLat = (lat2 - lat1) * r
        let dLon = (lon2 - lon1) * r
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * r) * cos(lat2 * r) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(h)))
    }
}
