import CoreLocation
import Foundation

/// Made-up people and vehicles for Demo mode: lets anyone (and App Review)
/// try the app without a server. Nothing here is sent anywhere.
enum DemoData {
    static let home = CLLocationCoordinate2D(latitude: 39.7684, longitude: -86.1581)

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
