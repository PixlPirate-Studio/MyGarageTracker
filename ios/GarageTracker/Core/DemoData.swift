import CoreLocation
import Foundation
import SwiftData

/// Made-up people and vehicles for Demo mode: lets anyone (and App Review)
/// try the app without a server. Nothing here is sent anywhere.
enum DemoData {
    static let home = CLLocationCoordinate2D(latitude: 39.7684, longitude: -86.1581)

    static let places: [Place] = [
        Place(id: 1, name: "Home", latitude: home.latitude, longitude: home.longitude, radiusM: 150, notify: true),
        Place(id: 2, name: "Work", latitude: 39.7905, longitude: -86.1580, radiusM: 200, notify: true),
        Place(id: 3, name: "School", latitude: 39.7770, longitude: -86.1400, radiusM: 250, notify: false),
    ]

    static let alex = Driver(userId: 1, name: "Alex Rivera", avatarUrl: nil, markerColor: "#4C84E6", seenAt: Date())
    static let sam = Driver(userId: 2, name: "Sam Rivera", avatarUrl: nil, markerColor: "#E6744C", seenAt: Date())
    static let jordan = Driver(userId: 3, name: "Jordan Rivera", avatarUrl: nil, markerColor: "#4CB782", seenAt: nil)

    static let vehicles: [GarageVehicle] = [
        GarageVehicle(
            vin: "DEMO0000000000001", year: 2019, make: "Ford", model: "F-150", nickname: "The Truck",
            vehicleType: "Truck", totalServiceRecords: 14, totalFuelRecords: 52, totalDocuments: 6,
            totalPhotos: 3, latestOdometerKm: 98_412, upcomingMaintenanceCount: 2, overdueMaintenanceCount: 0,
            averageLPer100km: 13.1
        ),
        GarageVehicle(
            vin: "DEMO0000000000002", year: 2021, make: "Honda", model: "CR-V", nickname: nil,
            vehicleType: "SUV", totalServiceRecords: 6, totalFuelRecords: 31, totalDocuments: 4,
            totalPhotos: 2, latestOdometerKm: 41_220, upcomingMaintenanceCount: 1, overdueMaintenanceCount: 1,
            averageLPer100km: 8.2
        ),
        GarageVehicle(
            vin: "DEMO0000000000003", year: 2016, make: "Toyota", model: "Corolla", nickname: "Jordan's car",
            vehicleType: "Car", totalServiceRecords: 9, totalFuelRecords: 40, totalDocuments: 2,
            totalPhotos: 1, latestOdometerKm: 151_030, upcomingMaintenanceCount: 0, overdueMaintenanceCount: 0,
            averageLPer100km: 6.9
        ),
    ]

    /// A loop through town for the truck, so the demo map moves.
    private static let route: [CLLocationCoordinate2D] = [
        .init(latitude: 39.7840, longitude: -86.1620), .init(latitude: 39.7905, longitude: -86.1580),
        .init(latitude: 39.7960, longitude: -86.1490), .init(latitude: 39.7930, longitude: -86.1380),
        .init(latitude: 39.7850, longitude: -86.1340), .init(latitude: 39.7770, longitude: -86.1400),
        .init(latitude: 39.7760, longitude: -86.1520),
    ]

    static func live(at now: Date = Date()) -> LiveResponse {
        // Where the truck is on its loop, every ~4 minutes round.
        let t = now.timeIntervalSince1970.truncatingRemainder(dividingBy: 240) / 240
        let leg = Double(route.count) * t
        let i = Int(leg) % route.count
        let a = route[i], b = route[(i + 1) % route.count]
        let f = leg - Double(Int(leg))
        let truck = CLLocationCoordinate2D(
            latitude: a.latitude + (b.latitude - a.latitude) * f,
            longitude: a.longitude + (b.longitude - a.longitude) * f
        )
        let positions = [
            LivePosition(
                vin: vehicles[0].vin, nickname: "The Truck", year: 2019, make: "Ford", model: "F-150",
                vehicleType: "Truck", latitude: truck.latitude, longitude: truck.longitude, timestamp: now,
                speedKmh: 52, heading: nil, vehiclePhotoUrl: nil, driver: alex, phoneBatteryPct: 78, atPlace: nil
            ),
            LivePosition(
                vin: vehicles[1].vin, nickname: "2021 Honda CR-V", year: 2021, make: "Honda", model: "CR-V",
                vehicleType: "SUV", latitude: 39.7684, longitude: -86.1581, timestamp: now.addingTimeInterval(-3600),
                speedKmh: nil, heading: nil, vehiclePhotoUrl: nil, driver: sam, phoneBatteryPct: nil, atPlace: "Home"
            ),
        ]
        let people = [
            LivePerson(
                driver: alex, latitude: truck.latitude, longitude: truck.longitude, timestamp: now,
                speedKmh: 52, batteryPct: 78, atPlace: nil, inVin: vehicles[0].vin
            ),
            LivePerson(
                driver: sam, latitude: 39.7684, longitude: -86.1581, timestamp: now.addingTimeInterval(-600),
                speedKmh: nil, batteryPct: 64, atPlace: "Home", inVin: nil
            ),
            LivePerson(
                driver: jordan, latitude: 39.7745, longitude: -86.1765, timestamp: now.addingTimeInterval(-900),
                speedKmh: nil, batteryPct: 41, atPlace: "School", inVin: nil
            ),
        ]
        return LiveResponse(
            positions: positions,
            serverTime: now,
            drivers: [vehicles[0].vin: alex, vehicles[1].vin: sam, vehicles[2].vin: jordan],
            people: people
        )
    }

    static let profile = Profile(userId: 1, name: "Alex Rivera", avatarUrl: nil, shareLocation: true)
}

extension DemoData {
    /// Fill a throwaway garage with made-up vehicles, records and trips.
    @MainActor
    static func seed(_ context: ModelContext) {
        let day: TimeInterval = 86_400
        let now = Date()

        let truck = Car(name: "The Truck", year: 2019, make: "Ford", model: "F-150", vin: vehicles[0].vin, vehicleType: "Truck")
        truck.trim = "XLT SuperCrew"
        truck.engine = "3.5L 6-cyl"
        truck.odometerKm = 98_412
        truck.fuelLevelPct = 58
        truck.fuelUpdated = now
        truck.batteryVolts = 14.1
        truck.troubleCodes = "P0442"
        truck.parkedLatitude = 39.7840
        truck.parkedLongitude = -86.1620
        truck.parkedAt = now.addingTimeInterval(-1_800)
        truck.tankLiters = 98
        truck.plate = "TRK 4821"

        let crv = Car(name: "", year: 2021, make: "Honda", model: "CR-V", vin: vehicles[1].vin, vehicleType: "SUV")
        crv.trim = "EX-L"
        crv.odometerKm = 41_220
        crv.fuelLevelPct = 23
        crv.parkedLatitude = home.latitude
        crv.parkedLongitude = home.longitude
        crv.parkedAt = now.addingTimeInterval(-3_600)
        crv.plate = "8GFB582"

        let corolla = Car(name: "Jordan's car", year: 2016, make: "Toyota", model: "Corolla", vin: vehicles[2].vin, vehicleType: "Car")
        corolla.odometerKm = 151_030

        for car in [truck, crv, corolla] { context.insert(car) }

        func service(_ car: Car, _ kind: String, daysAgo: Double, km: Double, cost: Double, shop: String) {
            let entry = ServiceEntry(date: now.addingTimeInterval(-daysAgo * day), kind: kind, odometerKm: km, cost: cost, shop: shop)
            context.insert(entry)
            entry.car = car
        }
        service(truck, "Oil change", daysAgo: 64, km: 93_900, cost: 79.99, shop: "Quick Lube")
        service(truck, "Tire rotation", daysAgo: 64, km: 93_900, cost: 25, shop: "Quick Lube")
        service(truck, "Brakes", daysAgo: 210, km: 86_200, cost: 412.50, shop: "Main Street Auto")
        service(crv, "Oil change", daysAgo: 150, km: 33_000, cost: 64.99, shop: "Honda dealer")
        service(corolla, "Battery", daysAgo: 30, km: 150_600, cost: 189, shop: "Auto parts store")
        service(truck, "Cabin air filter", daysAgo: 120, km: 91_800, cost: 24.99, shop: "")
        // One with parts and labor, like a shop invoice.
        let detailed = ServiceEntry(date: now.addingTimeInterval(-330 * day), kind: "Oil change", odometerKm: 86_000, shop: "Main Street Auto")
        detailed.lineItems = [
            .init(name: "Full synthetic 5W-30", quantity: 6, unitPrice: 8.99),
            .init(name: "Oil filter", quantity: 1, unitPrice: 12.49),
            .init(name: "Labor", quantity: 1, unitPrice: 35),
        ]
        detailed.cost = detailed.lineItems.reduce(0) { $0 + $1.total }
        context.insert(detailed)
        detailed.car = truck
        for entry in truck.services ?? [] where entry.kind == "Cabin air filter" { entry.diy = true }
        let lift = ServiceEntry(date: now.addingTimeInterval(-180 * day), kind: "Bed liner", odometerKm: 88_500, cost: 549, shop: "Truck Outfitters")
        lift.code = "modification"
        lift.category = "mod"
        context.insert(lift)
        lift.car = truck

        func fuel(_ car: Car, daysAgo: Double, liters: Double, cost: Double, km: Double) {
            let entry = FuelEntry(date: now.addingTimeInterval(-daysAgo * day), liters: liters, totalCost: cost, odometerKm: km, station: "Speedway")
            entry.grade = "Regular"
            context.insert(entry)
            entry.car = car
        }
        fuel(truck, daysAgo: 48, liters: 82, cost: 71.30, km: 95_900)
        fuel(truck, daysAgo: 35, liters: 79, cost: 67.80, km: 96_500)
        fuel(truck, daysAgo: 21, liters: 85, cost: 69.40, km: 97_100)
        fuel(truck, daysAgo: 12, liters: 78, cost: 64.10, km: 97_700)
        fuel(truck, daysAgo: 3, liters: 80, cost: 66.20, km: 98_310)
        fuel(crv, daysAgo: 9, liters: 44, cost: 36.50, km: 40_700)
        fuel(crv, daysAgo: 2, liters: 41, cost: 34.10, km: 41_190)

        func reminder(_ car: Car, _ title: String, days: Double?, km: Double?, code: String = "", months: Int? = nil, everyKm: Double? = nil, starred: Bool = false) {
            let item = ReminderItem(title: title, dueDate: days.map { now.addingTimeInterval($0 * day) }, dueOdometerKm: km, repeatMonths: months, repeatKm: everyKm)
            item.code = code
            item.starred = starred
            context.insert(item)
            item.car = car
        }
        reminder(truck, "Oil change", days: 116, km: 101_950, code: "engine_oil_filter", months: 6, everyKm: 8_047, starred: true)
        reminder(truck, "Tire rotation", days: 116, km: 103_556, code: "tire_rotation", months: 6, everyKm: 9_656)
        reminder(truck, "Cabin air filter", days: 245, km: 115_940, code: "cabin_air_filter", months: 12, everyKm: 24_140)
        reminder(crv, "Oil change", days: -5, km: 41_000, code: "engine_oil_filter", months: 6, everyKm: 8_047, starred: true)
        reminder(corolla, "Inspection", days: 20, km: nil, code: "state_inspection", months: 12)

        func document(_ car: Car, _ kind: String, _ provider: String, number: String, cost: Double, startDaysAgo: Double, months: Int) {
            let doc = CarDocument(kind: kind)
            doc.provider = provider
            doc.number = number
            doc.cost = cost
            doc.startDate = now.addingTimeInterval(-startDaysAgo * day)
            doc.endDate = Calendar.current.date(byAdding: .month, value: months, to: doc.startDate ?? now)
            context.insert(doc)
            doc.car = car
        }
        document(truck, "insurance", "Hoosier Mutual", number: "HM-8203-2026", cost: 612, startDaysAgo: 300, months: 12)
        document(truck, "insurance", "Hoosier Mutual", number: "HM-8203-2025", cost: 588, startDaysAgo: 665, months: 12)
        document(truck, "registration", "Indiana BMV", number: "TRK 4821", cost: 144, startDaysAgo: 200, months: 12)
        document(crv, "insurance", "Hoosier Mutual", number: "HM-1170-2026", cost: 498, startDaysAgo: 90, months: 6)

        let shop = Shop(name: "Main Street Auto", kind: "mechanic")
        shop.phone = "(317) 555-0142"
        shop.favorite = true
        context.insert(shop)
        let tow = Shop(name: "24-hour towing", kind: "towing")
        tow.phone = "(317) 555-0199"
        context.insert(tow)

        let trip = Trip(start: now.addingTimeInterval(-2 * 3_600))
        context.insert(trip)
        trip.end = now.addingTimeInterval(-2 * 3_600 + 1_260)
        trip.distanceKm = 18.4
        trip.maxSpeedKmh = 104
        trip.fuelUsedLiters = 2.3
        trip.route = demoRoute
        trip.car = truck
        trip.hardBrakes = 1
        trip.speedingSeconds = 45

        try? context.save()
    }

    /// A drive across town for the demo trip.
    static let demoRoute: [[Double]] = [
        [39.7684, -86.1581, 0], [39.7712, -86.1580, 90], [39.7760, -86.1520, 220], [39.7850, -86.1340, 420],
        [39.7930, -86.1380, 600], [39.7960, -86.1490, 760], [39.7905, -86.1580, 950], [39.7840, -86.1620, 1260],
    ]

    static func familyWeek(weeksAgo: Int) -> FamilyWeek {
        let anchor = Date().addingTimeInterval(Double(-weeksAgo) * 7 * 86_400)
        let week = Calendar(identifier: .iso8601).dateInterval(of: .weekOfYear, for: anchor) ?? DateInterval(start: anchor, duration: 7 * 86_400)
        let names = [(1, "Alex Rivera"), (2, "Sam Rivera"), (3, "Jordan Rivera")]
        let people = names.map { id, name in
            let t = InsightTotals(drives: DemoDrives.drives(userId: id, in: week))
            return FamilyWeek.Person(userId: id, name: name, avatarUrl: nil, drives: t.trips, distanceKm: t.distanceKm, maxSpeedKmh: t.topSpeedKmh,
                                     hardBrakes: t.hardBrakes, rapidAccels: t.rapidAccels, speedingSeconds: t.speedingSeconds, phoneSeconds: t.phoneSeconds, score: t.score)
        }
        let monday = Calendar(identifier: .iso8601).dateInterval(of: .weekOfYear, for: Date().addingTimeInterval(Double(-weeksAgo) * 7 * 86_400))?.start ?? Date()
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        return FamilyWeek(
            weekStart: day.string(from: monday),
            drives: people.reduce(0) { $0 + $1.drives },
            distanceKm: people.reduce(0) { $0 + $1.distanceKm },
            hardBrakes: people.reduce(0) { $0 + $1.hardBrakes },
            rapidAccels: people.reduce(0) { $0 + $1.rapidAccels },
            speedingSeconds: people.reduce(0) { $0 + $1.speedingSeconds },
            phoneSeconds: people.reduce(0) { $0 + $1.phoneSeconds },
            topSpeedKmh: people.map(\.maxSpeedKmh).max() ?? 0,
            topSpeedUserId: people.max { $0.maxSpeedKmh < $1.maxSpeedKmh }?.userId,
            people: people
        )
    }
}
