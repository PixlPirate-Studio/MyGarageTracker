import Foundation

struct APIError: LocalizedError {
    let status: Int
    let message: String

    var errorDescription: String? { message }

    static func from(status: Int, data: Data) -> APIError {
        // FastAPI errors look like {"detail": "..."} or {"detail": [{"msg": "..."}]}.
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let text = object["detail"] as? String { return APIError(status: status, message: text) }
            if let list = object["detail"] as? [[String: Any]], let first = list.first?["msg"] as? String {
                return APIError(status: status, message: first)
            }
        }
        switch status {
        case 401: return APIError(status: status, message: "Please sign in again.")
        case 403: return APIError(status: status, message: "You don't have access to that.")
        case 404: return APIError(status: status, message: "Not found on this server.")
        default: return APIError(status: status, message: "The server answered with an error (\(status)).")
        }
    }
}

/// Talks to one GarageTracker server.
///
/// The app keeps a long-lived device key and trades it for a short session
/// (bearer + CSRF token) whenever it needs one, then retries once on a 401.
actor APIClient {
    let server: URL
    private var deviceKey: String?
    private var session: AppSession?
    private var sessionExpires = Date.distantPast
    /// Who's signed in (once a session has been made).
    var userId: Int? { session?.userId }
    private let urlSession: URLSession

    init(server: URL, deviceKey: String?) {
        self.server = server
        self.deviceKey = deviceKey
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        urlSession = URLSession(configuration: config)
    }

    // MARK: - Addresses

    /// Turns what someone typed ("garage.example.com", "http://192.168.1.5:8686/")
    /// into a server address. No scheme means https.
    static func normalize(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            text = "https://" + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// A server path ("/api/...") or a full URL, as a URL on this server.
    nonisolated func url(for path: String) -> URL? {
        if path.hasPrefix("http://") || path.hasPrefix("https://") { return URL(string: path) }
        let clean = path.hasPrefix("/") ? path : "/" + path
        return URL(string: server.absoluteString + clean)
    }

    // MARK: - Signing in

    static func info(server: URL) async throws -> ServerInfo {
        guard let url = URL(string: server.absoluteString + "/api/app/info") else {
            throw APIError(status: 0, message: "That address doesn't look right.")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw APIError(
                status: 0,
                message: "Couldn't reach that server. Check the address, and that your phone can reach it."
            )
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let info = try? ServerDates.decoder.decode(ServerInfo.self, from: data),
              info.app == "GarageTracker"
        else {
            throw APIError(
                status: status,
                message: "That server answered, but it isn't a GarageTracker server (or it needs updating)."
            )
        }
        return info
    }

    func login(username: String, password: String, deviceName: String) async throws -> SignedIn {
        let signed: SignedIn = try await unauthenticated(
            "/api/app/login", body: ["username": username, "password": password, "device_name": deviceName]
        )
        adopt(signed)
        return signed
    }

    func pair(code: String, deviceName: String) async throws -> SignedIn {
        let signed: SignedIn = try await unauthenticated(
            "/api/app/pair", body: ["code": code, "device_name": deviceName]
        )
        adopt(signed)
        return signed
    }

    private func adopt(_ signed: SignedIn) {
        deviceKey = signed.deviceKey
        session = signed.session
        sessionExpires = Date().addingTimeInterval(TimeInterval(signed.session.expiresIn))
    }

    private func unauthenticated<T: Decodable>(_ path: String, body: [String: Any]) async throws -> T {
        guard let url = url(for: path) else { throw APIError(status: 0, message: "Bad address") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await transport(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw APIError.from(status: status, data: data) }
        return try ServerDates.decoder.decode(T.self, from: data)
    }

    // MARK: - Sessions

    private func freshSession(force: Bool = false) async throws -> AppSession {
        if !force, let session, sessionExpires.timeIntervalSinceNow > 60 { return session }
        guard let deviceKey else { throw APIError(status: 401, message: "Please sign in again.") }
        let renewed: AppSession = try await unauthenticated("/api/app/session", body: ["device_key": deviceKey])
        session = renewed
        sessionExpires = Date().addingTimeInterval(TimeInterval(renewed.expiresIn))
        return renewed
    }

    // MARK: - Requests

    func get<T: Decodable>(_ path: String) async throws -> T {
        let data = try await raw("GET", path, body: nil)
        return try ServerDates.decoder.decode(T.self, from: data)
    }

    func send<T: Decodable>(_ method: String, _ path: String, body: [String: Any?]) async throws -> T {
        let data = try await raw(method, path, body: body)
        return try ServerDates.decoder.decode(T.self, from: data)
    }

    func sendNoContent(_ method: String, _ path: String, body: [String: Any?]? = nil) async throws {
        _ = try await raw(method, path, body: body)
    }

    /// Bytes from the server (photos), signed in.
    func data(_ path: String) async throws -> Data {
        try await raw("GET", path, body: nil)
    }

    private func raw(_ method: String, _ path: String, body: [String: Any?]?) async throws -> Data {
        var data: Data?
        if let body {
            data = try JSONSerialization.data(withJSONObject: body.mapValues { $0 ?? NSNull() })
        }
        return try await perform(method, path, data: data, contentType: body == nil ? nil : "application/json")
    }

    private func perform(_ method: String, _ path: String, data body: Data?, contentType: String?, retried: Bool = false) async throws -> Data {
        guard let url = url(for: path) else { throw APIError(status: 0, message: "Bad address") }
        let current = try await freshSession(force: retried)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(current.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(current.csrfToken, forHTTPHeaderField: "X-CSRF-Token")
        if let body, let contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await transport(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 && !retried {
            return try await perform(method, path, data: body, contentType: contentType, retried: true)
        }
        guard (200..<300).contains(status) else { throw APIError.from(status: status, data: data) }
        return data
    }

    /// Upload one file as a form ("file" field), like the website does.
    func upload<T: Decodable>(_ path: String, file: Data, filename: String, mime: String) async throws -> T {
        let boundary = "gt-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\nContent-Type: \(mime)\r\n\r\n".utf8))
        body.append(file)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let data = try await perform("POST", path, data: body, contentType: "multipart/form-data; boundary=\(boundary)")
        return try ServerDates.decoder.decode(T.self, from: data)
    }

    private func transport(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await urlSession.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw error
        } catch {
            throw APIError(status: 0, message: "Couldn't connect. Check your internet connection.")
        }
    }
}
