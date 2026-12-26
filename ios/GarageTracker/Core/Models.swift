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
    /// Their own vehicle (Garage: "Whose is it?"), for the vehicle looks.
    var carVin: String? = nil
    /// They paused sharing; the spot is only a rough area from before.
    var paused: Bool? = nil
    var pausedUntil: Date? = nil
    /// Only their rough area (about 2 km / 1 mi) is shared.
    var approximate: Bool? = nil

    var id: Int { driver.userId }
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    var isPaused: Bool { paused ?? false }
    var isApproximate: Bool { approximate ?? false }

    /// "Paused until 6:30 PM", "Rough area", or nil when sharing normally.
    var privacyNote: String? {
        if isPaused {
            if let pausedUntil {
                return "Paused until \(pausedUntil.formatted(date: .omitted, time: .shortened))"
            }
            return "Paused sharing"
        }
        return isApproximate ? "Rough area only" : nil
    }

    enum CodingKeys: String, CodingKey {
        case driver, latitude, longitude, timestamp, paused, approximate
        case speedKmh = "speed_kmh"
        case batteryPct = "battery_pct"
        case atPlace = "at_place"
        case inVin = "in_vin"
        case carVin = "car_vin"
        case pausedUntil = "paused_until"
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
    /// Whose vehicle it is on the family map.
    var personUserId: Int? = nil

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
        case personUserId = "person_user_id"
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
    var name: String
    let avatarUrl: String?
    var shareLocation: Bool
    var markerStyle: String? = nil
    var markerImageUrl: String? = nil
    var markerIcon: String? = nil
    var markerColor: String? = nil
    var isAdmin: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case name
        case avatarUrl = "avatar_url"
        case shareLocation = "share_location"
        case markerStyle = "marker_style"
        case markerImageUrl = "marker_image_url"
        case markerIcon = "marker_icon"
        case markerColor = "marker_color"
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
    /// Their latest drives (newest first).
    var recent: [DriveSummary]? = nil

    enum CodingKeys: String, CodingKey {
        case name, days, drives, score, recent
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
        var timestamp: Date? = nil
        var speedKmh: Double? = nil

        var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

        enum CodingKeys: String, CodingKey {
            case latitude, longitude, timestamp
            case speedKmh = "speed_kmh"
        }
    }

    /// A place someone stayed a while.
    struct Stop: Decodable, Hashable, Identifiable {
        let latitude: Double
        let longitude: Double
        let startedAt: Date
        let endedAt: Date
        let placeName: String?

        var id: Date { startedAt }
        var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

        enum CodingKeys: String, CodingKey {
            case latitude, longitude
            case startedAt = "started_at"
            case endedAt = "ended_at"
            case placeName = "place_name"
        }
    }

    var points: [Point]
    var stops: [Stop] = []

    enum CodingKeys: String, CodingKey { case points, stops }

    init(points: [Point], stops: [Stop]) {
        self.points = points
        self.stops = stops
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        points = try c.decode([Point].self, forKey: .points)
        stops = try c.decodeIfPresent([Stop].self, forKey: .stops) ?? []
    }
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
    /// "full" (live location, history, driving) or "light" (live location only).
    var sharing: String? = nil
    /// A temporary group ends then.
    var endsAt: Date? = nil

    var isLight: Bool { sharing == "light" }

    enum CodingKeys: String, CodingKey {
        case id, name, members, sharing
        case endsAt = "ends_at"
    }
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
    /// Days alerts are sent, Monday first ("1111100" = weekdays); nil = every day.
    var alertDays: String? = nil
    /// Alerts only between these (minutes after midnight); nil = all day.
    var alertStartMin: Int? = nil
    var alertEndMin: Int? = nil

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    var scheduleText: String? {
        guard notify else { return nil }
        var parts: [String] = []
        if let days = alertDays { parts.append(Weekdays.describe(days)) }
        if let start = alertStartMin, let end = alertEndMin {
            parts.append("\(Weekdays.clock(start))–\(Weekdays.clock(end))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    enum CodingKeys: String, CodingKey {
        case id, name, latitude, longitude, notify
        case radiusM = "radius_m"
        case alertDays = "alert_days"
        case alertStartMin = "alert_start_min"
        case alertEndMin = "alert_end_min"
    }
}

/// Helpers for "1111100"-style day strings (Monday first) and clock minutes.
enum Weekdays {
    static let short = ["M", "T", "W", "T", "F", "S", "S"]
    static let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    static func describe(_ days: String) -> String {
        switch days {
        case "1111111": return "Every day"
        case "1111100": return "Weekdays"
        case "0000011": return "Weekends"
        default:
            let picked = zip(days, names).filter { $0.0 == "1" }.map(\.1)
            return picked.isEmpty ? "Never" : picked.joined(separator: ", ")
        }
    }

    static func clock(_ minute: Int) -> String {
        var parts = DateComponents()
        parts.hour = minute / 60
        parts.minute = minute % 60
        let date = Calendar.current.date(from: parts) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func date(_ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
    }

    static func minute(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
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
    /// "Mom", "Partner", "Friend"...
    var role: String? = nil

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
        case role
    }
}

/// POST /api/app/invite
struct Invite: Decodable, Hashable, Identifiable {
    let userId: Int
    let name: String
    let code: String
    let expiresIn: Int
    /// The iCloud link that adds them (iCloud families). Server invites use the code.
    var link: String? = nil
    /// Name of the group they're joining, for the invite's preview.
    var groupName: String? = nil

    var id: String { code + (link ?? "") }

    enum CodingKeys: String, CodingKey {
        case name, code
        case userId = "user_id"
        case expiresIn = "expires_in"
    }
}

/// GET/PUT /api/safety/settings: the family's alert and privacy switches.
struct FamilyAlertSettings: Codable, Hashable {
    var speedAlertKmh: Double
    var notifySafetyAlerts: Bool
    var notifyLowBattery: Bool
    var notifyPlaceAlerts = true
    var notifyArrivalAlerts = true
    var notifyWeatherAlerts = true
    var notifyDriveCompleted = false
    var notifyFlights = true
    var notifyPetRoutines = true
    var notifyInactivity = true
    var allowPause = true
    var allowArea = true
    var viewLog = true
    var guestLinks = true

    init(speedAlertKmh: Double, notifySafetyAlerts: Bool, notifyLowBattery: Bool) {
        self.speedAlertKmh = speedAlertKmh
        self.notifySafetyAlerts = notifySafetyAlerts
        self.notifyLowBattery = notifyLowBattery
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        speedAlertKmh = try c.decodeIfPresent(Double.self, forKey: .speedAlertKmh) ?? 0
        notifySafetyAlerts = try c.decodeIfPresent(Bool.self, forKey: .notifySafetyAlerts) ?? true
        notifyLowBattery = try c.decodeIfPresent(Bool.self, forKey: .notifyLowBattery) ?? true
        notifyPlaceAlerts = try c.decodeIfPresent(Bool.self, forKey: .notifyPlaceAlerts) ?? true
        notifyArrivalAlerts = try c.decodeIfPresent(Bool.self, forKey: .notifyArrivalAlerts) ?? true
        notifyWeatherAlerts = try c.decodeIfPresent(Bool.self, forKey: .notifyWeatherAlerts) ?? true
        notifyDriveCompleted = try c.decodeIfPresent(Bool.self, forKey: .notifyDriveCompleted) ?? false
        notifyFlights = try c.decodeIfPresent(Bool.self, forKey: .notifyFlights) ?? true
        notifyPetRoutines = try c.decodeIfPresent(Bool.self, forKey: .notifyPetRoutines) ?? true
        notifyInactivity = try c.decodeIfPresent(Bool.self, forKey: .notifyInactivity) ?? true
        allowPause = try c.decodeIfPresent(Bool.self, forKey: .allowPause) ?? true
        allowArea = try c.decodeIfPresent(Bool.self, forKey: .allowArea) ?? true
        viewLog = try c.decodeIfPresent(Bool.self, forKey: .viewLog) ?? true
        guestLinks = try c.decodeIfPresent(Bool.self, forKey: .guestLinks) ?? true
    }

    var body: [String: Any?] {
        [
            "speed_alert_kmh": speedAlertKmh,
            "notify_safety_alerts": notifySafetyAlerts,
            "notify_low_battery": notifyLowBattery,
            "notify_place_alerts": notifyPlaceAlerts,
            "notify_arrival_alerts": notifyArrivalAlerts,
            "notify_weather_alerts": notifyWeatherAlerts,
            "notify_drive_completed": notifyDriveCompleted,
            "notify_flights": notifyFlights,
            "notify_pet_routines": notifyPetRoutines,
            "notify_inactivity": notifyInactivity,
            "privacy_allow_pause": allowPause,
            "privacy_allow_area": allowArea,
            "privacy_view_log": viewLog,
            "privacy_guest_links": guestLinks,
        ]
    }

    enum CodingKeys: String, CodingKey {
        case speedAlertKmh = "speed_alert_kmh"
        case notifySafetyAlerts = "notify_safety_alerts"
        case notifyLowBattery = "notify_low_battery"
        case notifyPlaceAlerts = "notify_place_alerts"
        case notifyArrivalAlerts = "notify_arrival_alerts"
        case notifyWeatherAlerts = "notify_weather_alerts"
        case notifyDriveCompleted = "notify_drive_completed"
        case notifyFlights = "notify_flights"
        case notifyPetRoutines = "notify_pet_routines"
        case notifyInactivity = "notify_inactivity"
        case allowPause = "privacy_allow_pause"
        case allowArea = "privacy_allow_area"
        case viewLog = "privacy_view_log"
        case guestLinks = "privacy_guest_links"
    }
}

/// GET/POST /api/privacy/me
struct PrivacyState: Decodable, Hashable {
    var paused = false
    var pausedUntil: Date?
    var approximate = false
    var approxUntil: Date?
    var canPause = true
    var canShareArea = true
    var guestLinks = true
    var viewLog = true

    enum CodingKeys: String, CodingKey {
        case paused, approximate
        case pausedUntil = "paused_until"
        case approxUntil = "approx_until"
        case canPause = "can_pause"
        case canShareArea = "can_share_area"
        case guestLinks = "guest_links"
        case viewLog = "view_log"
    }
}

/// GET /api/privacy/views
struct LocationViewer: Decodable, Hashable, Identifiable {
    let userId: Int
    let name: String
    let avatarUrl: String?
    let lastAt: Date
    let times: Int

    var id: Int { userId }

    enum CodingKeys: String, CodingKey {
        case name, times
        case userId = "user_id"
        case avatarUrl = "avatar_url"
        case lastAt = "last_at"
    }
}

/// /api/privacy/links
struct GuestLink: Decodable, Hashable, Identifiable {
    let id: Int
    let label: String
    let createdAt: Date
    let expiresAt: Date
    let path: String?

    enum CodingKeys: String, CodingKey {
        case id, label, path
        case createdAt = "created_at"
        case expiresAt = "expires_at"
    }
}

/// /api/arrival-rules: "Alert if Sam isn't at School by 8:00 on weekdays",
/// or a curfew ("be_at").
struct ArrivalRule: Codable, Hashable, Identifiable {
    var id: Int
    var userId: Int
    var placeId: Int
    var kind: String
    var days: String
    var minute: Int
    var enabled: Bool
    var personName: String
    var placeName: String

    var isCurfew: Bool { kind == "be_at" }

    var summary: String {
        isCurfew
            ? "Curfew: \(personName) at \(placeName) at \(Weekdays.clock(minute))"
            : "\(personName) at \(placeName) by \(Weekdays.clock(minute))"
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, days, minute, enabled
        case userId = "user_id"
        case placeId = "place_id"
        case personName = "person_name"
        case placeName = "place_name"
    }
}



// MARK: - Driving reports

/// One drive, as the family server keeps it.
struct DriveSummary: Decodable, Hashable, Identifiable {
    let id: Int
    let startedAt: Date
    let endedAt: Date
    let distanceKm: Double
    let maxSpeedKmh: Double
    let hardBrakes: Int
    let rapidAccels: Int
    let speedingSeconds: Int
    let phoneSeconds: Int
    let score: Int

    var events: Int { hardBrakes + rapidAccels + (speedingSeconds > 30 ? 1 : 0) + (phoneSeconds > 30 ? 1 : 0) }

    enum CodingKeys: String, CodingKey {
        case id, score
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case distanceKm = "distance_km"
        case maxSpeedKmh = "max_speed_kmh"
        case hardBrakes = "hard_brakes"
        case rapidAccels = "rapid_accels"
        case speedingSeconds = "speeding_seconds"
        case phoneSeconds = "phone_seconds"
    }
}

/// GET /api/driving/family: everyone's driving for one week.
struct FamilyWeek: Decodable, Hashable {
    struct Person: Decodable, Hashable, Identifiable {
        let userId: Int
        let name: String
        let avatarUrl: String?
        let drives: Int
        let distanceKm: Double
        let maxSpeedKmh: Double
        let hardBrakes: Int
        let rapidAccels: Int
        let speedingSeconds: Int
        let phoneSeconds: Int
        let score: Int?

        var id: Int { userId }
        var driver: Driver { Driver(userId: userId, name: name, avatarUrl: avatarUrl, markerColor: nil, seenAt: nil) }
        var riskyEvents: Int { hardBrakes + rapidAccels + speedingSeconds / 60 + phoneSeconds / 60 }

        enum CodingKeys: String, CodingKey {
            case name, drives, score
            case userId = "user_id"
            case avatarUrl = "avatar_url"
            case distanceKm = "distance_km"
            case maxSpeedKmh = "max_speed_kmh"
            case hardBrakes = "hard_brakes"
            case rapidAccels = "rapid_accels"
            case speedingSeconds = "speeding_seconds"
            case phoneSeconds = "phone_seconds"
        }
    }

    let weekStart: String
    let drives: Int
    let distanceKm: Double
    let hardBrakes: Int
    let rapidAccels: Int
    let speedingSeconds: Int
    let phoneSeconds: Int
    let topSpeedKmh: Double
    let topSpeedUserId: Int?
    let people: [Person]

    enum CodingKeys: String, CodingKey {
        case drives, people
        case weekStart = "week_start"
        case distanceKm = "distance_km"
        case hardBrakes = "hard_brakes"
        case rapidAccels = "rapid_accels"
        case speedingSeconds = "speeding_seconds"
        case phoneSeconds = "phone_seconds"
        case topSpeedKmh = "top_speed_kmh"
        case topSpeedUserId = "top_speed_user_id"
    }
}

// MARK: - Pets and items

struct Pet: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var kind: String
    var description: String
    var breed: String = ""
    var color: String = ""
    var weightKg: Double? = nil
    var sex: String = ""
    var birthday: String? = nil
    var photoUrl: String? = nil
    var lostSince: Date? = nil
    var lostLatitude: Double? = nil
    var lostLongitude: Double? = nil

    var isLost: Bool { lostSince != nil }
    var symbol: String {
        switch kind {
        case "dog": return "dog.fill"
        case "cat": return "cat.fill"
        case "bird": return "bird.fill"
        default: return "pawprint.fill"
        }
    }
    var driver: Driver { Driver(userId: -id, name: name, avatarUrl: photoUrl, markerColor: nil, seenAt: nil) }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, description, breed, color, sex, birthday
        case weightKg = "weight_kg"
        case photoUrl = "photo_url"
        case lostSince = "lost_since"
        case lostLatitude = "lost_latitude"
        case lostLongitude = "lost_longitude"
    }

    init(id: Int, name: String, kind: String, description: String = "") {
        self.id = id
        self.name = name
        self.kind = kind
        self.description = description
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "dog"
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        breed = try c.decodeIfPresent(String.self, forKey: .breed) ?? ""
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? ""
        weightKg = try c.decodeIfPresent(Double.self, forKey: .weightKg)
        sex = try c.decodeIfPresent(String.self, forKey: .sex) ?? ""
        birthday = try c.decodeIfPresent(String.self, forKey: .birthday)
        photoUrl = try c.decodeIfPresent(String.self, forKey: .photoUrl)
        lostSince = try c.decodeIfPresent(Date.self, forKey: .lostSince)
        lostLatitude = try c.decodeIfPresent(Double.self, forKey: .lostLatitude)
        lostLongitude = try c.decodeIfPresent(Double.self, forKey: .lostLongitude)
    }
}

struct PetRoutine: Codable, Hashable, Identifiable {
    var id: Int
    var petId: Int
    var title: String
    var minute: Int
    var days: String
    var notes: String
    var enabled: Bool

    enum CodingKeys: String, CodingKey {
        case id, title, minute, days, notes, enabled
        case petId = "pet_id"
    }
}

struct TrackedItem: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var icon: String
    var latitude: Double? = nil
    var longitude: Double? = nil
    var seenAt: Date? = nil
    var batteryPct: Double? = nil
    var hasTracker: Bool = false

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return .init(latitude: latitude, longitude: longitude)
    }

    var symbol: String { TrackedItem.symbol(for: icon) }

    static let icons = ["keys", "bag", "backpack", "wallet", "bike", "luggage", "other"]

    static func symbol(for icon: String) -> String {
        switch icon {
        case "keys": return "key.fill"
        case "bag": return "bag.fill"
        case "backpack": return "backpack.fill"
        case "wallet": return "wallet.pass.fill"
        case "bike": return "bicycle"
        case "luggage": return "suitcase.rolling.fill"
        default: return "tag.fill"
        }
    }

    static func label(for icon: String) -> String {
        switch icon {
        case "keys": return "Keys"
        case "bag": return "Bag"
        case "backpack": return "Backpack"
        case "wallet": return "Wallet"
        case "bike": return "Bike"
        case "luggage": return "Luggage"
        default: return "Other"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, icon, latitude, longitude
        case seenAt = "seen_at"
        case batteryPct = "battery_pct"
        case hasTracker = "has_tracker"
    }
}

struct ItemTrackerSetup: Decodable, Hashable {
    let serverUrl: String
    let identifier: String

    enum CodingKeys: String, CodingKey {
        case identifier
        case serverUrl = "server_url"
    }
}

// MARK: - Suggestions

struct PlaceSuggestion: Decodable, Hashable, Identifiable {
    let latitude: Double
    let longitude: Double
    let days: Int
    let names: [String]

    var id: String { "\(latitude),\(longitude)" }
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

extension Driver: Identifiable {
    var id: Int { userId }
}
