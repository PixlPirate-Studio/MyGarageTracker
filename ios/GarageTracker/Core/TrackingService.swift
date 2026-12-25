import CoreLocation
import Foundation
import Observation
import UIKit

/// One location report, kept until the server has it.
struct TrackPoint: Codable {
    let latitude: Double
    let longitude: Double
    let time: Date
    let speedMs: Double?
    let course: Double?
    let altitude: Double?
    let accuracy: Double
    let battery: Double?
    /// OBD2 numbers sent along with this point (fuel, rpm, odometer...).
    var extras: [String: String]? = nil
}

/// Sends this phone's location to the person's own GarageTracker server,
/// in the background too, using the same simple protocol as Traccar Client.
///
/// Battery: while moving it uses normal GPS updates (every ~30 m). After a
/// few minutes standing still it switches GPS off and sets a small fence
/// around where you are; leaving the fence (or iOS's significant-change
/// updates) turns GPS back on. "Battery saver" uses only significant changes.
@MainActor
@Observable
final class TrackingService {
    private(set) var isEnabled = false
    private(set) var batterySaver = false
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var lastSent: Date?
    private(set) var queued = 0
    private(set) var lastError: String?
    private(set) var isResting = false
    private(set) var isConfigured = false

    /// Extra fields for each report, e.g. OBD2 numbers while the car is on.
    @ObservationIgnored var extraItems: (@MainActor () -> [URLQueryItem])?
    /// Each useful new spot, for sharing through iCloud.
    @ObservationIgnored var onLocation: (@MainActor (CLLocation) -> Void)?
    /// Sharing through iCloud: no server address is needed.
    private var viaCloud = false

    private let manager = CLLocationManager()
    private let proxy = LocationProxy()
    private var ingestURL: URL?
    private var identifier: String?
    private var pending: [TrackPoint] = []
    private var flushing = false
    private var lastQueued: CLLocation?
    private var anchor: CLLocation?
    private var lastMoved = Date()
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    private static let restAfter: TimeInterval = 180
    private static let fenceRadius: CLLocationDistance = 150
    private static let fenceID = "gt-rest"
    private static let maxPending = 5000

    private var defaults: UserDefaults { .standard }

    init() {
        isEnabled = UserDefaults.standard.bool(forKey: "tracking.enabled")
        batterySaver = UserDefaults.standard.bool(forKey: "tracking.batterySaver")
        authorization = manager.authorizationStatus
        pending = Self.loadPending()
        queued = pending.count
        manager.delegate = proxy
        proxy.onLocations = { [weak self] locations in
            MainActor.assumeIsolated { self?.received(locations) }
        }
        proxy.onAuthorization = { [weak self] in
            MainActor.assumeIsolated { self?.authorizationChanged() }
        }
        proxy.onExitRegion = { [weak self] in
            MainActor.assumeIsolated { self?.leftRestingSpot() }
        }
        proxy.onError = { [weak self] message in
            MainActor.assumeIsolated { self?.lastError = message }
        }
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    // MARK: - Setup

    /// Where to send points and as which tracker. Nil stops tracking.
    func configure(ingestURL: URL?, identifier: String?) {
        self.ingestURL = ingestURL
        self.identifier = identifier
        isConfigured = viaCloud || (ingestURL != nil && identifier != nil)
        if isConfigured && isEnabled { start() } else { stopUpdates() }
    }

    /// Share through iCloud (with or without a server too).
    func configureCloud(_ on: Bool) {
        viaCloud = on
        configure(ingestURL: ingestURL, identifier: identifier)
    }

    func setEnabled(_ on: Bool) {
        isEnabled = on
        defaults.set(on, forKey: "tracking.enabled")
        if on { start() } else { stopUpdates() }
    }

    func setBatterySaver(_ on: Bool) {
        batterySaver = on
        defaults.set(on, forKey: "tracking.batterySaver")
        if isEnabled { start() }
    }

    /// Forget everything (signing out).
    func reset() {
        setEnabled(false)
        configure(ingestURL: nil, identifier: nil)
        pending = []
        savePending()
        queued = 0
        lastSent = nil
    }

    var statusText: String {
        if !isEnabled { return "Off" }
        if !isConfigured { return "Waiting to sign in" }
        switch authorization {
        case .notDetermined: return "Waiting for permission"
        case .denied, .restricted: return "Location is off for GarageTracker in iPhone Settings"
        case .authorizedWhenInUse: return "Only while the app is open. Choose Always in Settings for the map to stay up to date."
        default: break
        }
        if let lastError, queued > 0 { return "Will retry: \(lastError)" }
        if isResting { return "On. Resting until you move." }
        return "On"
    }

    // MARK: - Location updates

    private func start() {
        guard isEnabled, isConfigured else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestAlwaysAuthorization()
            return
        case .denied, .restricted:
            return
        case .authorizedWhenInUse:
            // Ask once to upgrade to Always; iOS decides whether to show it.
            manager.requestAlwaysAuthorization()
        default:
            break
        }
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = false
        manager.activityType = .other
        manager.startMonitoringSignificantLocationChanges()
        if batterySaver {
            manager.stopUpdatingLocation()
            clearFence()
        } else {
            resumeGPS()
        }
    }

    private func resumeGPS() {
        isResting = false
        clearFence()
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 30
        manager.startUpdatingLocation()
        lastMoved = Date()
    }

    private func stopUpdates() {
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        clearFence()
        isResting = false
    }

    private func clearFence() {
        for region in manager.monitoredRegions where region.identifier == Self.fenceID {
            manager.stopMonitoring(for: region)
        }
    }

    private func authorizationChanged() {
        authorization = manager.authorizationStatus
        if isEnabled { start() }
    }

    private func leftRestingSpot() {
        guard isEnabled, !batterySaver else { return }
        resumeGPS()
    }

    private func received(_ locations: [CLLocation]) {
        guard isEnabled, isConfigured else { return }
        for location in locations where location.horizontalAccuracy >= 0 && location.horizontalAccuracy < 500 {
            noteMovement(location)
            enqueueIfUseful(location)
        }
        flush()
    }

    private func noteMovement(_ location: CLLocation) {
        let moving = location.speed > 2
        if let anchor, !moving, location.distance(from: anchor) < Self.fenceRadius {
            // Still here.
            if !batterySaver, !isResting, Date().timeIntervalSince(lastMoved) > Self.restAfter {
                rest(at: anchor)
            }
        } else {
            anchor = location
            lastMoved = Date()
            if isResting && !batterySaver { resumeGPS() }
        }
    }

    private func rest(at spot: CLLocation) {
        guard manager.authorizationStatus == .authorizedAlways,
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self)
        else { return }
        let fence = CLCircularRegion(center: spot.coordinate, radius: Self.fenceRadius, identifier: Self.fenceID)
        fence.notifyOnExit = true
        fence.notifyOnEntry = false
        manager.startMonitoring(for: fence)
        manager.stopUpdatingLocation()
        isResting = true
    }

    private func enqueueIfUseful(_ location: CLLocation) {
        if let last = lastQueued {
            let seconds = location.timestamp.timeIntervalSince(last.timestamp)
            let meters = location.distance(from: last)
            // Moving: every ~15 s or 50 m. Still: once every 5 minutes is plenty.
            if seconds < 15 && meters < 50 { return }
            if meters < 25 && seconds < 300 { return }
        }
        lastQueued = location
        onLocation?(location)
        if ingestURL == nil {
            lastSent = Date()
            return
        }
        let level = UIDevice.current.batteryLevel
        pending.append(
            TrackPoint(
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                time: location.timestamp,
                speedMs: location.speed >= 0 ? location.speed : nil,
                course: location.course >= 0 ? location.course : nil,
                altitude: location.verticalAccuracy >= 0 ? location.altitude : nil,
                accuracy: location.horizontalAccuracy,
                battery: level >= 0 ? Double(level * 100) : nil,
                extras: extrasNow()
            )
        )
        if pending.count > Self.maxPending { pending.removeFirst(pending.count - Self.maxPending) }
        queued = pending.count
        savePending()
    }

    // MARK: - Sending

    /// Send everything waiting, oldest first. Stops at the first failure and
    /// keeps the rest for next time.
    func flush() {
        guard !flushing, !pending.isEmpty, let ingestURL, let identifier else { return }
        flushing = true
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "GarageTracker upload") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
        Task { @MainActor in
            defer {
                flushing = false
                endBackgroundTask()
            }
            while let point = pending.first {
                do {
                    try await Self.send(point, to: ingestURL, identifier: identifier)
                    pending.removeFirst()
                    queued = pending.count
                    lastSent = Date()
                    lastError = nil
                } catch {
                    lastError = (error as? LocalizedError)?.errorDescription ?? "no connection"
                    break
                }
            }
            savePending()
        }
    }

    private func extrasNow() -> [String: String]? {
        guard let items = extraItems?(), !items.isEmpty else { return nil }
        var out: [String: String] = [:]
        for item in items { out[item.name] = item.value ?? "" }
        return out
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// The OsmAnd protocol Traccar Client uses: everything in the query string.
    nonisolated static func request(for point: TrackPoint, to ingestURL: URL, identifier: String) -> URLRequest? {
        guard var parts = URLComponents(url: ingestURL, resolvingAgainstBaseURL: false) else { return nil }
        var items = [
            URLQueryItem(name: "id", value: identifier),
            URLQueryItem(name: "lat", value: String(format: "%.6f", point.latitude)),
            URLQueryItem(name: "lon", value: String(format: "%.6f", point.longitude)),
            URLQueryItem(name: "timestamp", value: String(Int(point.time.timeIntervalSince1970))),
            URLQueryItem(name: "accuracy", value: String(format: "%.0f", point.accuracy)),
        ]
        // Traccar speeds are in knots.
        if let speed = point.speedMs { items.append(URLQueryItem(name: "speed", value: String(format: "%.2f", speed * 1.943844))) }
        if let course = point.course { items.append(URLQueryItem(name: "bearing", value: String(format: "%.0f", course))) }
        if let altitude = point.altitude { items.append(URLQueryItem(name: "altitude", value: String(format: "%.0f", altitude))) }
        if let battery = point.battery { items.append(URLQueryItem(name: "batt", value: String(format: "%.0f", battery))) }
        for (name, value) in (point.extras ?? [:]).sorted(by: { $0.key < $1.key }) {
            items.append(URLQueryItem(name: name, value: value))
        }
        parts.queryItems = (parts.queryItems ?? []) + items
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        return request
    }

    private static func send(_ point: TrackPoint, to ingestURL: URL, identifier: String) async throws {
        guard let request = request(for: point, to: ingestURL, identifier: identifier) else { return }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // A point the server refuses as bad data won't get better: drop it.
        if (200..<300).contains(status) || status == 400 || status == 422 { return }
        throw APIError.from(status: status, data: data)
    }

    // MARK: - Keeping points across launches

    private static var pendingFile: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("pending-points.json")
    }

    private static func loadPending() -> [TrackPoint] {
        guard let data = try? Data(contentsOf: pendingFile) else { return [] }
        return (try? JSONDecoder().decode([TrackPoint].self, from: data)) ?? []
    }

    private func savePending() {
        let data = (try? JSONEncoder().encode(pending)) ?? Data()
        try? data.write(to: Self.pendingFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// CLLocationManager wants an NSObject delegate; this one hands events on.
private final class LocationProxy: NSObject, CLLocationManagerDelegate {
    var onLocations: (([CLLocation]) -> Void)?
    var onAuthorization: (() -> Void)?
    var onExitRegion: (() -> Void)?
    var onError: ((String) -> Void)?

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        onLocations?(locations)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAuthorization?()
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        onExitRegion?()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if (error as? CLError)?.code == .locationUnknown { return }
        onError?(error.localizedDescription)
    }
}
