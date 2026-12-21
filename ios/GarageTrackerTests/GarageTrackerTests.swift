import XCTest
@testable import GarageTracker

final class GarageTrackerTests: XCTestCase {
    func testServerAddressesAreTidied() {
        XCTAssertEqual(APIClient.normalize("garage.example.com/")?.absoluteString, "https://garage.example.com")
        XCTAssertEqual(APIClient.normalize(" http://192.168.1.5:8686 ")?.absoluteString, "http://192.168.1.5:8686")
        XCTAssertNil(APIClient.normalize("   "))
    }

    func testPairLinksAreRead() {
        let url = URL(string: "garagetracker://pair?server=https%3A%2F%2Fgarage.example.com&code=ABCD2345")!
        let link = AppModel.parsePairLink(url)
        XCTAssertEqual(link?.server.absoluteString, "https://garage.example.com")
        XCTAssertEqual(link?.code, "ABCD2345")
        XCTAssertNil(AppModel.parsePairLink(URL(string: "https://example.com/?code=1")!))
    }

    func testServerTimesWithAndWithoutZones() {
        let a = ServerDates.parse("2026-12-21T15:04:05")
        let b = ServerDates.parse("2026-12-21T15:04:05Z")
        let c = ServerDates.parse("2026-12-21T15:04:05.123456")
        XCTAssertNotNil(a)
        XCTAssertEqual(a, b)
        XCTAssertEqual(c!.timeIntervalSince(a!), 0.123, accuracy: 0.001)
    }

    func testDashboardDecimalsDecodeFromStrings() throws {
        let json = #"{"vehicles":[{"vin":"1GT","latest_odometer_km":"98412.50","average_l_per_100km":13.1,"total_service_records":2}]}"#
        let dashboard = try ServerDates.decoder.decode(Dashboard.self, from: Data(json.utf8))
        XCTAssertEqual(dashboard.vehicles.first?.latestOdometerKm?.value, 98412.5)
        XCTAssertEqual(dashboard.vehicles.first?.averageLPer100km?.value, 13.1)
        XCTAssertEqual(dashboard.vehicles.first?.totalFuelRecords, 0)
    }

    func testLiveResponseKeepsVinKeysAsIs() throws {
        let json = #"{"positions":[],"server_time":"2026-12-21T15:00:00","drivers":{"1GTR_ABC":{"user_id":1,"name":"Jared"}},"people":[]}"#
        let live = try ServerDates.decoder.decode(LiveResponse.self, from: Data(json.utf8))
        XCTAssertEqual(live.drivers["1GTR_ABC"]?.name, "Jared")
    }

    func testLocationReportUsesTraccarFields() {
        let point = TrackPoint(
            latitude: 39.9, longitude: -85.37, time: Date(timeIntervalSince1970: 1_700_000_000),
            speedMs: 10, course: 90, altitude: 300, accuracy: 8, battery: 77
        )
        let request = TrackingService.request(
            for: point, to: URL(string: "https://garage.example.com/api/v1/traccar")!, identifier: "mgt-ABC"
        )
        let query = URLComponents(url: request!.url!, resolvingAgainstBaseURL: false)!.queryItems!
        let values = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(values["id"], "mgt-ABC")
        XCTAssertEqual(values["timestamp"], "1700000000")
        XCTAssertEqual(values["speed"], "19.44")
        XCTAssertEqual(values["batt"], "77")
        XCTAssertEqual(request?.httpMethod, "POST")
    }

    func testPlaceLabels() {
        let alex = Driver(userId: 1, name: "Alex Rivera", avatarUrl: nil, markerColor: nil, seenAt: nil)
        let person = LivePerson(
            driver: alex, latitude: 0, longitude: 0, timestamp: Date(), speedKmh: nil,
            batteryPct: nil, atPlace: "Home", inVin: nil
        )
        XCTAssertEqual(MapLabel.person(person), "Alex at Home")
    }

    func testDemoHasPeopleAndVehicles() {
        let live = DemoData.live()
        XCTAssertFalse(live.people.isEmpty)
        XCTAssertFalse(live.positions.isEmpty)
    }
}
