import CoreLocation
import CoreMotion
import Foundation
import Observation
import SwiftData
import UIKit
import UserNotifications

/// Joins the OBD2 dongle, the phone's GPS and the garage on this phone:
/// records each drive as a trip, keeps fuel level and odometer up to date,
/// remembers where you parked, and warns about low fuel and check-engine codes.
@MainActor
@Observable
final class DriveService {
    let obd = OBDManager()

    private(set) var activeCarID: UUID?
    private(set) var tripStart: Date?
    private(set) var tripDistanceKm = 0.0
    private(set) var tripMaxSpeedKmh = 0.0
    private(set) var tripHardBrakes = 0
    private(set) var tripRapidAccels = 0
    private(set) var tripSpeedingSeconds = 0.0
    private(set) var tripPhoneSeconds = 0.0

    /// Speeding means faster than this (km/h). Default 80 mph.
    /// Stored (not computed) so SwiftUI sees the change and the picker updates.
    /// The speeding setting, for explanations.
    nonisolated static var speedingSetting: Double { UserDefaults.standard.object(forKey: "drive.speedingKmh") as? Double ?? 128.75 }

    var speedingKmh: Double = UserDefaults.standard.object(forKey: "drive.speedingKmh") as? Double ?? 128.75 {
        didSet { UserDefaults.standard.set(speedingKmh, forKey: "drive.speedingKmh") }
    }

    /// Called when the phone feels a crash-like impact while driving.
    @ObservationIgnored var onPossibleCrash: (@MainActor (CLLocation?) -> Void)?
    /// Called with each finished trip (to send its summary to the family server).
    @ObservationIgnored var onTripSaved: (@MainActor (Trip) -> Void)?
    private(set) var lastFix: CLLocation?

    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private let location = CLLocationManager()
    private let locationProxy = TripLocationProxy()
    @ObservationIgnored private var route: [[Double]] = []
    @ObservationIgnored private var fuelUsedLiters = 0.0
    @ObservationIgnored private var lastFuelSample: Date?
    @ObservationIgnored private var warnedLowFuel = false
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var lastSpeedSample: (time: Date, ms: Double)?
    @ObservationIgnored private var harshUntil = Date.distantPast
    @ObservationIgnored private var lastCrashCheck = Date.distantPast
    @ObservationIgnored private var phoneInUseSince: Date?

    var isRecording: Bool { tripStart != nil }

    init() {
        location.delegate = locationProxy
        locationProxy.onLocations = { [weak self] fixes in
            MainActor.assumeIsolated { self?.received(fixes) }
        }
        obd.onConnected = { [weak self] dongle in self?.dongleConnected(dongle) }
        obd.onDisconnected = { [weak self] in self?.finishTrip() }
        obd.onUpdate = { [weak self] live in self?.obdUpdate(live) }
        obd.onVIN = { [weak self] vin in self?.learnedVIN(vin) }
        obd.onCodes = { [weak self] codes in self?.learnedCodes(codes) }
        // Phone use while driving: the screen unlocked while moving.
        NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.phoneInUseSince = Date() }
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.phoneLocked() }
        }
    }

    private func phoneLocked() {
        guard let since = phoneInUseSince else { return }
        phoneInUseSince = nil
        guard isRecording, (lastSpeedSample?.ms ?? 0) > 4 else { return }
        tripPhoneSeconds += Date().timeIntervalSince(since)
    }

    /// Point the service at the garage being shown (the real one, or the demo).
    func attach(_ context: ModelContext, demo: Bool) {
        self.context = context
        obd.simulate(demo)
        if demo {
            activeCarID = cars().first?.id
        } else {
            obd.wakeIfRemembered()
        }
    }

    // MARK: - Cars

    func cars() -> [Car] {
        (try? context?.fetch(FetchDescriptor<Car>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
    }

    func car(_ id: UUID?) -> Car? {
        guard let id else { return nil }
        return cars().first { $0.id == id }
    }

    var activeCar: Car? { car(activeCarID) }

    /// Remember which vehicle a dongle lives in.
    func assign(dongle: UUID, to car: Car) {
        for other in cars() where other.obdPeripheralID == dongle.uuidString {
            other.obdPeripheralID = nil
        }
        car.obdPeripheralID = dongle.uuidString
        car.obdName = obd.connectedName
        try? context?.save()
        if obd.state == .connected { activeCarID = car.id }
    }

    func carForDongle(_ dongle: UUID) -> Car? {
        cars().first { $0.obdPeripheralID == dongle.uuidString }
    }

    // MARK: - Dongle events

    private func dongleConnected(_ dongle: UUID) {
        let car = carForDongle(dongle) ?? (cars().count == 1 ? cars().first : nil)
        if let car, car.obdPeripheralID == nil {
            car.obdPeripheralID = dongle.uuidString
            car.obdName = obd.connectedName
        }
        activeCarID = car?.id
        startTrip()
    }

    private func learnedVIN(_ vin: String) {
        // Match the dongle to the vehicle with this VIN, if it wasn't already.
        if let match = cars().first(where: { $0.vin.uppercased() == vin }) {
            if activeCarID != match.id, let dongle = obd.connectedID { assign(dongle: dongle, to: match) }
            activeCarID = match.id
        } else if let car = activeCar, car.vin.isEmpty {
            car.vin = vin
        }
        try? context?.save()
    }

    private func learnedCodes(_ codes: [String]) {
        guard let car = activeCar else { return }
        let joined = codes.joined(separator: ",")
        let isNew = !codes.isEmpty && joined != car.troubleCodes
        car.troubleCodes = joined
        try? context?.save()
        if isNew && !obd.isSimulated {
            Notifier.now(
                id: "codes-\(car.id)",
                title: "Check engine: \(car.title)",
                body: codes.prefix(3).map { "\($0): \(TroubleCodeInfo.describe($0))" }.joined(separator: "\n")
            )
        }
    }

    private func obdUpdate(_ live: OBDLive) {
        guard let car = activeCar else { return }
        if let fuel = live.fuelPct {
            car.fuelLevelPct = fuel
            car.fuelUpdated = Date()
            if fuel < 15 && !warnedLowFuel && !obd.isSimulated {
                warnedLowFuel = true
                Notifier.now(id: "fuel-\(car.id)", title: "Low fuel", body: "\(car.title) is down to \(Int(fuel))%.")
            }
        }
        if let volts = live.volts { car.batteryVolts = volts }
        car.noteOdometer(live.odometerKm)
        if let speed = live.speedKmh { tripMaxSpeedKmh = max(tripMaxSpeedKmh, speed) }
        if let rate = live.fuelRateLph {
            let now = Date()
            if let last = lastFuelSample { fuelUsedLiters += rate * now.timeIntervalSince(last) / 3600 }
            lastFuelSample = now
        }
        if Date().timeIntervalSince(lastSave) > 30 {
            lastSave = Date()
            try? context?.save()
        }
    }

    // MARK: - Trips

    /// Start recording a drive (automatic when the dongle connects; or by hand).
    func startTrip(car: Car? = nil) {
        if let car { activeCarID = car.id }
        guard tripStart == nil else { return }
        tripStart = Date()
        tripDistanceKm = 0
        tripMaxSpeedKmh = 0
        tripHardBrakes = 0
        tripRapidAccels = 0
        tripSpeedingSeconds = 0
        tripPhoneSeconds = 0
        lastSpeedSample = nil
        phoneInUseSince = UIApplication.shared.isProtectedDataAvailable && UIApplication.shared.applicationState == .active ? Date() : nil
        startCrashWatch()
        fuelUsedLiters = 0
        lastFuelSample = nil
        warnedLowFuel = false
        route = []
        lastFix = nil
        guard !obd.isSimulated else { return }
        switch location.authorizationStatus {
        case .notDetermined: location.requestAlwaysAuthorization()
        case .denied, .restricted: return
        default: break
        }
        location.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        location.distanceFilter = 10
        location.activityType = .automotiveNavigation
        location.pausesLocationUpdatesAutomatically = false
        if location.authorizationStatus == .authorizedAlways {
            location.allowsBackgroundLocationUpdates = true
            location.showsBackgroundLocationIndicator = false
        }
        location.startUpdatingLocation()
    }

    /// Stop recording and save the trip (and where the car was left).
    func finishTrip() {
        location.stopUpdatingLocation()
        motion.stopDeviceMotionUpdates()
        guard let start = tripStart else { return }
        phoneLocked()
        tripStart = nil
        let car = activeCar
        if let car, let fix = lastFix {
            car.parkedLatitude = fix.coordinate.latitude
            car.parkedLongitude = fix.coordinate.longitude
            car.parkedAt = Date()
        }
        // Skip tiny "trips" (moving the car in the driveway).
        if tripDistanceKm >= 0.3, let context {
            let trip = Trip(start: start)
            context.insert(trip)
            trip.end = Date()
            trip.distanceKm = tripDistanceKm
            trip.maxSpeedKmh = tripMaxSpeedKmh
            trip.fuelUsedLiters = fuelUsedLiters > 0 ? fuelUsedLiters : nil
            trip.route = route
            trip.car = car
            trip.hardBrakes = tripHardBrakes
            trip.rapidAccels = tripRapidAccels
            trip.speedingSeconds = tripSpeedingSeconds
            trip.phoneSeconds = tripPhoneSeconds
            try? context.save()
            onTripSaved?(trip)
            // No odometer from the car? Add the trip to it.
            if let car, obd.live.odometerKm == nil, car.odometerKm > 0 {
                car.noteOdometer(car.odometerKm + tripDistanceKm)
            }
        }
        try? context?.save()
        tripDistanceKm = 0
    }

    private func received(_ fixes: [CLLocation]) {
        for fix in fixes where fix.horizontalAccuracy >= 0 && fix.horizontalAccuracy < 65 {
            if let last = lastFix {
                let step = fix.distance(from: last)
                // Ignore GPS jitter while stopped.
                if step < 5 { continue }
                tripDistanceKm += step / 1000
            }
            lastFix = fix
            if let start = tripStart {
                route.append([fix.coordinate.latitude, fix.coordinate.longitude, fix.timestamp.timeIntervalSince(start)])
            }
            if fix.speed > 0 { tripMaxSpeedKmh = max(tripMaxSpeedKmh, fix.speed * 3.6) }
            if fix.speed >= 0, fix.speedAccuracy >= 0, fix.speedAccuracy < 3 { speedSample(fix.speed, at: fix.timestamp) }
        }
    }

    // MARK: - Driving safety

    /// Hard braking and fast starts from the change in speed; speeding by time.
    private func speedSample(_ ms: Double, at time: Date) {
        defer { lastSpeedSample = (time, ms) }
        guard let last = lastSpeedSample else { return }
        let dt = time.timeIntervalSince(last.time)
        guard dt > 0.5, dt < 5 else { return }
        if ms * 3.6 > speedingKmh { tripSpeedingSeconds += dt }
        let change = (ms - last.ms) / dt
        // About 8 mph per second: firmer than normal driving. One count per event.
        guard time > harshUntil else { return }
        if change <= -3.5, last.ms > 4 {
            tripHardBrakes += 1
            harshUntil = time.addingTimeInterval(4)
        } else if change >= 3.5 {
            tripRapidAccels += 1
            harshUntil = time.addingTimeInterval(4)
        }
    }

    /// Watch for crash-like impacts: a very hard jolt while going at speed,
    /// then stopped soon after.
    private func startCrashWatch() {
        let enabled = UserDefaults.standard.object(forKey: "safety.crashDetection") as? Bool ?? true
        guard enabled, motion.isDeviceMotionAvailable, !obd.isSimulated else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 50
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            let a = data.userAcceleration
            let g = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            guard g > 4.0 else { return }
            MainActor.assumeIsolated { self?.impact() }
        }
    }

    private func impact() {
        guard Date().timeIntervalSince(lastCrashCheck) > 120 else { return }
        let wasMoving = (lastSpeedSample?.ms ?? 0) * 3.6 > 25
        guard wasMoving else { return }
        lastCrashCheck = Date()
        // Give it a few seconds: a real crash ends with the car stopped.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self else { return }
            let speedNow = self.lastFix.map { max(0, $0.speed) * 3.6 } ?? 0
            if speedNow < 10 { self.onPossibleCrash?(self.lastFix) }
        }
    }

    /// Pretend crash, for trying the alert.
    func testCrashAlert() {
        onPossibleCrash?(lastFix)
    }

    // MARK: - For the family server

    /// OBD numbers to send along with location reports (Traccar field names).
    func telemetryItems() -> [URLQueryItem] {
        guard obd.state == .connected, !obd.isSimulated else { return [] }
        let live = obd.live
        var items: [URLQueryItem] = []
        func add(_ name: String, _ value: Double?, _ digits: Int = 1) {
            if let value { items.append(URLQueryItem(name: name, value: String(format: "%.\(digits)f", value))) }
        }
        add("fuel", live.fuelPct)
        add("rpm", live.rpm, 0)
        add("coolant", live.coolantC, 0)
        add("power", live.volts, 2)
        add("obdspeed", live.speedKmh, 0)
        add("odometer", live.odometerKm)
        if let life = activeCar?.oilLife { add("oillife", life * 100, 0) }
        return items
    }
}

private final class TripLocationProxy: NSObject, CLLocationManagerDelegate {
    var onLocations: (([CLLocation]) -> Void)?

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        onLocations?(locations)
    }
}

/// Local notifications: reminders, low fuel, check engine.
enum Notifier {
    static func askPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func now(id: String, title: String, body: String, after seconds: TimeInterval = 0) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = seconds > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false) : nil
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// A reminder's notification at 9 in the morning on its due date.
    static func schedule(_ reminder: ReminderItem) {
        cancel(reminder)
        guard !reminder.done, reminder.enabled, let due = reminder.dueDate, due > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = (reminder.car?.title).map { "Due today for \($0)" } ?? "Due today"
        content.sound = .default
        var parts = Calendar.current.dateComponents([.year, .month, .day], from: due)
        parts.hour = 9
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: reminder.id.uuidString, content: content, trigger: trigger)
        )
    }

    /// Insurance, registration and the like: a heads-up 30 days and 7 days before it runs out.
    static func schedule(_ document: CarDocument) {
        cancel(document)
        guard let end = document.endDate else { return }
        for days in [30, 7, 0] {
            guard let when = Calendar.current.date(byAdding: .day, value: -days, to: end), when > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = days == 0 ? "\(document.title) runs out today" : "\(document.title) runs out in \(days) days"
            content.body = [document.car?.title, document.provider].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            content.sound = .default
            var parts = Calendar.current.dateComponents([.year, .month, .day], from: when)
            parts.hour = 9
            UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: "doc-\(document.id.uuidString)-\(days)",
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            ))
        }
    }

    static func cancel(_ document: CarDocument) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [30, 7, 0].map { "doc-\(document.id.uuidString)-\($0)" }
        )
    }

    static func cancel(_ reminder: ReminderItem) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [reminder.id.uuidString])
    }
}
