import CoreLocation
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
    private(set) var lastFix: CLLocation?

    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private let location = CLLocationManager()
    private let locationProxy = TripLocationProxy()
    @ObservationIgnored private var route: [[Double]] = []
    @ObservationIgnored private var fuelUsedLiters = 0.0
    @ObservationIgnored private var lastFuelSample: Date?
    @ObservationIgnored private var warnedLowFuel = false
    @ObservationIgnored private var lastSave = Date.distantPast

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
        guard let start = tripStart else { return }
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
        }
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

    static func now(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// A reminder's notification at 9 in the morning on its due date.
    static func schedule(_ reminder: ReminderItem) {
        cancel(reminder)
        guard !reminder.done, let due = reminder.dueDate, due > Date() else { return }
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

    static func cancel(_ reminder: ReminderItem) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [reminder.id.uuidString])
    }
}
