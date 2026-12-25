import Foundation
import Network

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
    /// Goes up with every sign-in and sign-out. A request begun under an earlier one must not carry on under this one:
    /// it would send one person's token to another's server.
    private var generation = 0
    /// Goes up when a sign-in is begun or given up. One that answers late must not undo what came after it.
    private var attempt = 0
    /// Moved to another profile, and not yet told who that is.
    private var userIsOld = false
    private let network = NWPathMonitor()

    public init(store: SessionStoring, urlSession: URLSession = .shared) {
        self.store = store
        self.urlSession = urlSession
        self.session = store.load()
        // Another network may have something else at the address the server had on the last one. The monitor says what
        // it finds when it starts too, which is not a change.
        let first = Flag()
        network.pathUpdateHandler = { [weak self] _ in
            if first.raise() { return }
            Task { await self?.networkChanged() }
        }
        network.start(queue: .global(qos: .utility))
    }

    deinit { network.cancel() }

    private func networkChanged() { activeBaseUrl = nil }

    public func currentRoute() -> ConnectionRoute { activeRoute }
    public func currentSession() -> StoredServerSession? { session }

    /// Forgets the sign-in on this device only. `signOut` also ends it on the server.
    public func forget() {
        generation += 1
        attempt += 1
        userIsOld = false
        renewal?.cancel()
        renewal = nil
        session = nil
        store.clear()
        activeBaseUrl = nil
        activeRoute = .direct
    }

    /// Signed out here at once, whether or not the server can be told. The task ends when it has been, or could not be.
    @discardableResult
    public func signOut() -> Task<Void, Never> {
        let ended = session, base = activeBaseUrl
        forget()
        return Task {
            guard let ended else { return }
            var at = base
            if at == nil { at = try? await self.findServer(of: ended).base }
            guard let base = at else { return }
            _ = try? await self.send(base, "/api/v1/auth/logout", "POST", token: ended.accessToken, body: nil, timeout: 5)
        }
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

    /// `pin` is the fingerprint read from the QR code. It is kept over the one in the answer: the answer came over the
    /// network, and the code came off the server's own screen.
    public func redeemPairingCode(serverUrl: String, code: String, pin: String? = nil, device: DeviceIdentity) async throws -> StoredServerSession {
        try await signIn(serverUrl: serverUrl, path: "/api/v1/auth/mobile/pair/redeem", body: ["code": code], pin: pin, device: device)
    }

    private func signIn(serverUrl: String, path: String, body: [String: String], pin: String? = nil, device: DeviceIdentity) async throws -> StoredServerSession {
        let base = Self.normalizeBaseUrl(serverUrl)
        attempt += 1
        let mine = attempt
        let auth: MobileAuthSessionResponse = try Self.decode(await open(base, path, body: body.merging(device.fields) { $1 }))
        guard mine == attempt else { throw CancellationError() }
        return adopt(StoredServerSession(
            serverId: auth.server?.serverId ?? base, serverName: auth.server?.serverName ?? "Muse 360",
            lanUrl: auth.server?.lanUrl, publicUrl: auth.server?.publicUrl, fallbackUrl: base,
            accessToken: auth.accessToken, refreshToken: auth.refreshToken, expiresAt: auth.accessExpiresAt,
            user: auth.user, imageCdn: auth.server?.imageCdn, certificate: pin.map { ServerCertificatePin(spkiSha256: $0) } ?? auth.certificate
        ), at: base)
    }

    /// Asks the server for a short code to show on this screen.
    public func startDeviceSignIn(serverUrl: String, device: DeviceIdentity) async throws -> DeviceCode {
        try Self.decode(await open(Self.normalizeBaseUrl(serverUrl), "/api/v1/auth/device/start", body: device.fields))
    }

    /// Asks whether the code was approved. Nil until someone decides; throws `code == "device-code-gone"` when it is over.
    public func pollDeviceSignIn(serverUrl: String, code: DeviceCode) async throws -> StoredServerSession? {
        let base = Self.normalizeBaseUrl(serverUrl)
        let mine = attempt
        let answer: DeviceApproval = try Self.decode(await open(base, "/api/v1/auth/device/poll", body: ["deviceCode": code.deviceCode]))
        guard answer.status == "approved", let access = answer.accessToken, let refresh = answer.refreshToken, let user = answer.user else { return nil }
        let info = try? await discover(at: base)
        guard mine == attempt else { throw CancellationError() }
        return adopt(StoredServerSession(
            serverId: info?.serverId ?? base, serverName: info?.serverName ?? "Muse 360",
            lanUrl: info?.lanUrl, publicUrl: info?.publicUrl, fallbackUrl: base,
            accessToken: access, refreshToken: refresh, expiresAt: answer.accessExpiresAt ?? "",
            user: user, imageCdn: info?.imageCdn, certificate: answer.server?.certificate
        ), at: base)
    }

    private func adopt(_ new: StoredServerSession, at base: String) -> StoredServerSession {
        generation += 1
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
        let began = generation
        let base = try await resolveBaseUrl(for: session)
        try stillSignedIn(since: began)
        let encoded = try body.map { try JSONEncoder().encode($0) }
        let first = try await send(base, path, method, token: session.accessToken, body: encoded)
        try stillSignedIn(since: began)
        if userIsOld, first.response.statusCode == 200 {
            userIsOld = false
            Task { await self.refreshUser() }
        }
        guard first.response.statusCode == 401 else { return try Self.checked(first) }
        let renewed = try await renew(after: session, base: base)
        try stillSignedIn(since: began)
        let second = try await send(base, path, method, token: renewed.accessToken, body: encoded)
        try stillSignedIn(since: began)
        return try Self.checked(second)
    }

    /// An answer that belongs to a sign-in that is over is dropped like one nobody waits for any more.
    private func stillSignedIn(since began: Int) throws {
        guard began == generation else { throw CancellationError() }
    }

    /// Asks who this device is signed in as now, after it moved to another profile. Asked again after the next request
    /// that gets through when it does not answer.
    func refreshUser() async {
        let began = generation
        let user: MobileUserDTO? = try? await value("/api/v1/me")
        guard began == generation, let session else { return }
        if let user { keep(session.with(user: user)) } else { userIsOld = true }
    }

    public nonisolated func value<T: Decodable>(_ path: String, method: String = "GET", body: (any Encodable & Sendable)? = nil) async throws -> T {
        try Self.decode(await data(path, method: method, body: body))
    }

    /// A full address on the server for a path the API gave, by the route in use.
    public func url(_ path: String) async throws -> URL {
        guard let session else { throw Muse360APIError.notAuthenticated }
        let raw = try await resolveBaseUrl(for: session) + path
        guard let url = URL(string: raw) else { throw Muse360APIError.invalidURL(raw) }
        return url
    }

    /// An answer taken as it arrives, for video. The answer may be a refusal: the caller reads its status.
    func open(_ path: String, method: String = "GET", range: String? = nil) async throws -> (HTTPURLResponse, IncomingBody) {
        guard let session else { throw Muse360APIError.notAuthenticated }
        let began = generation
        let base = try await resolveBaseUrl(for: session)
        try stillSignedIn(since: began)
        do {
            let first = try await open(base, path, method, range, token: session.accessToken)
            guard first.0.statusCode == 401 else { return first }
            first.1.cancel()
            try stillSignedIn(since: began)
            let renewed = try await renew(after: session, base: base)
            try stillSignedIn(since: began)
            return try await open(base, path, method, range, token: renewed.accessToken)
        } catch let error as URLError where error.code != .cancelled {
            if activeBaseUrl == base { activeBaseUrl = nil }
            throw error
        }
    }

    private func open(_ base: String, _ path: String, _ method: String, _ range: String?, token: String) async throws -> (HTTPURLResponse, IncomingBody) {
        guard let url = URL(string: base + path) else { throw Muse360APIError.invalidURL(path) }
        // Long, because a converted part is made while it is waited for.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        // Compressed bytes would not match the length and range passed on.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let range { request.setValue(range, forHTTPHeaderField: "Range") }
        let body = IncomingBody()
        return (try await body.start(request, on: urlSession), body)
    }

    private func renew(after old: StoredServerSession, base: String) async throws -> StoredServerSession {
        // Someone else renewed while this request was on its way.
        if let session, session.accessToken != old.accessToken { return session }
        if let renewal { return try await renewal.value }
        let task = Task { () throws -> StoredServerSession in
            // This device may have moved to another network, where something else has the server's address and refuses
            // everything. It gets no refresh token, and its refusal ends nothing.
            guard try await self.isServer(at: base, of: old, timeout: 5) else { throw URLError(.cannotConnectToHost) }
            let answer = try await self.send(base, "/api/v1/auth/mobile/refresh", "POST", token: nil, body: JSONEncoder().encode(["refreshToken": old.refreshToken]))
            // Signed out or removed on the Devices page. Anything else (no connection, a server error) keeps the sign-in.
            if answer.response.statusCode == 401 { throw Muse360APIError.notAuthenticated }
            let auth: RenewedTokens = try Self.decode(Self.checked(answer))
            return old.withUpdatedTokens(accessToken: auth.accessToken, refreshToken: auth.refreshToken, expiresAt: auth.accessExpiresAt)
        }
        renewal = task
        do {
            let tokens = try await task.value
            // Signed out, or signed in as someone else, while this was on its way.
            guard renewal == task else { throw CancellationError() }
            renewal = nil
            // Only the tokens: the person may have moved to another profile meanwhile.
            let renewed = (session ?? old).withUpdatedTokens(accessToken: tokens.accessToken, refreshToken: tokens.refreshToken, expiresAt: tokens.expiresAt)
            keep(renewed)
            return renewed
        } catch {
            guard renewal == task else { throw CancellationError() }
            renewal = nil
            if case Muse360APIError.notAuthenticated = error { forget() }
            if error is URLError { activeBaseUrl = nil }
            throw error
        }
    }

    private func open(_ base: String, _ path: String, body: [String: String]? = nil) async throws -> Data {
        try Self.checked(await send(base, path, body == nil ? "GET" : "POST", token: nil, body: body.map { try JSONEncoder().encode($0) }))
    }

    private struct Answer { let response: HTTPURLResponse; let data: Data }

    private func send(_ base: String, _ path: String, _ method: String, token: String?, body: Data?, timeout: TimeInterval = 20) async throws -> Answer {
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
            if activeBaseUrl == base { activeBaseUrl = nil }
            throw error
        }
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return Answer(response: response, data: data)
    }

    // MARK: - Which address

    private func resolveBaseUrl(for session: StoredServerSession) async throws -> String {
        if let activeBaseUrl { return activeBaseUrl }
        let began = generation
        let found = try await findServer(of: session)
        try stillSignedIn(since: began)
        activeBaseUrl = found.base
        activeRoute = found.route
        return found.base
    }

    /// The first address that answers as this server. Throws when none does, and the next request looks again.
    private func findServer(of session: StoredServerSession) async throws -> (base: String, route: ConnectionRoute) {
        let ways: [(String?, ConnectionRoute, TimeInterval)] = [(session.lanUrl, .lan, 1.5), (session.publicUrl, .wan, 3), (session.fallbackUrl, .direct, 5)]
        for (address, route, patience) in ways {
            guard let address, !address.isEmpty else { continue }
            let base = Self.normalizeBaseUrl(address)
            if (try? await isServer(at: base, of: session, timeout: patience)) == true { return (base, route) }
        }
        try Task.checkCancellation()
        throw URLError(.cannotConnectToHost)
    }

    /// Whether the server signed in to is what answers here, asked before any token is sent. Away from home, the
    /// address it has at home may belong to something else. This finds that out; it does not stop someone who pretends
    /// to be the server, which takes the certificate (MUSE-233).
    private func isServer(at base: String, of session: StoredServerSession, timeout: TimeInterval) async throws -> Bool {
        // Signed in to a server that did not say its id: the address is all there is to know it by.
        if session.serverId.hasPrefix("http") { return true }
        let answer = try await send(base, "/api/v1/music/discovery", "GET", token: nil, body: nil, timeout: timeout)
        return (try? JSONDecoder().decode(ServerDiscoveryInfo.self, from: answer.data))?.serverId == session.serverId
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

    private static func checked(_ answer: Answer) throws -> Data {
        let status = answer.response.statusCode
        guard (200...299).contains(status) else {
            struct Refusal: Decodable { let error: String?; let message: String?; let code: String?; let needs: String?; let session: PlaybackSession? }
            let said = try? JSONDecoder().decode(Refusal.self, from: answer.data)
            if let code = said?.code ?? said?.needs {
                throw Muse360APIError.refused(
                    statusCode: status, code: code, message: said?.error ?? "", endMessage: said?.session?.endMessage,
                    retryAfter: answer.response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init))
            }
            throw Muse360APIError.httpError(statusCode: status, message: said?.error ?? said?.message ?? "")
        }
        return answer.data
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var up = false
    /// True the first time.
    func raise() -> Bool { lock.withLock { defer { up = true }; return !up } }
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
