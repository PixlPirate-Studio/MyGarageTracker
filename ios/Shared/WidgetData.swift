import Foundation

/// What the Home Screen widgets show. The app writes this to the shared app
/// group after each refresh; the widgets only read it (they never go online,
/// so nothing about your family leaves the phone for them).
struct WidgetSnapshot: Codable {
    struct Person: Codable, Identifiable, Hashable {
        let id: Int
        let name: String
        let colorHex: String?
        /// "At Home", "Driving · 34 mph", "Paused sharing"
        let status: String
        let battery: Int?
        let updated: Date
        let isMe: Bool

        var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
        var initials: String {
            let parts = name.split(separator: " ").prefix(2)
            return parts.compactMap { $0.first.map(String.init) }.joined().uppercased()
        }
    }

    struct Due: Codable, Hashable {
        let title: String
        let code: String
        let symbol: String
        let colorHex: String
        /// "Next in about 3 weeks or 380 mi", "Overdue · 743 mi over"
        let text: String
        /// 0...1, how much life is left.
        let life: Double?
        /// "overdue", "soon", "good"
        let status: String
    }

    struct Car: Codable, Identifiable, Hashable {
        let id: String
        let title: String
        let subtitle: String?
        let odometer: String?
        let due: Due?
        let overdue: Int
        let spentThisMonth: Double
    }

    var people: [Person] = []
    var cars: [Car] = []
    var spentThisMonth: Double = 0
    var currencyCode: String = "USD"
    var groupName: String = "Family"
    var updated: Date = Date()

    static let appGroup = "group.com.pixlpirate.garagetracker"
    private static let key = "widget.snapshot"

    static func load() -> WidgetSnapshot? {
        guard let data = UserDefaults(suiteName: appGroup)?.data(forKey: key) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(self) else { return }
        UserDefaults(suiteName: Self.appGroup)?.set(data, forKey: Self.key)
    }

    /// Made-up data for the widget gallery and before the app has run.
    static let sample = WidgetSnapshot(
        people: [
            Person(id: 1, name: "Alex Rivera", colorHex: "#4C84E6", status: "At Home", battery: 82, updated: Date(), isMe: true),
            Person(id: 2, name: "Sam Rivera", colorHex: "#E8743B", status: "Driving · 34 mph", battery: 54, updated: Date(), isMe: false),
            Person(id: 3, name: "Jordan Rivera", colorHex: "#9B6CE0", status: "At School", battery: 14, updated: Date(), isMe: false),
        ],
        cars: [
            Car(id: "sample", title: "The Truck", subtitle: "2019 Ford F-150", odometer: "61,156 mi",
                due: Due(title: "Oil change", code: "engine_oil_filter", symbol: "drop.fill", colorHex: "#F0932B",
                         text: "Next in about 3 weeks or 380 mi", life: 0.22, status: "soon"),
                overdue: 0, spentThisMonth: 142.5),
        ],
        spentThisMonth: 212.38,
        groupName: "Rivera family"
    )
}

/// Links the widgets open in the app.
enum WidgetLink {
    static func person(_ id: Int) -> URL { URL(string: "garagetracker://person/\(id)")! }
    static func car(_ id: String) -> URL { URL(string: "garagetracker://car/\(id)")! }
    static func log(car: String?, code: String?) -> URL {
        var parts = URLComponents(string: "garagetracker://log")!
        parts.queryItems = [car.map { URLQueryItem(name: "car", value: $0) }, code.map { URLQueryItem(name: "code", value: $0) }].compactMap { $0 }
        return parts.url!
    }
    static func fuel(car: String?, scan: Bool = false) -> URL {
        var parts = URLComponents(string: "garagetracker://fuel")!
        var items = car.map { [URLQueryItem(name: "car", value: $0)] } ?? []
        if scan { items.append(URLQueryItem(name: "scan", value: "1")) }
        parts.queryItems = items.isEmpty ? nil : items
        return parts.url!
    }
    static let map = URL(string: "garagetracker://map")!
    static let garage = URL(string: "garagetracker://garage")!
}
