import Foundation
import SwiftData

// The garage kept on this phone, so the app works with no server at all.
// Everything is stored in metric (km, litres) and shown in the phone's units.
// Every property has a default and relationships are optional, which keeps
// the door open for iCloud sync later.

@Model
final class Car {
    var id: UUID = UUID()
    var name: String = ""
    var year: Int?
    var make: String = ""
    var model: String = ""
    var trim: String = ""
    var vin: String = ""
    var vehicleType: String = "Car"
    var fuelType: String = ""
    var engine: String = ""
    @Attribute(.externalStorage) var photo: Data?

    var odometerKm: Double = 0
    var odometerUpdated: Date?
    var tankLiters: Double?
    /// Change the oil every this many km (default 5,000 miles).
    var oilIntervalKm: Double = 8046.72

    // Latest from the OBD2 dongle.
    var fuelLevelPct: Double?
    var fuelUpdated: Date?
    var batteryVolts: Double?
    var troubleCodes: String = ""
    var obdPeripheralID: String?
    var obdName: String?

    // Where it was left.
    var parkedLatitude: Double?
    var parkedLongitude: Double?
    var parkedAt: Date?

    /// The VIN of the same vehicle on a connected server, for syncing.
    var serverVIN: String?
    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \ServiceEntry.car) var services: [ServiceEntry]? = []
    @Relationship(deleteRule: .cascade, inverse: \FuelEntry.car) var fuelings: [FuelEntry]? = []
    @Relationship(deleteRule: .cascade, inverse: \ReminderItem.car) var reminders: [ReminderItem]? = []
    @Relationship(deleteRule: .cascade, inverse: \Trip.car) var trips: [Trip]? = []

    init(name: String = "", year: Int? = nil, make: String = "", model: String = "", vin: String = "", vehicleType: String = "Car") {
        self.name = name
        self.year = year
        self.make = make
        self.model = model
        self.vin = vin
        self.vehicleType = vehicleType
    }

    var title: String {
        if !name.isEmpty { return name }
        let parts = [year.map(String.init), make, model].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? "My vehicle" : parts.joined(separator: " ")
    }

    var subtitle: String? {
        guard !name.isEmpty else { return trim.isEmpty ? nil : trim }
        let parts = [year.map(String.init), make, model].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    var sortedServices: [ServiceEntry] { (services ?? []).sorted { $0.date > $1.date } }
    var sortedFuelings: [FuelEntry] { (fuelings ?? []).sorted { $0.date > $1.date } }
    var sortedTrips: [Trip] { (trips ?? []).sorted { $0.start > $1.start } }
    var openReminders: [ReminderItem] { (reminders ?? []).filter { !$0.done }.sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) } }

    /// The last oil change, if one was logged.
    var lastOilChange: ServiceEntry? {
        sortedServices.first { $0.kind.localizedCaseInsensitiveContains("oil") }
    }

    /// Oil life left, 0 to 1, from the km since the last oil change.
    var oilLife: Double? {
        guard let last = lastOilChange, let at = last.odometerKm, odometerKm > 0, oilIntervalKm > 0 else { return nil }
        return max(0, min(1, 1 - (odometerKm - at) / oilIntervalKm))
    }

    /// Average economy (L/100 km) over full-tank fill-ups.
    var averageLPer100km: Double? {
        let full = (fuelings ?? []).filter { $0.fullTank && $0.odometerKm != nil }.sorted { $0.date < $1.date }
        guard full.count >= 2, let first = full.first?.odometerKm, let last = full.last?.odometerKm, last > first else { return nil }
        let litres = full.dropFirst().reduce(0) { $0 + $1.liters }
        return litres > 0 ? litres / (last - first) * 100 : nil
    }

    var overdueCount: Int { openReminders.filter { $0.isDue(odometerKm: odometerKm) }.count }

    /// Move the odometer forward (never back).
    func noteOdometer(_ km: Double?) {
        guard let km, km > odometerKm else { return }
        odometerKm = km
        odometerUpdated = Date()
    }
}

@Model
final class ServiceEntry {
    var id: UUID = UUID()
    var date: Date = Date()
    var kind: String = ""
    var odometerKm: Double?
    var cost: Double?
    var shop: String = ""
    var notes: String = ""
    var car: Car?

    init(date: Date = Date(), kind: String, odometerKm: Double? = nil, cost: Double? = nil, shop: String = "", notes: String = "") {
        self.date = date
        self.kind = kind
        self.odometerKm = odometerKm
        self.cost = cost
        self.shop = shop
        self.notes = notes
    }

    static let kinds = [
        "Oil change", "Tire rotation", "New tires", "Brakes", "Battery", "Air filter",
        "Cabin air filter", "Wipers", "Transmission service", "Coolant flush", "Spark plugs",
        "Alignment", "Inspection", "Repair", "Other",
    ]
}

@Model
final class FuelEntry {
    var id: UUID = UUID()
    var date: Date = Date()
    var liters: Double = 0
    var totalCost: Double?
    var odometerKm: Double?
    var fullTank: Bool = true
    var station: String = ""
    var car: Car?

    init(date: Date = Date(), liters: Double, totalCost: Double? = nil, odometerKm: Double? = nil, fullTank: Bool = true, station: String = "") {
        self.date = date
        self.liters = liters
        self.totalCost = totalCost
        self.odometerKm = odometerKm
        self.fullTank = fullTank
        self.station = station
    }

    var pricePerLiter: Double? {
        guard let totalCost, liters > 0 else { return nil }
        return totalCost / liters
    }
}

@Model
final class ReminderItem {
    var id: UUID = UUID()
    var title: String = ""
    var dueDate: Date?
    var dueOdometerKm: Double?
    var repeatMonths: Int?
    var repeatKm: Double?
    var done: Bool = false
    var notes: String = ""
    var car: Car?

    init(title: String, dueDate: Date? = nil, dueOdometerKm: Double? = nil, repeatMonths: Int? = nil, repeatKm: Double? = nil) {
        self.title = title
        self.dueDate = dueDate
        self.dueOdometerKm = dueOdometerKm
        self.repeatMonths = repeatMonths
        self.repeatKm = repeatKm
    }

    func isDue(odometerKm: Double, now: Date = Date()) -> Bool {
        if let dueDate, dueDate <= now { return true }
        if let dueOdometerKm, odometerKm > 0, odometerKm >= dueOdometerKm { return true }
        return false
    }

    /// A short "due" line: "Due Mar 3 or at 62,000 mi".
    var dueText: String {
        var parts: [String] = []
        if let dueDate { parts.append(dueDate.formatted(date: .abbreviated, time: .omitted)) }
        if let dueOdometerKm { parts.append("at " + Format.distance(km: dueOdometerKm)) }
        return parts.isEmpty ? "No due date" : "Due " + parts.joined(separator: " or ")
    }
}

@Model
final class Trip {
    var id: UUID = UUID()
    var start: Date = Date()
    var end: Date?
    var distanceKm: Double = 0
    var maxSpeedKmh: Double = 0
    var fuelUsedLiters: Double?

    // Driving safety, Life360-style.
    var hardBrakes: Int = 0
    var rapidAccels: Int = 0
    var speedingSeconds: Double = 0
    var phoneSeconds: Double = 0
    /// Sent to the family server already?
    var uploaded: Bool = false
    /// For the mileage log: "business", "personal", or "" (not marked yet).
    var purpose: String = ""
    /// A note for the mileage log, like the client's name.
    var note: String = ""
    /// Where it started and ended, filled in for the mileage log.
    var startName: String?
    var endName: String?

    /// 0 to 100: start at 100, lose points for each event and minute of speeding or phone use.
    var score: Int {
        let penalty = Double(hardBrakes) * 5 + Double(rapidAccels) * 3 + speedingSeconds / 60 * 2 + phoneSeconds / 60 * 4
        return max(0, min(100, Int((100 - penalty).rounded())))
    }
    /// The route: [[latitude, longitude, seconds since start], ...] as JSON.
    @Attribute(.externalStorage) var routeData: Data?
    var car: Car?

    init(start: Date = Date()) {
        self.start = start
    }

    var duration: TimeInterval { (end ?? Date()).timeIntervalSince(start) }

    /// What the fuel for this drive cost, roughly: fuel used (from the dongle)
    /// or the distance at the car's average economy, at its last fill-up price.
    var fuelCost: Double? {
        guard let car, let price = car.sortedFuelings.lazy.compactMap(\.pricePerLiter).first else { return nil }
        if let used = fuelUsedLiters, used > 0 { return used * price }
        guard let economy = car.averageLPer100km, distanceKm > 0 else { return nil }
        return distanceKm * economy / 100 * price
    }

    var averageSpeedKmh: Double {
        let hours = duration / 3600
        return hours > 0 ? distanceKm / hours : 0
    }

    var route: [[Double]] {
        get {
            guard let routeData else { return [] }
            return (try? JSONDecoder().decode([[Double]].self, from: routeData)) ?? []
        }
        set { routeData = try? JSONEncoder().encode(newValue) }
    }
}

enum LocalStore {
    static let schema = Schema([Car.self, ServiceEntry.self, FuelEntry.self, ReminderItem.self, Trip.self])

    /// The phone's own garage.
    static func main() -> ModelContainer {
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema))
        } catch {
            // A broken store shouldn't stop the app opening.
            return memory()
        }
    }

    /// A throwaway garage (Demo mode, tests).
    static func memory() -> ModelContainer {
        // swiftlint:disable:next force_try
        try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }
}
