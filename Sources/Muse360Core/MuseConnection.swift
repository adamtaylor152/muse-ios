import Foundation

/// The one owner of this device's sign-in: which address the server is reached at, the token, and renewing it.
///
/// Every request goes through here. A refresh token works once, and using an old one again signs the device out, so
/// two clients renewing side by side would end the sign-in: a renewal under way is shared by everyone who needs it.
public actor MuseConnection {
    private let store: SessionStoring
    private let urlSession: URLSession
    private var session: StoredServerSession?
    private var activeBaseUrl: String?
    private var activeRoute: ConnectionRoute = .direct
    private var renewal: Task<StoredServerSession, Error>?

    public init(store: SessionStoring, urlSession: URLSession = .shared) {
        self.store = store
        self.urlSession = urlSession
        self.session = store.load()
    }

    public func currentRoute() -> ConnectionRoute { activeRoute }
    public func currentSession() -> StoredServerSession? { session }

    /// Forgets the sign-in on this device only. `signOut` also ends it on the server.
    public func forget() {
        renewal?.cancel()
        renewal = nil
        session = nil
        store.clear()
        activeBaseUrl = nil
        activeRoute = .direct
    }

    public func signOut() async {
        // The server may be out of reach; the device is signed out here either way.
        _ = try? await data("/api/v1/auth/logout", method: "POST")
        forget()
    }

    // MARK: - Signing in

    public func discover(at rawUrl: String) async throws -> ServerDiscoveryInfo {
        try Self.decode(await open(Self.normalizeBaseUrl(rawUrl), "/api/v1/music/discovery"))
    }

    public func signIn(serverUrl: String, username: String, password: String, device: DeviceIdentity) async throws -> StoredServerSession {
        try await signIn(serverUrl: serverUrl, path: "/api/v1/auth/mobile/login", body: [
            "username": username, "password": password,
        ], device: device)
    }

    public func redeemPairingCode(serverUrl: String, code: String, device: DeviceIdentity) async throws -> StoredServerSession {
        try await signIn(serverUrl: serverUrl, path: "/api/v1/auth/mobile/pair/redeem", body: ["code": code], device: device)
    }

    private func signIn(serverUrl: String, path: String, body: [String: String], device: DeviceIdentity) async throws -> StoredServerSession {
        let base = Self.normalizeBaseUrl(serverUrl)
        let auth: MobileAuthSessionResponse = try Self.decode(await open(base, path, body: body.merging(device.fields) { $1 }))
        return adopt(StoredServerSession(
            serverId: auth.server?.serverId ?? base, serverName: auth.server?.serverName ?? "Muse 360",
            lanUrl: auth.server?.lanUrl, publicUrl: auth.server?.publicUrl, fallbackUrl: base,
            accessToken: auth.accessToken, refreshToken: auth.refreshToken, expiresAt: auth.accessExpiresAt,
            user: auth.user, imageCdn: auth.server?.imageCdn, certificate: auth.certificate
        ), at: base)
    }

    /// Asks the server for a short code to show on this screen.
    public func startDeviceSignIn(serverUrl: String, device: DeviceIdentity) async throws -> DeviceCode {
        try Self.decode(await open(Self.normalizeBaseUrl(serverUrl), "/api/v1/auth/device/start", body: device.fields))
    }

    /// Asks whether the code was approved. Nil until someone decides; throws `code == "device-code-gone"` when it is over.
    public func pollDeviceSignIn(serverUrl: String, code: DeviceCode) async throws -> StoredServerSession? {
        let base = Self.normalizeBaseUrl(serverUrl)
        let answer: DeviceApproval = try Self.decode(await open(base, "/api/v1/auth/device/poll", body: ["deviceCode": code.deviceCode]))
        guard answer.status == "approved", let access = answer.accessToken, let refresh = answer.refreshToken, let user = answer.user else { return nil }
        let info = try? await discover(at: base)
        return adopt(StoredServerSession(
            serverId: info?.serverId ?? base, serverName: info?.serverName ?? "Muse 360",
            lanUrl: info?.lanUrl, publicUrl: info?.publicUrl, fallbackUrl: base,
            accessToken: access, refreshToken: refresh, expiresAt: answer.accessExpiresAt ?? "",
            user: user, imageCdn: info?.imageCdn, certificate: answer.server?.certificate
        ), at: base)
    }

    private func adopt(_ new: StoredServerSession, at base: String) -> StoredServerSession {
        renewal?.cancel()
        renewal = nil
        keep(new)
        activeBaseUrl = base
        activeRoute = .direct
        return new
    }

    /// Kept in memory whatever the store says: a full keychain must not lose a token pair that only works once.
    private func keep(_ new: StoredServerSession) {
        session = new
        do { try store.save(new) } catch { NSLog("Muse could not save the sign-in: %@", error.localizedDescription) }
    }

    // MARK: - Requests

    /// A request as the signed-in person, renewing the token once if the server says it has ended.
    public func data(_ path: String, method: String = "GET", body: (any Encodable & Sendable)? = nil) async throws -> Data {
        guard let session else { throw Muse360APIError.notAuthenticated }
        let base = await resolveBaseUrl(for: session)
        let encoded = try body.map { try JSONEncoder().encode($0) }
        let (status, data) = try await send(base, path, method, token: session.accessToken, body: encoded)
        guard status == 401 else { return try Self.checked(status, data) }
        let renewed = try await renew(after: session.accessToken, base: base)
        let (again, second) = try await send(base, path, method, token: renewed.accessToken, body: encoded)
        return try Self.checked(again, second)
    }

    public nonisolated func value<T: Decodable>(_ path: String, method: String = "GET", body: (any Encodable & Sendable)? = nil) async throws -> T {
        try Self.decode(await data(path, method: method, body: body))
    }

    /// A full address on the server for a path the API gave, by the route in use.
    public func url(_ path: String) async throws -> URL {
        guard let session else { throw Muse360APIError.notAuthenticated }
        let raw = await resolveBaseUrl(for: session) + path
        guard let url = URL(string: raw) else { throw Muse360APIError.invalidURL(raw) }
        return url
    }

    private func renew(after ended: String, base: String) async throws -> StoredServerSession {
        // Someone else renewed while this request was on its way.
        if let session, session.accessToken != ended { return session }
        if let renewal { return try await renewal.value }
        guard let old = session else { throw Muse360APIError.notAuthenticated }
        let task = Task { () throws -> StoredServerSession in
            let (status, data) = try await self.send(base, "/api/v1/auth/mobile/refresh", "POST", token: nil, body: JSONEncoder().encode(["refreshToken": old.refreshToken]))
            // Signed out or removed on the Devices page. Anything else (no connection, a server error) keeps the sign-in.
            if status == 401 { throw Muse360APIError.notAuthenticated }
            let auth: RenewedTokens = try Self.decode(Self.checked(status, data))
            return old.withUpdatedTokens(accessToken: auth.accessToken, refreshToken: auth.refreshToken, expiresAt: auth.accessExpiresAt)
        }
        renewal = task
        do {
            let renewed = try await task.value
            // Signed out, or signed in as someone else, while this was on its way.
            guard renewal == task else { throw Muse360APIError.notAuthenticated }
            renewal = nil
            keep(renewed)
            return renewed
        } catch {
            if renewal == task {
                renewal = nil
                if case Muse360APIError.notAuthenticated = error { forget() }
            }
            throw error
        }
    }

    private func open(_ base: String, _ path: String, body: [String: String]? = nil) async throws -> Data {
        let (status, data) = try await send(base, path, body == nil ? "GET" : "POST", token: nil, body: body.map { try JSONEncoder().encode($0) })
        return try Self.checked(status, data)
    }

    private func send(_ base: String, _ path: String, _ method: String, token: String?, body: Data?, timeout: TimeInterval = 20) async throws -> (Int, Data) {
        guard let url = URL(string: base + path) else { throw Muse360APIError.invalidURL(base + path) }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await urlSession.data(for: request) } catch let error as URLError where error.code != .cancelled {
            // The network may have changed under the app: the next request looks for the server afresh.
            activeBaseUrl = nil
            throw error
        }
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    // MARK: - Which address

    private func resolveBaseUrl(for session: StoredServerSession) async -> String {
        if let activeBaseUrl { return activeBaseUrl }
        for (address, route) in [(session.lanUrl, ConnectionRoute.lan), (session.publicUrl, .wan)] {
            guard let address, !address.isEmpty else { continue }
            let base = Self.normalizeBaseUrl(address)
            if let (status, _) = try? await send(base, "/api/health", "GET", token: nil, body: nil, timeout: 1.5), status == 200 {
                activeBaseUrl = base
                activeRoute = route
                return base
            }
        }
        let fallback = Self.normalizeBaseUrl(session.fallbackUrl)
        activeBaseUrl = fallback
        activeRoute = .direct
        return fallback
    }

    public static func normalizeBaseUrl(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        let lower = trimmed.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") { trimmed = "http://\(trimmed)" }
        return trimmed
    }

    // MARK: - Answers

    private static func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw Muse360APIError.decodingError(String(describing: error)) }
    }

    private static func checked(_ status: Int, _ data: Data) throws -> Data {
        guard (200...299).contains(status) else {
            struct Refusal: Decodable { let error: String?; let message: String?; let code: String?; let needs: String?; let session: PlaybackSession? }
            let said = try? JSONDecoder().decode(Refusal.self, from: data)
            if let code = said?.code ?? said?.needs {
                throw Muse360APIError.refused(statusCode: status, code: code, message: said?.error ?? "", endMessage: said?.session?.endMessage)
            }
            throw Muse360APIError.httpError(statusCode: status, message: said?.error ?? said?.message ?? "")
        }
        return data
    }
}

/// What this device tells the server about itself when it signs in.
public struct DeviceIdentity: Sendable, Equatable {
    public let clientDeviceId: String
    public let name: String
    public let platform: String
    public let appVersion: String

    public init(clientDeviceId: String, name: String, platform: String, appVersion: String) {
        self.clientDeviceId = clientDeviceId
        // What the server takes: 1 to 60 characters, all of them printable.
        let printable = String(name.filter { $0.unicodeScalars.allSatisfy { $0.properties.generalCategory != .control } }.prefix(60))
        self.name = printable.isEmpty ? "Muse" : printable
        self.platform = platform
        self.appVersion = appVersion
    }

    var fields: [String: String] {
        ["clientDeviceId": clientDeviceId, "deviceName": name, "platform": platform, "appVersion": appVersion]
    }

    /// The id the app makes once and keeps, so signing in again replaces this device instead of adding another.
    public static func keptId(in defaults: UserDefaults = .standard) -> String {
        let key = "muse.clientDeviceId"
        if let kept = defaults.string(forKey: key) { return kept }
        let made = UUID().uuidString.lowercased()
        defaults.set(made, forKey: key)
        return made
    }
}
