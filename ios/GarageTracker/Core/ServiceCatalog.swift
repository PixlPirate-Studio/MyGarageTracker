import Foundation
import SwiftData
import SwiftUI

/// Every kind of job you can log, with its icon, color and how often it's
/// usually due. Codes match the family server's maintenance types, so a job
/// logged on the phone means the same thing on the website.
enum ServiceCatalog {
    struct Kind: Identifiable, Hashable {
        let code: String
        let name: String
        let symbol: String
        let color: Color
        /// Usually due every this many miles (0 = not by distance).
        let everyMiles: Double
        /// ...or this many months (0 = not by time).
        let everyMonths: Int
        /// "service", "repair", "mod", "fuel".
        var category: String = "service"
        /// Other words people use, for search.
        var aliases: [String] = []

        var id: String { code }
        var everyKm: Double { everyMiles * Units.kmPerMile }
        var hasSchedule: Bool { everyMiles > 0 || everyMonths > 0 }
    }

    static let all: [Kind] = [
        Kind(code: "engine_oil_filter", name: "Oil change", symbol: "drop.fill", color: Color.brandDeep, everyMiles: 5000, everyMonths: 6, aliases: ["oil change", "oil and filter", "lube", "oil"]),
        Kind(code: "tire_rotation", name: "Tire rotation", symbol: "arrow.triangle.2.circlepath", color: Color.brandSky, everyMiles: 6000, everyMonths: 6, aliases: ["rotate", "tyre"]),
        Kind(code: "brake_pads", name: "Brakes", symbol: "exclamationmark.octagon.fill", color: .red, everyMiles: 40000, everyMonths: 0, aliases: ["pads", "rotors"]),
        Kind(code: "brake_inspection", name: "Brake inspection", symbol: "eye.fill", color: .red, everyMiles: 12000, everyMonths: 12),
        Kind(code: "brake_fluid", name: "Brake fluid", symbol: "drop.triangle.fill", color: Color.brandSky, everyMiles: 30000, everyMonths: 24),
        Kind(code: "air_filter", name: "Engine air filter", symbol: "aqi.medium", color: Color.brandSky, everyMiles: 15000, everyMonths: 24, aliases: ["air filter"]),
        Kind(code: "cabin_air_filter", name: "Cabin air filter", symbol: "wind", color: Color.brandSky, everyMiles: 15000, everyMonths: 12, aliases: ["cabin"]),
        Kind(code: "tire_replacement", name: "New tires", symbol: "circle.circle.fill", color: .gray, everyMiles: 50000, everyMonths: 72, aliases: ["tires", "tyres"]),
        Kind(code: "wheel_alignment", name: "Alignment", symbol: "arrow.left.and.right", color: .blue, everyMiles: 0, everyMonths: 24),
        Kind(code: "battery", name: "Battery", symbol: "minus.plus.batteryblock.fill", color: Color.brand, everyMiles: 0, everyMonths: 48),
        Kind(code: "wiper_blades", name: "Wiper blades", symbol: "windshield.front.and.wiper", color: Color.brandSky, everyMiles: 0, everyMonths: 12, aliases: ["wipers"]),
        Kind(code: "spark_plugs", name: "Spark plugs", symbol: "bolt.fill", color: Color.brandSky, everyMiles: 60000, everyMonths: 0),
        Kind(code: "coolant_service", name: "Coolant", symbol: "thermometer.snowflake", color: Color.brandSky, everyMiles: 60000, everyMonths: 60, aliases: ["antifreeze"]),
        Kind(code: "transmission_service", name: "Transmission fluid", symbol: "gearshape.2.fill", color: Color.brandNavy, everyMiles: 60000, everyMonths: 0, aliases: ["cvt", "atf"]),
        Kind(code: "power_steering_fluid", name: "Power steering fluid", symbol: "steeringwheel", color: Color.brandDeep, everyMiles: 50000, everyMonths: 0),
        Kind(code: "timing_belt", name: "Timing belt", symbol: "link", color: Color.brandNavy, everyMiles: 90000, everyMonths: 0),
        Kind(code: "drive_belt", name: "Drive belt", symbol: "link.circle.fill", color: Color.brandNavy, everyMiles: 60000, everyMonths: 0, aliases: ["serpentine"]),
        Kind(code: "differential_service", name: "Differential fluid", symbol: "circle.grid.cross.fill", color: Color.brandNavy, everyMiles: 30000, everyMonths: 0),
        Kind(code: "hvac_service", name: "A/C service", symbol: "snowflake", color: .blue, everyMiles: 0, everyMonths: 0, aliases: ["air conditioning", "freon"]),
        Kind(code: "state_inspection", name: "Inspection", symbol: "checkmark.seal.fill", color: Color.brand, everyMiles: 0, everyMonths: 12, aliases: ["emissions", "smog"]),
        Kind(code: "car_wash", name: "Car wash", symbol: "sparkles", color: Color.brandSky, everyMiles: 0, everyMonths: 0, aliases: ["detail", "wash"]),
        Kind(code: "general_repair", name: "Repair", symbol: "wrench.and.screwdriver.fill", color: .gray, everyMiles: 0, everyMonths: 0, category: "repair", aliases: ["fix"]),
        Kind(code: "modification", name: "Mod or upgrade", symbol: "wand.and.stars", color: Color.brandNavy, everyMiles: 0, everyMonths: 0, category: "mod", aliases: ["mod", "upgrade", "accessory"]),
        Kind(code: "other_service", name: "Other", symbol: "ellipsis.circle.fill", color: .secondary, everyMiles: 0, everyMonths: 0),
    ]

    /// The quick picks shown first.
    static let quick = ["engine_oil_filter", "tire_rotation", "brake_inspection", "air_filter", "state_inspection", "other_service"]

    static func kind(_ code: String) -> Kind? { all.first { $0.code == code } }

    /// A kind by code, or by matching a typed name ("Oil Change" → oil change).
    static func find(code: String, name: String) -> Kind {
        if let known = kind(code) { return known }
        let lower = name.lowercased()
        if let exact = all.first(where: { $0.name.lowercased() == lower }) { return exact }
        // The longest matching word wins: "cabin air filter" beats "air filter".
        var best: (kind: Kind, length: Int)?
        for kind in all {
            for word in [kind.name.lowercased()] + kind.aliases where lower.contains(word) {
                if word.count > (best?.length ?? 0) { best = (kind, word.count) }
            }
        }
        if let best { return best.kind }
        return kind("other_service")!
    }

    static func search(_ text: String) -> [Kind] {
        let lower = text.lowercased().trimmingCharacters(in: .whitespaces)
        guard !lower.isEmpty else { return all }
        return all.filter { $0.name.lowercased().contains(lower) || $0.aliases.contains { $0.contains(lower) } }
    }
}

// MARK: - How a reminder is doing

enum DueStatus: Int, Comparable {
    case overdue = 0, soon, good, off

    static func < (a: DueStatus, b: DueStatus) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .overdue: return "Overdue"
        case .soon: return "Due soon"
        case .good: return "Good"
        case .off: return "Off"
        }
    }

    var color: Color {
        switch self {
        case .overdue: return .red
        case .soon: return Color.brandDeep
        case .good: return Color.brand
        case .off: return .secondary
        }
    }
}

extension ReminderItem {
    var catalog: ServiceCatalog.Kind { ServiceCatalog.find(code: code, name: title) }

    /// Km still to go (negative when past), if it's due by distance.
    func kmLeft(odometerKm: Double) -> Double? {
        guard let dueOdometerKm, odometerKm > 0 else { return nil }
        return dueOdometerKm - odometerKm
    }

    func daysLeft(now: Date = Date()) -> Int? {
        guard let dueDate else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now), to: Calendar.current.startOfDay(for: dueDate)).day
    }

    func status(odometerKm: Double) -> DueStatus {
        guard enabled else { return .off }
        if isDue(odometerKm: odometerKm) { return .overdue }
        let soonKm = Units.km(fromDisplay: 500)
        if let km = kmLeft(odometerKm: odometerKm), km <= soonKm { return .soon }
        if let days = daysLeft(), days <= 30 { return .soon }
        return .good
    }

    /// How much life is left, 1 = just done, 0 = due now. Uses the repeat
    /// interval to know where it started.
    func lifeLeft(odometerKm: Double) -> Double? {
        var fractions: [Double] = []
        if let left = kmLeft(odometerKm: odometerKm), let every = repeatKm ?? (catalog.everyKm > 0 ? catalog.everyKm : nil), every > 0 {
            fractions.append(left / every)
        }
        if let days = daysLeft() {
            let months = repeatMonths ?? (catalog.everyMonths > 0 ? catalog.everyMonths : nil)
            if let months, months > 0 { fractions.append(Double(days) / (Double(months) * 30.4)) }
        }
        guard let least = fractions.min() else { return nil }
        return max(0, min(1, least))
    }

    /// "Next in about 3 weeks or 380 mi", "380 mi over", "Due today".
    func nextText(odometerKm: Double) -> String {
        if !enabled { return "Turned off" }
        var parts: [String] = []
        var over: [String] = []
        if let days = daysLeft() {
            if days < 0 { over.append(Self.span(days: -days) + " ago") } else if days == 0 { parts.append("today") } else { parts.append(Self.span(days: days)) }
        }
        if let km = kmLeft(odometerKm: odometerKm) {
            if km < 0 { over.append(Format.distance(km: -km) + " over") } else { parts.append(Format.distance(km: km)) }
        } else if let dueOdometerKm, odometerKm <= 0 {
            parts.append("at " + Format.distance(km: dueOdometerKm))
        }
        if !over.isEmpty { return "Overdue · " + over.joined(separator: ", ") }
        if parts.isEmpty { return "No due date" }
        if parts == ["today"] { return "Due today" }
        return "Next in about " + parts.joined(separator: " or ")
    }

    static func span(days: Int) -> String {
        switch days {
        case ..<1: return "a day"
        case 1: return "1 day"
        case ..<14: return "\(days) days"
        case ..<60: return "\(Int((Double(days) / 7).rounded())) weeks"
        case ..<730: return "\(Int((Double(days) / 30.4).rounded())) months"
        default: return "\(Int((Double(days) / 365).rounded())) years"
        }
    }
}

extension Car {
    /// Open reminders, most urgent first.
    var remindersByUrgency: [ReminderItem] {
        openReminders.sorted { a, b in
            let sa = a.status(odometerKm: odometerKm), sb = b.status(odometerKm: odometerKm)
            if sa != sb { return sa < sb }
            return (a.lifeLeft(odometerKm: odometerKm) ?? 1) < (b.lifeLeft(odometerKm: odometerKm) ?? 1)
        }
    }

    var mostUrgent: ReminderItem? { remindersByUrgency.first { $0.enabled } }

    var status: DueStatus { mostUrgent?.status(odometerKm: odometerKm) ?? .good }

    /// After a job is logged: move its reminder on (or start one), so the
    /// next one is due on the usual schedule.
    func scheduleNext(after entry: ServiceEntry, in context: ModelContext) {
        let kind = entry.catalog
        guard kind.hasSchedule || openReminders.contains(where: { $0.code == kind.code && !kind.code.isEmpty }) else { return }
        let existing = (reminders ?? []).filter { !$0.done && ($0.code == kind.code || $0.title.caseInsensitiveCompare(kind.name) == .orderedSame) }
        let months = existing.first?.repeatMonths ?? (kind.everyMonths > 0 ? kind.everyMonths : nil)
        var everyKm = existing.first?.repeatKm ?? (kind.everyKm > 0 ? kind.everyKm : nil)
        if kind.code == "engine_oil_filter" { everyKm = oilIntervalKm }
        let starred = existing.first?.starred ?? (kind.code == "engine_oil_filter")
        for old in existing {
            old.done = true
            Notifier.cancel(old)
        }
        let next = ReminderItem(
            title: kind.code == "other_service" ? entry.kind : kind.name,
            dueDate: months.flatMap { Calendar.current.date(byAdding: .month, value: $0, to: entry.date) },
            dueOdometerKm: everyKm.flatMap { every in (entry.odometerKm ?? (odometerKm > 0 ? odometerKm : nil)).map { $0 + every } },
            repeatMonths: months,
            repeatKm: everyKm
        )
        next.code = kind.code
        next.starred = starred
        context.insert(next)
        next.car = self
        Notifier.schedule(next)
    }

    /// Miles per gallon (or the local equivalent) for each full-tank fill-up.
    struct EconomyPoint: Hashable {
        let date: Date
        let lPer100km: Double
    }

    var economyPoints: [EconomyPoint] {
        let full = (fuelings ?? []).filter { $0.odometerKm != nil }.sorted { $0.date < $1.date }
        var out: [EconomyPoint] = []
        var lastFullKm: Double?
        var litersSince = 0.0
        for entry in full {
            litersSince += entry.liters
            guard entry.fullTank, let km = entry.odometerKm else { continue }
            if let start = lastFullKm, km > start {
                out.append(EconomyPoint(date: entry.date, lPer100km: litersSince / (km - start) * 100))
            }
            lastFullKm = km
            litersSince = 0
        }
        return out
    }

    /// The economy of a single fill-up (since the last full tank).
    func economy(of entry: FuelEntry) -> Double? {
        economyPoints.first { $0.date == entry.date }?.lPer100km
    }
}

extension ServiceEntry {
    /// The total: line items when there are any, otherwise the cost typed in.
    var total: Double? {
        let items = lineItems
        if !items.isEmpty { return items.reduce(0) { $0 + $1.total } }
        return cost
    }
}

// MARK: - Costs

/// One spend, from any record, for reports.
struct Spend: Identifiable, Hashable {
    enum Category: String, CaseIterable, Identifiable {
        case fuel, service, repair, mods, documents
        var id: String { rawValue }
        var label: String {
            switch self {
            case .fuel: return "Fuel"
            case .service: return "Upkeep"
            case .repair: return "Repairs"
            case .mods: return "Mods"
            case .documents: return "Insurance & fees"
            }
        }
        var color: Color {
            switch self {
            // Shades of blue, light to dark, so they still tell apart on a chart.
            case .fuel: return Color(red: 0.50, green: 0.72, blue: 0.97)
            case .service: return Color(red: 0.30, green: 0.52, blue: 0.90)
            case .repair: return Color(red: 0.16, green: 0.36, blue: 0.75)
            case .mods: return Color(red: 0.09, green: 0.22, blue: 0.50)
            case .documents: return Color(red: 0.62, green: 0.80, blue: 0.98)
            }
        }
        var symbol: String {
            switch self {
            case .fuel: return "fuelpump.fill"
            case .service: return "wrench.adjustable.fill"
            case .repair: return "hammer.fill"
            case .mods: return "wand.and.stars"
            case .documents: return "doc.text.fill"
            }
        }
    }

    let id: String
    let date: Date
    let amount: Double
    let category: Category
    let carID: UUID
    let title: String
    let diy: Bool
    /// The fill-up, service or document it came from.
    var recordID: UUID? = nil
}

enum CostBook {
    static func spends(_ cars: [Car]) -> [Spend] {
        var out: [Spend] = []
        for car in cars {
            for f in car.fuelings ?? [] {
                if let cost = f.totalCost, cost > 0 {
                    out.append(Spend(id: "f\(f.id)", date: f.date, amount: cost, category: .fuel, carID: car.id, title: f.station.isEmpty ? "Fuel" : f.station, diy: false, recordID: f.id))
                }
            }
            for s in car.services ?? [] {
                if let cost = s.total, cost > 0 {
                    let category: Spend.Category = s.category == "mod" ? .mods : s.category == "repair" ? .repair : .service
                    out.append(Spend(id: "s\(s.id)", date: s.date, amount: cost, category: category, carID: car.id, title: s.kind, diy: s.diy || s.shop.isEmpty, recordID: s.id))
                }
            }
            for d in car.documents ?? [] {
                if let cost = d.cost, cost > 0 {
                    out.append(Spend(id: "d\(d.id)", date: d.startDate ?? d.endDate ?? Date(), amount: cost, category: .documents, carID: car.id, title: d.title, diy: false, recordID: d.id))
                }
            }
        }
        return out.sorted { $0.date > $1.date }
    }

    /// Miles driven in a period, from the odometer readings in the records.
    static func distanceKm(_ car: Car, from: Date, to: Date) -> Double {
        var readings: [(Date, Double)] = []
        readings += (car.fuelings ?? []).compactMap { f in f.odometerKm.map { (f.date, $0) } }
        readings += (car.services ?? []).compactMap { s in s.odometerKm.map { (s.date, $0) } }
        if car.odometerKm > 0, let at = car.odometerUpdated { readings.append((at, car.odometerKm)) }
        let inside = readings.filter { $0.0 >= from && $0.0 <= to }.map(\.1)
        guard let low = inside.min(), let high = inside.max() else { return 0 }
        let trips = (car.trips ?? []).filter { $0.start >= from && $0.start <= to }.reduce(0) { $0 + $1.distanceKm }
        return max(high - low, trips)
    }
}
