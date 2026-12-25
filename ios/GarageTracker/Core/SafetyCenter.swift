import CoreLocation
import UIKit
import Foundation
import MapKit
import Observation
import UserNotifications

/// A safety alert from the family server.
struct SafetyEvent: Decodable, Identifiable, Hashable {
    let id: Int
    let userId: Int
    let name: String
    let avatarUrl: String?
    let kind: String
    let latitude: Double?
    let longitude: Double?
    let message: String
    let createdAt: Date
    let resolvedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, name, kind, latitude, longitude, message
        case userId = "user_id"
        case avatarUrl = "avatar_url"
        case createdAt = "created_at"
        case resolvedAt = "resolved_at"
    }

    var isUrgent: Bool {
        (kind == "sos" || kind == "crash") && resolvedAt == nil && Date().timeIntervalSince(createdAt) < 6 * 3600
    }

    var title: String {
        switch kind {
        case "sos": return "\(name) needs help (SOS)"
        case "crash": return "\(name): possible crash"
        case "checkin": return "\(name) checked in"
        case "low_battery": return "\(name)'s phone battery is low"
        case "speeding": return "\(name) was speeding"
        case "ring": return "\(name) rang a phone"
        default: return name
        }
    }

    var symbol: String {
        switch kind {
        case "sos", "crash": return "exclamationmark.triangle.fill"
        case "checkin": return "mappin.and.ellipse"
        case "low_battery": return "battery.25percent"
        case "speeding": return "gauge.with.dots.needle.100percent"
        default: return "bell"
        }
    }

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return .init(latitude: latitude, longitude: longitude)
    }
}

/// Someone to text in an emergency (kept on this phone).
struct EmergencyContact: Codable, Hashable, Identifiable {
    var id: String { phone }
    let name: String
    let phone: String
}

/// SOS, crash alerts, check-ins and the family's safety alerts.
@MainActor
@Observable
final class SafetyCenter {
    private(set) var events: [SafetyEvent] = []
    private(set) var contacts: [EmergencyContact] = []
    /// A possible crash waiting for "I'm OK": when it happened.
    private(set) var crashAt: Date?
    private(set) var lastSent: SafetyEvent?

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored private var seen = Set<Int>()
    /// Someone in the family is ringing this phone (their name), so it can be found.
    var ringingFrom: String?
    /// Someone else's SOS or crash alert, shown full screen until you close it.
    var incomingSOS: SafetyEvent?
    /// "Jared is safe": their alert was cancelled.
    var safeNow: String?
    /// Alerts you've closed, so they don't open again.
    @ObservationIgnored private var closedAlerts: Set<Int> = Set(UserDefaults.standard.array(forKey: "sos.closed") as? [Int] ?? [])

    func closeIncoming() {
        if let id = incomingSOS?.id {
            closedAlerts.insert(id)
            UserDefaults.standard.set(Array(closedAlerts.suffix(200)), forKey: "sos.closed")
        }
        PhoneRinger.shared.stop()
        incomingSOS = nil
    }
    @ObservationIgnored private var crashTask: Task<Void, Never>?
    @ObservationIgnored private var lastCrashSpot: CLLocation?
    private let locator = OneShotLocation()

    static let crashWait: TimeInterval = 60

    init() {
        if let data = UserDefaults.standard.data(forKey: "safety.contacts"),
           let saved = try? JSONDecoder().decode([EmergencyContact].self, from: data) {
            contacts = saved
        }
    }

    var urgent: [SafetyEvent] { events.filter(\.isUrgent) }

    // MARK: - Contacts

    func addContact(_ contact: EmergencyContact) {
        guard !contacts.contains(contact) else { return }
        contacts.append(contact)
        saveContacts()
    }

    func removeContact(_ contact: EmergencyContact) {
        contacts.removeAll { $0 == contact }
        saveContacts()
    }

    /// Forget everything (used by "Erase everything on this phone").
    func eraseAll() {
        contacts = []
        events = []
        lastSent = nil
        seen.removeAll()
        saveContacts()
    }

    private func saveContacts() {
        UserDefaults.standard.set(try? JSONEncoder().encode(contacts), forKey: "safety.contacts")
    }

    /// The text for emergency contacts: who, what, roughly where (address),
    /// a map link, when, the phone's battery, and what to do.
    /// "🚨 SOS from Jared: I need help. I'm near 1415 Broad St, New Castle, IN
    /// (map: …). Sent 1:52 AM · battery 41%. If you can't reach me, call 911."
    func emergencyText(kind: String, at location: CLLocation?) async -> String {
        let first = app?.profile?.name.split(separator: " ").first.map(String.init)
        let what = kind == "crash" ? "I may have been in a car crash." : "I need help."
        var text = "🚨 \(kind == "crash" ? "Possible crash" : "SOS")\(first.map { " from \($0)" } ?? ""): \(what)"
        if let location {
            let place = await Self.addressLine(for: location)
            let c = location.coordinate
            let map = String(format: "https://maps.apple.com/?ll=%.5f,%.5f", c.latitude, c.longitude)
            text += place.map { " I'm near \($0) (map: \(map))." } ?? " My location: \(map)"
        }
        text += " Sent \(Date().formatted(date: .omitted, time: .shortened))"
        if let battery = Self.batteryPercent { text += " · battery \(battery)%" }
        text += ". If you can't reach me, call 911."
        return text
    }

    /// Where you are and how much battery is left, for the family alert:
    /// "Near 1415 Broad St, New Castle, IN · battery 41%".
    func sosNote(at location: CLLocation?) async -> String {
        var parts: [String] = []
        if let location, let place = await Self.addressLine(for: location) { parts.append("Near \(place)") }
        if let battery = Self.batteryPercent { parts.append("battery \(battery)%") }
        return parts.joined(separator: " · ")
    }

    static var batteryPercent: Int? {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        return level < 0 ? nil : Int((level * 100).rounded())
    }

    /// "1415 Broad St, New Castle, IN".
    static func addressLine(for location: CLLocation) async -> String? {
        guard let place = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
        let street = [place.subThoroughfare, place.thoroughfare].compactMap { $0 }.joined(separator: " ")
        let parts = [street.isEmpty ? place.name : street, place.locality, place.administrativeArea].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // MARK: - Sending

    func currentLocation() async -> CLLocation? {
        if let fix = app?.drive.lastFix, Date().timeIntervalSince(fix.timestamp) < 120 { return fix }
        return await locator.fetch()
    }

    /// Tell the family (through the server) that you need help.
    @discardableResult
    func sendSOS(kind: String = "sos", location: CLLocation? = nil, message: String = "") async -> String? {
        let spot: CLLocation?
        if let location { spot = location } else { spot = await currentLocation() }
        guard let app, let client = app.client, !app.isDemo else {
            return app?.isDemo == true ? nil : "No family server connected: text your emergency contacts or call 911."
        }
        do {
            let event: SafetyEvent = try await client.send(
                "POST", "/api/safety/sos",
                body: [
                    "kind": kind, "message": message,
                    "latitude": spot?.coordinate.latitude, "longitude": spot?.coordinate.longitude,
                ]
            )
            lastSent = event
            await refresh()
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? "Couldn't reach your server."
        }
    }

    func checkIn(message: String = "") async -> String? {
        guard let app, let client = app.client, !app.isDemo else {
            return app?.isDemo == true ? nil : "Check-ins go to your family server. Connect one in Settings."
        }
        let spot = await currentLocation()
        do {
            let _: SafetyEvent = try await client.send(
                "POST", "/api/safety/checkin",
                body: ["message": message, "latitude": spot?.coordinate.latitude, "longitude": spot?.coordinate.longitude]
            )
            await refresh()
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? "Couldn't reach your server."
        }
    }

    // MARK: - On my way

    /// Tell the family you're heading to a place, with when you'll get there.
    /// Returns an error to show, or nil when it was sent.
    func onMyWay(to place: Place, leaving: String? = nil) async -> String? {
        guard let app, let client = app.client, !app.isDemo else {
            return app?.isDemo == true ? nil : "This goes to your family server. Connect one in Settings."
        }
        let spot = await currentLocation()
        var message = leaving.map { "Left \($0), heading to \(place.name)" } ?? "On my way to \(place.name)"
        if let spot, let eta = await Self.travelTime(from: spot.coordinate, to: place.coordinate) {
            let arrive = Date().addingTimeInterval(eta).formatted(date: .omitted, time: .shortened)
            message += ", there about \(arrive) (\(Int((eta / 60).rounded())) min)"
        }
        do {
            let _: SafetyEvent = try await client.send(
                "POST", "/api/safety/checkin",
                body: ["message": message, "latitude": spot?.coordinate.latitude, "longitude": spot?.coordinate.longitude]
            )
            await refresh()
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? "Couldn't reach your server."
        }
    }

    /// Driving time from Apple Maps, in seconds.
    static func travelTime(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) async -> TimeInterval? {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to))
        request.transportType = .automobile
        return try? await MKDirections(request: request).calculateETA().expectedTravelTime
    }

    /// A drive just started: if it started at a place (not Home) and you've
    /// turned this on, tell the family when you'll be home.
    func driveStarted() async {
        guard FeatureFlag.onMyWay.isOn,
              UserDefaults.standard.bool(forKey: "onMyWay.auto"),
              let app, app.isConnected,
              let home = app.places.first(where: { $0.name.localizedCaseInsensitiveContains("home") }),
              let spot = await currentLocation() else { return }
        let here = CLLocation(latitude: spot.coordinate.latitude, longitude: spot.coordinate.longitude)
        guard let from = app.places.first(where: { place in
            place.id != home.id
                && here.distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude)) <= Double(place.radiusM) + 100
        }) else { return }
        _ = await onMyWay(to: home, leaving: from.name)
    }

    /// End your own SOS or crash alert.
    func imOK(_ event: SafetyEvent? = nil) async {
        guard let target = event ?? lastSent, let client = app?.client else { return }
        let _: SafetyEvent? = try? await client.send("POST", "/api/safety/events/\(target.id)/ok", body: [:])
        lastSent = nil
        await refresh()
    }

    // MARK: - Crash

    /// The phone felt a crash. Ask first; send the alert if nobody answers.
    func possibleCrash(at spot: CLLocation?) {
        guard crashAt == nil else { return }
        crashAt = Date()
        lastCrashSpot = spot
        let content = UNMutableNotificationContent()
        content.title = "Were you in a crash?"
        content.body = "Open GarageTracker and tap I'm OK, or your family is alerted in a minute."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "crash-check", content: content, trigger: nil))
        crashTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.crashWait))
            guard let self, !Task.isCancelled, self.crashAt != nil else { return }
            self.crashAt = nil
            let problem = await self.sendSOS(kind: "crash", location: self.lastCrashSpot)
            Notifier.now(
                id: "crash-sent",
                title: problem == nil ? "Your family was alerted" : "Crash alert not sent",
                body: problem ?? "Tap to tell them you're OK."
            )
        }
    }

    /// "I'm OK" before the countdown ends.
    func cancelCrash() {
        crashTask?.cancel()
        crashTask = nil
        crashAt = nil
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["crash-check"])
    }

    /// Ask for help now instead of waiting.
    func crashNeedHelp() async {
        crashTask?.cancel()
        crashTask = nil
        crashAt = nil
        _ = await sendSOS(kind: "crash", location: lastCrashSpot)
    }

    // MARK: - Family alerts

    func refresh() async {
        guard let app else { return }
        if app.isDemo {
            events = Self.demoEvents
            return
        }
        guard let client = app.client else {
            events = []
            return
        }
        guard let fresh: [SafetyEvent] = try? await client.get("/api/safety/events?hours=48") else { return }
        let myId = app.profile?.userId
        // A local notification for new urgent alerts about someone else.
        for event in fresh where event.isUrgent && event.userId != myId && !seen.contains(event.id) && !seen.isEmpty {
            Notifier.now(id: "safety-\(event.id)", title: event.title, body: event.message.isEmpty ? "Open GarageTracker to see where." : event.message)
        }
        // Someone else's SOS: full screen, with an alarm, until it's closed.
        if let open = incomingSOS, let now = fresh.first(where: { $0.id == open.id }), !now.isUrgent {
            PhoneRinger.shared.stop()
            incomingSOS = nil
            safeNow = now.name.split(separator: " ").first.map(String.init) ?? now.name
        } else if incomingSOS == nil,
                  let alert = fresh.first(where: { $0.isUrgent && $0.userId != myId && !closedAlerts.contains($0.id) }) {
            incomingSOS = alert
            PhoneRinger.shared.start(seconds: 20)
        }
        // "Ring phone": a family member is trying to find this phone.
        if let myId {
            let rings = fresh.filter { $0.kind == "ring" && $0.message.hasPrefix("@\(myId) ") && Date().timeIntervalSince($0.createdAt) < 600 }
            if let ring = rings.first(where: { !seen.contains($0.id) }), !seen.isEmpty {
                // Settings › Notifications › "Let family ring this phone".
                if UserDefaults.standard.object(forKey: "ring.allowed") as? Bool ?? true {
                    ringingFrom = ring.name
                    PhoneRinger.shared.start()
                    Notifier.now(id: "ring-\(ring.id)", title: "\(ring.name) is ringing your phone", body: "Tap to stop the sound.")
                } else {
                    Notifier.now(id: "ring-\(ring.id)", title: "\(ring.name) tried to ring your phone", body: "Ringing is turned off in Settings › Notifications.")
                }
            }
        }
        seen.formUnion(fresh.map(\.id))
        if seen.isEmpty { seen.insert(-1) }
        events = fresh
    }

    static var demoEvents: [SafetyEvent] {
        let now = Date()
        return [
            SafetyEvent(id: 1, userId: 2, name: "Sam Rivera", avatarUrl: nil, kind: "checkin", latitude: 39.7684, longitude: -86.1581, message: "Home safe", createdAt: now.addingTimeInterval(-1500), resolvedAt: nil),
            SafetyEvent(id: 2, userId: 3, name: "Jordan Rivera", avatarUrl: nil, kind: "low_battery", latitude: nil, longitude: nil, message: "14% left.", createdAt: now.addingTimeInterval(-4000), resolvedAt: nil),
        ]
    }
}

/// One location fix, now.
final class OneShotLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    @MainActor
    func fetch() async -> CLLocation? {
        if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted { return manager.location }
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            manager.requestLocation()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(10))
                self?.finish(self?.manager.location)
            }
        }
    }

    private func finish(_ location: CLLocation?) {
        let all = waiting
        waiting = []
        for continuation in all { continuation.resume(returning: location) }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fix = locations.last
        DispatchQueue.main.async { self.finish(fix) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async { self.finish(manager.location) }
    }
}
