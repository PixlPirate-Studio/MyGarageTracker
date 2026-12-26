import Foundation

// The few server shapes the watch needs (same as the iPhone app's).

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
