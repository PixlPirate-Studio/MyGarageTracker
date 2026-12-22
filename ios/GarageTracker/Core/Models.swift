import CoreLocation
import Foundation

// What the GarageTracker server sends. Field names follow the server's
// snake_case JSON through explicit CodingKeys (VIN keys in `drivers` must
// never be rewritten, so the decoder's snake_case strategy isn't used).

/// GET /api/app/info
struct ServerInfo: Decodable {
    let app: String
    let apiVersion: Int
    let serverVersion: String
    let authMode: String
    let signInReady: Bool

    enum CodingKeys: String, CodingKey {
        case app
        case apiVersion = "api_version"
        case serverVersion = "server_version"
        case authMode = "auth_mode"
        case signInReady = "sign_in_ready"
    }
}

/// A short session: the same bearer and CSRF tokens the website uses.
struct AppSession: Decodable {
    let accessToken: String
    let csrfToken: String
    let expiresIn: Int
    let userId: Int
    let username: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case csrfToken = "csrf_token"
        case expiresIn = "expires_in"
        case userId = "user_id"
        case username
    }
}

/// POST /api/app/login or /api/app/pair
struct SignedIn: Decodable {
    let deviceId: Int
    let deviceKey: String
    let session: AppSession

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case deviceKey = "device_key"
        case session
    }
}

struct Driver: Decodable, Hashable {
    let userId: Int
    let name: String
    let avatarUrl: String?
    let markerColor: String?
    let seenAt: Date?
    /// "photo", "custom" (their own map icon), "avatar", "icon"...
    var markerStyle: String? = nil
    var markerIcon: String? = nil
    var markerImageUrl: String? = nil

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case name
        case avatarUrl = "avatar_url"
        case markerColor = "marker_color"
        case seenAt = "seen_at"
        case markerStyle = "marker_style"
        case markerIcon = "marker_icon"
        case markerImageUrl = "marker_image_url"
    }

    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }

    var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map { String($0) }.joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}

struct LivePosition: Decodable, Identifiable, Hashable {
    let vin: String
    let nickname: String
    let year: Int?
    let make: String?
    let model: String?
    let vehicleType: String?
    let latitude: Double
    let longitude: Double
    let timestamp: Date
    let speedKmh: Double?
    let heading: Double?
    let vehiclePhotoUrl: String?
    let driver: Driver?
    let phoneBatteryPct: Double?
    let atPlace: String?

    var id: String { vin }
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    enum CodingKeys: String, CodingKey {
        case vin, nickname, year, make, model, latitude, longitude, timestamp, heading, driver
        case vehicleType = "vehicle_type"
        case speedKmh = "speed_kmh"
        case vehiclePhotoUrl = "vehicle_photo_url"
        case phoneBatteryPct = "phone_battery_pct"
        case atPlace = "at_place"
    }
}

struct LivePerson: Decodable, Identifiable, Hashable {
    let driver: Driver
    let latitude: Double
    let longitude: Double
    let timestamp: Date
    let speedKmh: Double?
    let batteryPct: Double?
    let atPlace: String?
    let inVin: String?

    var id: Int { driver.userId }
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    enum CodingKeys: String, CodingKey {
        case driver, latitude, longitude, timestamp
        case speedKmh = "speed_kmh"
        case batteryPct = "battery_pct"
        case atPlace = "at_place"
        case inVin = "in_vin"
    }
}

/// GET /api/tracking/live
struct LiveResponse: Decodable {
    var positions: [LivePosition]
    var serverTime: Date
    var drivers: [String: Driver]
    var people: [LivePerson]

    enum CodingKeys: String, CodingKey {
        case positions, drivers, people
        case serverTime = "server_time"
    }

    init(positions: [LivePosition], serverTime: Date, drivers: [String: Driver], people: [LivePerson]) {
        self.positions = positions
        self.serverTime = serverTime
        self.drivers = drivers
        self.people = people
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        positions = try c.decodeIfPresent([LivePosition].self, forKey: .positions) ?? []
        serverTime = try c.decodeIfPresent(Date.self, forKey: .serverTime) ?? Date()
        drivers = try c.decodeIfPresent([String: Driver].self, forKey: .drivers) ?? [:]
        people = try c.decodeIfPresent([LivePerson].self, forKey: .people) ?? []
    }
}

/// A number the server may send as a JSON number or as a decimal string.
struct FlexNumber: Decodable, Hashable {
    let value: Double

    init(_ value: Double) { self.value = value }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) {
            value = d
        } else if let s = try? c.decode(String.self), let d = Double(s) {
            value = d
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a number")
        }
    }
}

/// One vehicle tile, from GET /api/dashboard.
struct GarageVehicle: Decodable, Identifiable, Hashable {
    let vin: String
    let year: Int?
    let make: String?
    let model: String?
    let nickname: String?
    let vehicleType: String?
    let mainPhotoUrl: String?
    let totalServiceRecords: Int
    let totalFuelRecords: Int
    let totalDocuments: Int
    let totalPhotos: Int
    let latestOdometerKm: FlexNumber?
    let upcomingMaintenanceCount: Int
    let overdueMaintenanceCount: Int
    let averageLPer100km: FlexNumber?

    var id: String { vin }

    var title: String {
        if let nickname, !nickname.isEmpty { return nickname }
        let parts = [year.map(String.init), make, model].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? vin : parts.joined(separator: " ")
    }

    var subtitle: String? {
        guard let nickname, !nickname.isEmpty else { return nil }
        let parts = [year.map(String.init), make, model].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    enum CodingKeys: String, CodingKey {
        case vin, year, make, model, nickname
        case vehicleType = "vehicle_type"
        case mainPhotoUrl = "main_photo_url"
        case totalServiceRecords = "total_service_records"
        case totalFuelRecords = "total_fuel_records"
        case totalDocuments = "total_documents"
        case totalPhotos = "total_photos"
        case latestOdometerKm = "latest_odometer_km"
        case upcomingMaintenanceCount = "upcoming_maintenance_count"
        case overdueMaintenanceCount = "overdue_maintenance_count"
        case averageLPer100km = "average_l_per_100km"
    }

    init(
        vin: String, year: Int?, make: String?, model: String?, nickname: String?, vehicleType: String?,
        mainPhotoUrl: String? = nil, totalServiceRecords: Int = 0, totalFuelRecords: Int = 0,
        totalDocuments: Int = 0, totalPhotos: Int = 0, latestOdometerKm: Double? = nil,
        upcomingMaintenanceCount: Int = 0, overdueMaintenanceCount: Int = 0, averageLPer100km: Double? = nil
    ) {
        self.vin = vin
        self.year = year
        self.make = make
        self.model = model
        self.nickname = nickname
        self.vehicleType = vehicleType
        self.mainPhotoUrl = mainPhotoUrl
        self.totalServiceRecords = totalServiceRecords
        self.totalFuelRecords = totalFuelRecords
        self.totalDocuments = totalDocuments
        self.totalPhotos = totalPhotos
        self.latestOdometerKm = latestOdometerKm.map(FlexNumber.init)
        self.upcomingMaintenanceCount = upcomingMaintenanceCount
        self.overdueMaintenanceCount = overdueMaintenanceCount
        self.averageLPer100km = averageLPer100km.map(FlexNumber.init)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vin = try c.decode(String.self, forKey: .vin)
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        make = try c.decodeIfPresent(String.self, forKey: .make)
        model = try c.decodeIfPresent(String.self, forKey: .model)
        nickname = try c.decodeIfPresent(String.self, forKey: .nickname)
        vehicleType = try c.decodeIfPresent(String.self, forKey: .vehicleType)
        mainPhotoUrl = try c.decodeIfPresent(String.self, forKey: .mainPhotoUrl)
        totalServiceRecords = try c.decodeIfPresent(Int.self, forKey: .totalServiceRecords) ?? 0
        totalFuelRecords = try c.decodeIfPresent(Int.self, forKey: .totalFuelRecords) ?? 0
        totalDocuments = try c.decodeIfPresent(Int.self, forKey: .totalDocuments) ?? 0
        totalPhotos = try c.decodeIfPresent(Int.self, forKey: .totalPhotos) ?? 0
        latestOdometerKm = try? c.decodeIfPresent(FlexNumber.self, forKey: .latestOdometerKm)
        upcomingMaintenanceCount = try c.decodeIfPresent(Int.self, forKey: .upcomingMaintenanceCount) ?? 0
        overdueMaintenanceCount = try c.decodeIfPresent(Int.self, forKey: .overdueMaintenanceCount) ?? 0
        averageLPer100km = try? c.decodeIfPresent(FlexNumber.self, forKey: .averageLPer100km)
    }
}

struct Dashboard: Decodable {
    let vehicles: [GarageVehicle]
}

/// GET /api/profile/me
struct Profile: Decodable {
    let userId: Int
    let name: String
    let avatarUrl: String?
    var shareLocation: Bool
    var markerStyle: String? = nil
    var markerImageUrl: String? = nil
    var isAdmin: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case name
        case avatarUrl = "avatar_url"
        case shareLocation = "share_location"
        case markerStyle = "marker_style"
        case markerImageUrl = "marker_image_url"
        case isAdmin = "is_admin"
    }
}

/// POST /api/profile/me/trackers
struct TrackerCreated: Decodable {
    let deviceId: String
    let serverUrl: String
    let identifier: String

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case serverUrl = "server_url"
        case identifier
    }
}

/// PUT /api/profile/me/trackers/{id}/vehicle
struct TrackerInfo: Decodable {
    let deviceId: String
    let vin: String?
    let vehicleName: String?

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case vin
        case vehicleName = "vehicle_name"
    }
}

enum ServerDates {
    /// The server writes UTC times, sometimes without a zone and with or
    /// without fractions of a second. A time with no zone is UTC.
    static func parse(_ text: String) -> Date? {
        let withZone = text.hasSuffix("Z") || text.range(of: #"[+-]\d\d:?\d\d$"#, options: .regularExpression) != nil
        let full = withZone ? text : text + "Z"
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = fractional.date(from: full) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: full) { return d }
        // Microseconds: trim to milliseconds, which ISO8601DateFormatter reads.
        if let dot = full.firstIndex(of: ".") {
            let zoneStart = full[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) ?? full.endIndex
            let digits = full[full.index(after: dot)..<zoneStart].prefix(3)
            let trimmed = String(full[..<dot]) + "." + String(digits) + String(full[zoneStart...])
            return fractional.date(from: trimmed)
        }
        return nil
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let text = try c.decode(String.self)
            if let date = parse(text) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unreadable date: \(text)")
        }
        return d
    }()
}

/// GET /api/driving/report
struct DrivingReport: Decodable {
    let userId: Int
    let name: String
    let days: Int
    let drives: Int
    let distanceKm: Double
    let maxSpeedKmh: Double
    let hardBrakes: Int
    let rapidAccels: Int
    let speedingSeconds: Int
    let phoneSeconds: Int
    let score: Int?

    enum CodingKeys: String, CodingKey {
        case name, days, drives, score
        case userId = "user_id"
        case distanceKm = "distance_km"
        case maxSpeedKmh = "max_speed_kmh"
        case hardBrakes = "hard_brakes"
        case rapidAccels = "rapid_accels"
        case speedingSeconds = "speeding_seconds"
        case phoneSeconds = "phone_seconds"
    }

    static let demo = DrivingReport(
        userId: 1, name: "Alex Rivera", days: 7, drives: 12, distanceKm: 286, maxSpeedKmh: 121,
        hardBrakes: 2, rapidAccels: 1, speedingSeconds: 140, phoneSeconds: 0, score: 91
    )
}

/// GET /api/tracking/history (just the route).
struct HistoryDay: Decodable {
    struct Point: Decodable {
        let latitude: Double
        let longitude: Double
    }

    let points: [Point]
}

/// GET /api/circles
struct CircleMember: Decodable, Hashable {
    let userId: Int
    let name: String

    enum CodingKeys: String, CodingKey {
        case name
        case userId = "user_id"
    }
}

struct CircleInfo: Decodable, Hashable, Identifiable {
    let id: Int
    let name: String
    let members: [CircleMember]
}


// MARK: - Family: places, members, invites, alert settings

/// GET /api/places: a saved place like Home, with arrive and leave alerts.
struct Place: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var latitude: Double
    var longitude: Double
    var radiusM: Int
    var notify: Bool

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    enum CodingKeys: String, CodingKey {
        case id, name, latitude, longitude, notify
        case radiusM = "radius_m"
    }
}

/// GET /api/app/members
struct FamilyMember: Decodable, Hashable, Identifiable {
    let userId: Int
    let name: String
    let avatarUrl: String?
    let isAdmin: Bool
    let isYou: Bool
    let shareLocation: Bool
    let phones: Int

    var id: Int { userId }

    /// A Driver, so the usual avatar view can show it.
    var asDriver: Driver {
        Driver(userId: userId, name: name, avatarUrl: avatarUrl, markerColor: nil, seenAt: nil)
    }

    enum CodingKeys: String, CodingKey {
        case name, phones
        case userId = "user_id"
        case avatarUrl = "avatar_url"
        case isAdmin = "is_admin"
        case isYou = "is_you"
        case shareLocation = "share_location"
    }
}

/// POST /api/app/invite
struct Invite: Decodable, Hashable, Identifiable {
    let userId: Int
    let name: String
    let code: String
    let expiresIn: Int

    var id: String { code }

    enum CodingKeys: String, CodingKey {
        case name, code
        case userId = "user_id"
        case expiresIn = "expires_in"
    }
}

/// GET/PUT /api/safety/settings
struct FamilyAlertSettings: Codable, Hashable {
    var speedAlertKmh: Double
    var notifySafetyAlerts: Bool
    var notifyLowBattery: Bool

    enum CodingKeys: String, CodingKey {
        case speedAlertKmh = "speed_alert_kmh"
        case notifySafetyAlerts = "notify_safety_alerts"
        case notifyLowBattery = "notify_low_battery"
    }
}
