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

    // MARK: - OBD2

    func testOBDSpeedAndRPM() {
        XCTAssertEqual(OBDParser.data(forPID: 0x0D, in: "410D3C\r\r").flatMap(OBDParser.speedKmh), 60)
        XCTAssertEqual(OBDParser.data(forPID: 0x0C, in: "41 0C 1A F8").flatMap(OBDParser.rpm), 1726)
        XCTAssertNil(OBDParser.data(forPID: 0x0D, in: "NO DATA"))
    }

    func testOBDFuelAndOdometer() {
        XCTAssertEqual(OBDParser.data(forPID: 0x2F, in: "412F80").flatMap(OBDParser.percent)!, 50.2, accuracy: 0.1)
        XCTAssertEqual(OBDParser.data(forPID: 0xA6, in: "41A6000F05A0").flatMap(OBDParser.odometerKm), 98_448)
    }

    func testOBDSupportedPIDs() {
        let supported = OBDParser.supported(base: 0x00, OBDParser.data(forPID: 0x00, in: "4100BE1FA813")!)
        XCTAssertTrue(supported.contains(0x0C))
        XCTAssertTrue(supported.contains(0x0D))
        XCTAssertTrue(supported.contains(0x20))
    }

    func testTroubleCodes() {
        XCTAssertEqual(OBDParser.troubleCodes("43 01 33 00 00 00 00"), ["P0133"])
        XCTAssertEqual(OBDParser.troubleCodes("430201330442"), ["P0133", "P0442"])
        XCTAssertEqual(OBDParser.troubleCodes("4300"), [])
        XCTAssertTrue(TroubleCodeInfo.describe("P0442").contains("gas cap"))
    }

    func testVINFromCar() {
        let reply = "014\r0:4902014A4D31\r1:4E4334383232\r2:38303036393933"
        XCTAssertNil(OBDParser.vin("NO DATA"))
        _ = OBDParser.vin(reply)
        XCTAssertEqual(VINScannerView.vin(in: "VIN 1M8GDM9AXKP042788"), "1M8GDM9AXKP042788")
        XCTAssertEqual(VINScannerView.vin(in: "I1M8GDM9AXKP042788"), "1M8GDM9AXKP042788")
        XCTAssertTrue(VINDecoder.checkDigitOK("1M8GDM9AXKP042788"))
    }

    // MARK: - Receipts

    func testReceiptReading() {
        let found = ReceiptReader.read([
            "SPEEDWAY #1234", "PUMP 05 UNLEADED", "GALLONS 15.234", "PRICE/GAL $3.459", "FUEL SALE $52.69",
        ])
        if Units.gallons {
            XCTAssertEqual(found.amount, 15.234)
            XCTAssertEqual(found.unitPrice, 3.459)
        }
        XCTAssertEqual(found.total, 52.69)
        XCTAssertEqual(found.station, "Speedway")
    }

    @MainActor
    func testOilLifeAndEconomy() {
        let container = LocalStore.memory()
        let context = container.mainContext
        let car = Car(name: "Test", year: 2014, make: "GMC", model: "Sierra")
        context.insert(car)
        car.odometerKm = 10_000
        car.oilIntervalKm = 8_000
        let oil = ServiceEntry(kind: "Oil change", odometerKm: 6_000)
        context.insert(oil)
        oil.car = car
        XCTAssertEqual(car.oilLife!, 0.5, accuracy: 0.001)
        for (when, liters, km) in [(0.0, 50.0, 1_000.0), (100.0, 60.0, 1_500.0)] {
            let fill = FuelEntry(date: Date(timeIntervalSince1970: when), liters: liters, odometerKm: km)
            context.insert(fill)
            fill.car = car
        }
        XCTAssertEqual(car.averageLPer100km!, 12, accuracy: 0.001)
        withExtendedLifetime(container) {}
    }

    @MainActor
    func testTripScore() {
        let container = LocalStore.memory()
        let trip = Trip()
        container.mainContext.insert(trip)
        defer { withExtendedLifetime(container) {} }
        XCTAssertEqual(trip.score, 100)
        trip.hardBrakes = 2
        trip.speedingSeconds = 120
        XCTAssertEqual(trip.score, 86)
        trip.phoneSeconds = 6000
        XCTAssertEqual(trip.score, 0)
    }

    func testSafetyEventDecoding() throws {
        let json = #"[{"id":3,"user_id":2,"name":"Sam","avatar_url":null,"kind":"sos","latitude":39.9,"longitude":-85.4,"message":"","created_at":"2026-12-21T20:00:00","resolved_at":null}]"#
        let events = try ServerDates.decoder.decode([SafetyEvent].self, from: Data(json.utf8))
        XCTAssertEqual(events.first?.title, "Sam needs help (SOS)")
    }
}
