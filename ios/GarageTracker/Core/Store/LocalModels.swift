import Foundation
import SwiftData

// The garage kept on this phone, so the app works with no server at all.
// Everything is stored in metric (km, liters) and shown in the phone's units.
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
    /// License plate, shown as a chip on the card.
    var plate: String = ""
    var vehicleType: String = "Car"
    var fuelType: String = ""
    var engine: String = ""
    @Attribute(.externalStorage) var photo: Data?
    /// The card's color when there's no photo, like the insurance cards: a
    /// swatch name ("ocean") or "#RRGGBB". Empty means the standard blue.
    var cardColor: String = ""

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
    /// Whose vehicle it is (a family member's id) and their name, picked in
    /// "Whose is it?". Sent to the family server once it's linked there.
    var personUserId: Int?
    var personName: String = ""
    var personSynced: Bool = true
    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \ServiceEntry.car) var services: [ServiceEntry]? = []
    @Relationship(deleteRule: .cascade, inverse: \FuelEntry.car) var fuelings: [FuelEntry]? = []
    @Relationship(deleteRule: .cascade, inverse: \ReminderItem.car) var reminders: [ReminderItem]? = []
    @Relationship(deleteRule: .cascade, inverse: \Trip.car) var trips: [Trip]? = []
    @Relationship(deleteRule: .cascade, inverse: \CarDocument.car) var documents: [CarDocument]? = []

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
    var sortedDocuments: [CarDocument] { (documents ?? []).sorted { ($0.endDate ?? .distantFuture) > ($1.endDate ?? .distantFuture) } }

    /// The newest document of each kind (insurance, registration...).
    var currentDocuments: [CarDocument] {
        var seen = Set<String>()
        return (documents ?? []).sorted { ($0.startDate ?? .distantPast) > ($1.startDate ?? .distantPast) }
            .filter { seen.insert($0.kind).inserted }
    }
    var openReminders: [ReminderItem] { (reminders ?? []).filter { !$0.done }.sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) } }

    /// The last oil change, if one was logged.
    var lastOilChange: ServiceEntry? {
        sortedServices.first { $0.kind.localizedCaseInsensitiveContains("oil") }
    }

    /// Oil life left, 0 to 1, from the km since the last oil change.
    /// Uses whichever runs out first: miles since the change, or time (6 months).
    var oilLife: Double? {
        guard let last = lastOilChange else { return nil }
        var parts: [Double] = []
        if let at = last.odometerKm, odometerKm > 0, oilIntervalKm > 0 {
            parts.append(1 - max(0, odometerKm - at) / oilIntervalKm)
        }
        let days = Date().timeIntervalSince(last.date) / 86_400
        parts.append(1 - max(0, days) / (6 * 30.4))
        return max(0, min(1, parts.min() ?? 1))
    }

    /// Average economy (L/100 km) over full-tank fill-ups.
    var averageLPer100km: Double? {
        let full = (fuelings ?? []).filter { $0.fullTank && $0.odometerKm != nil }.sorted { $0.date < $1.date }
        guard full.count >= 2, let first = full.first?.odometerKm, let last = full.last?.odometerKm, last > first else { return nil }
        let liters = full.dropFirst().reduce(0) { $0 + $1.liters }
        return liters > 0 ? liters / (last - first) * 100 : nil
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
    /// "service", "repair" or "mod".
    var category: String = "service"
    /// Catalog code (like "engine_oil_filter"), when it's a known job.
    var code: String = ""
    /// Parts and labor: [LineItem] as JSON.
    var lineItemsData: Data?
    /// Did it yourself (no shop)?
    var diy: Bool = false
    @Attribute(.externalStorage) var receipt: Data?
    /// More photos of the job (the part, the work, before and after).
    @Attribute(.externalStorage) var photosData: Data?
    var photos: [Data] {
        get { photosData.flatMap { try? PropertyListDecoder().decode([Data].self, from: $0) } ?? [] }
        set { photosData = newValue.isEmpty ? nil : try? PropertyListEncoder().encode(newValue) }
    }
    /// The shop's address.
    var address: String = ""
    /// Where it was done (saved when it's logged on the day).
    var latitude: Double?
    var longitude: Double?
    /// The same record on the family server, once sent.
    var serverID: Int?
    var needsSync: Bool = true
    var car: Car?

    struct LineItem: Codable, Hashable, Identifiable {
        var id = UUID()
        var name: String
        var quantity: Double = 1
        var unitPrice: Double = 0
        /// The part's number, like "PH7317" (optional).
        var partNumber: String?
        var total: Double { quantity * unitPrice }
    }

    var lineItems: [LineItem] {
        get { lineItemsData.flatMap { try? JSONDecoder().decode([LineItem].self, from: $0) } ?? [] }
        set { lineItemsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var catalog: ServiceCatalog.Kind { ServiceCatalog.find(code: code, name: kind) }

    init(date: Date = Date(), kind: String, odometerKm: Double? = nil, cost: Double? = nil, shop: String = "", notes: String = "") {
        self.date = date
        self.kind = kind
        self.odometerKm = odometerKm
        self.cost = cost
        self.shop = shop
        self.notes = notes
        self.code = ServiceCatalog.find(code: "", name: kind).code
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
    /// "Regular", "Midgrade", "Premium", "Diesel", "E85".
    var grade: String = ""
    var notes: String = ""
    /// The station's address, when it was found nearby.
    var address: String = ""
    @Attribute(.externalStorage) var receipt: Data?
    var latitude: Double?
    var longitude: Double?
    var serverID: Int?
    var needsSync: Bool = true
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
    /// Starred reminders show on the car page.
    var starred: Bool = false
    /// Turned off: kept, but no alerts and not counted as due.
    var enabled: Bool = true
    /// Catalog code, so logging that job moves the reminder on.
    var code: String = ""
    var car: Car?

    init(title: String, dueDate: Date? = nil, dueOdometerKm: Double? = nil, repeatMonths: Int? = nil, repeatKm: Double? = nil) {
        self.title = title
        self.dueDate = dueDate
        self.dueOdometerKm = dueOdometerKm
        self.repeatMonths = repeatMonths
        self.repeatKm = repeatKm
    }

    func isDue(odometerKm: Double, now: Date = Date()) -> Bool {
        guard enabled else { return false }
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

/// Insurance, registration, inspection, warranty: anything with dates and a renewal.
@Model
final class CarDocument {
    var id: UUID = UUID()
    /// "insurance", "registration", "inspection", "warranty", "roadside", "other".
    var kind: String = "insurance"
    var provider: String = ""
    var number: String = ""
    var cost: Double?
    var startDate: Date?
    var endDate: Date?
    var notes: String = ""
    @Attribute(.externalStorage) var photo: Data?
    /// The card's color: a palette name, or "#RRGGBB" for a custom color.
    var color: String = ""
    var car: Car?

    init(kind: String = "insurance") {
        self.kind = kind
    }

    var title: String { CarDocument.label(kind) }

    var daysLeft: Int? {
        guard let endDate else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: endDate)).day
    }

    /// How much of the term has gone, 0 to 1.
    var used: Double? {
        guard let startDate, let endDate, endDate > startDate else { return nil }
        return max(0, min(1, Date().timeIntervalSince(startDate) / endDate.timeIntervalSince(startDate)))
    }

    static let kinds = ["insurance", "registration", "inspection", "warranty", "roadside", "other"]

    static func label(_ kind: String) -> String {
        switch kind {
        case "insurance": return "Insurance"
        case "registration": return "Registration"
        case "inspection": return "Inspection"
        case "warranty": return "Warranty"
        case "roadside": return "Roadside help"
        default: return "Document"
        }
    }

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "insurance": return "shield.lefthalf.filled"
        case "registration": return "doc.text.fill"
        case "inspection": return "checkmark.seal.fill"
        case "warranty": return "rosette"
        case "roadside": return "car.side.rear.and.collision.and.car.side.front"
        default: return "doc.fill"
        }
    }
}

/// A mechanic, tire shop, dealer or tow service.
@Model
final class Shop {
    var id: UUID = UUID()
    var name: String = ""
    /// "mechanic", "dealer", "tires", "towing", "body", "parts", "other".
    var kind: String = "mechanic"
    var phone: String = ""
    var address: String = ""
    var notes: String = ""
    var favorite: Bool = false
    var createdAt: Date = Date()
    /// A photo or logo.
    @Attribute(.externalStorage) var photo: Data?

    init(name: String = "", kind: String = "mechanic") {
        self.name = name
        self.kind = kind
    }

    static let kinds = ["mechanic", "dealer", "tires", "towing", "body", "parts", "other"]

    static func label(_ kind: String) -> String {
        switch kind {
        case "mechanic": return "Mechanic"
        case "dealer": return "Dealership"
        case "tires": return "Tires & Wheels"
        case "towing": return "Towing"
        case "body": return "Body shop"
        case "parts": return "Parts store"
        default: return "Other"
        }
    }

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "dealer": return "building.2.fill"
        case "tires": return "circle.circle.fill"
        case "towing": return "truck.box.fill"
        case "body": return "paintbrush.fill"
        case "parts": return "shippingbox.fill"
        default: return "wrench.and.screwdriver.fill"
        }
    }
}

enum LocalStore {
    static let schema = Schema([Car.self, ServiceEntry.self, FuelEntry.self, ReminderItem.self, Trip.self, CarDocument.self, Shop.self])

    /// The phone's own garage.
    static func main() -> ModelContainer {
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema))
        } catch {
            // A broken store shouldn't stop the app opening.
            return memory()
        }
    }

    /// The demo's garage, kept on this phone so changes you make while trying
    /// it (photos, edits, new vehicles) are still there next time. Reset when
    /// you leave the demo.
    static func demo() -> ModelContainer {
        let url = URL.applicationSupportDirectory.appendingPathComponent("demo.store")
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration("demo", schema: schema, url: url))
        } catch {
            return memory()
        }
    }

    static func eraseDemo() {
        let base = URL.applicationSupportDirectory.appendingPathComponent("demo.store")
        for suffix in ["", "-shm", "-wal"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: base.path + suffix))
        }
    }

    /// A throwaway garage (tests).
    static func memory() -> ModelContainer {
        // swiftlint:disable:next force_try
        try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }
}
