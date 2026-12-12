import Foundation

public enum Muse360APIError: Error, LocalizedError, Sendable {
    case notAuthenticated
    case invalidURL(String)
    case httpError(statusCode: Int, message: String)
    case decodingError(String)

    public var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return "Please connect to your Muse 360 server first."
        case .invalidURL(let raw):
            return "Invalid server URL: \(raw)"
        case .httpError(let code, let message):
            return message.isEmpty ? "Server returned HTTP \(code)" : message
        case .decodingError(let msg):
            return "Unexpected server response: \(msg)"
        }
    }
}

public actor Muse360APIClient {
    private let sessionStore: SessionStoring
    private let urlSession: URLSession
    private var activeBaseUrl: String?
    private var activeRoute: ConnectionRoute = .direct

    private static let edgeHosts: Set<String> = [
        "image.tmdb.org",
        "coverartarchive.org",
        "assets.fanart.tv",
        "upload.wikimedia.org",
    ]

    public init(sessionStore: SessionStoring, urlSession: URLSession = .shared) {
        self.sessionStore = sessionStore
        self.urlSession = urlSession
    }

    public func currentRoute() -> ConnectionRoute {
        activeRoute
    }

    public func currentSession() -> StoredServerSession? {
        sessionStore.load()
    }

    public func signOut() {
        sessionStore.clear()
        activeBaseUrl = nil
        activeRoute = .direct
    }

    // MARK: - Artwork Helper (Cloudflare R2 Edge 2.0 WebP)

    public static func resolvePosterURL(
        posterPath: String?,
        width: Int = 500,
        imageCdn: MobileImageCdnConfig?
    ) -> URL? {
        guard let posterPath, !posterPath.isEmpty else { return nil }
        let rawUrl: String
        if posterPath.hasPrefix("https://") || posterPath.hasPrefix("http://") {
            rawUrl = posterPath
        } else {
            let tmdbSize = width <= 342 ? "w342" : (width <= 500 ? "w500" : "w780")
            let clean = posterPath.hasPrefix("/") ? posterPath : "/\(posterPath)"
            rawUrl = "https://image.tmdb.org/t/p/\(tmdbSize)\(clean)"
        }
        return URL(string: resolveEdgeArtworkURL(rawUrl, width: width, imageCdn: imageCdn))
    }

    public static func resolveEdgeArtworkURL(
        _ rawUrl: String,
        width: Int = 500,
        imageCdn: MobileImageCdnConfig?
    ) -> String {
        guard let imageCdn, imageCdn.enabled,
              let base = imageCdn.aggregatorUrl?.trimmingCharacters(in: CharacterSet(charactersIn: "/")),
              !base.isEmpty,
              rawUrl.hasPrefix("https://"),
              let parsed = URL(string: rawUrl),
              let host = parsed.host?.lowercased(),
              edgeHosts.contains(host),
              let encoded = rawUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        else {
            return rawUrl
        }
        return "\(base)/v1/img?u=\(encoded)&w=\(width)"
    }

    // MARK: - Discovery & Auth

    public func discoverServer(at rawUrl: String) async throws -> ServerDiscoveryInfo {
        let base = Self.normalizeBaseUrl(rawUrl)
        guard let url = URL(string: "\(base)/api/v1/music/discovery") else {
            throw Muse360APIError.invalidURL(rawUrl)
        }
        let (data, response) = try await urlSession.data(from: url)
        try Self.validateHTTP(response: response, data: data)
        return try JSONDecoder().decode(ServerDiscoveryInfo.self, from: data)
    }

    public func login(
        serverUrl: String,
        username: String,
        password: String,
        deviceName: String = "Muse 360 iOS"
    ) async throws -> StoredServerSession {
        let base = Self.normalizeBaseUrl(serverUrl)
        let discovery = try? await discoverServer(at: base)
        let body: [String: String] = [
            "username": username,
            "password": password,
            "deviceName": deviceName,
            "platform": "ios",
        ]
        let auth: MobileAuthSessionResponse = try await unauthenticatedRequest(
            baseUrl: base,
            path: "/api/v1/music/auth/login",
            method: "POST",
            body: body
        )
        let stored = StoredServerSession(
            serverId: discovery?.serverId ?? base,
            serverName: discovery?.serverName ?? "Muse 360",
            lanUrl: discovery?.lanUrl,
            publicUrl: discovery?.publicUrl,
            fallbackUrl: base,
            accessToken: auth.accessToken,
            refreshToken: auth.refreshToken,
            expiresAt: auth.expiresAt,
            user: auth.user,
            imageCdn: discovery?.imageCdn
        )
        try sessionStore.save(stored)
        activeBaseUrl = base
        activeRoute = .direct
        return stored
    }

    public func redeemPairingCode(
        serverUrl: String,
        code: String,
        deviceName: String = "Muse 360 iOS"
    ) async throws -> StoredServerSession {
        let base = Self.normalizeBaseUrl(serverUrl)
        let discovery = try? await discoverServer(at: base)
        let body: [String: String] = [
            "code": code,
            "deviceName": deviceName,
            "platform": "ios",
        ]
        let auth: MobileAuthSessionResponse = try await unauthenticatedRequest(
            baseUrl: base,
            path: "/api/v1/music/auth/pair/redeem",
            method: "POST",
            body: body
        )
        let stored = StoredServerSession(
            serverId: discovery?.serverId ?? base,
            serverName: discovery?.serverName ?? "Muse 360",
            lanUrl: discovery?.lanUrl,
            publicUrl: discovery?.publicUrl,
            fallbackUrl: base,
            accessToken: auth.accessToken,
            refreshToken: auth.refreshToken,
            expiresAt: auth.expiresAt,
            user: auth.user,
            imageCdn: discovery?.imageCdn
        )
        try sessionStore.save(stored)
        activeBaseUrl = base
        activeRoute = .direct
        return stored
    }

    // MARK: - Library & Works

    public func fetchLibraryPage(
        type: String,
        query: String? = nil,
        status: String? = nil,
        sort: String = "added",
        dir: String = "desc",
        limit: Int = 80
    ) async throws -> LibraryPageResponse {
        var parts = ["type=\(type)", "sort=\(sort)", "dir=\(dir)", "limit=\(limit)"]
        if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty,
           let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            parts.append("q=\(enc)")
        }
        if let status, !status.isEmpty {
            parts.append("status=\(status)")
        }
        return try await request("/api/library/page?\(parts.joined(separator: "&"))")
    }

    public func fetchWorkDetail(id: String) async throws -> WorkDetailResponse {
        try await request("/api/works/\(id)")
    }

    public func toggleMonitor(workId: String, monitored: Bool) async throws {
        struct Body: Encodable { let monitored: Bool }
        _ = try await requestRaw("/api/works/\(workId)", method: "PATCH", body: Body(monitored: monitored))
    }

    public func triggerWorkSearch(workId: String) async throws {
        _ = try await requestRaw("/api/works/\(workId)/search", method: "POST")
    }

    public func addToLibrary(type: String, tmdbId: Int) async throws {
        struct Body: Encodable { let type: String; let tmdbId: Int }
        _ = try await requestRaw("/api/library", method: "POST", body: Body(type: type, tmdbId: tmdbId))
    }

    // MARK: - Discover & Requests

    public func fetchTrending() async throws -> [TmdbSearchResult] {
        let res: TmdbSearchResponse = try await request("/api/tmdb/trending/all/week")
        return res.results.filter { $0.mediaType != "person" }
    }

    public func searchTmdb(query: String) async throws -> [TmdbSearchResult] {
        guard let enc = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return [] }
        let res: TmdbSearchResponse = try await request("/api/tmdb/search/multi?query=\(enc)")
        return res.results.filter { $0.mediaType != "person" }
    }

    public func fetchRequests() async throws -> [MediaRequestDTO] {
        try await request("/api/requests")
    }

    public func createRequest(type: String, tmdbId: Int, is4k: Bool = false, note: String? = nil) async throws {
        struct Body: Encodable { let type: String; let tmdbId: Int; let is4k: Bool; let note: String? }
        _ = try await requestRaw("/api/requests", method: "POST", body: Body(type: type, tmdbId: tmdbId, is4k: is4k, note: note))
    }

    public func approveRequest(id: String) async throws {
        _ = try await requestRaw("/api/requests/\(id)/approve", method: "POST", body: [String: String]())
    }

    public func declineRequest(id: String) async throws {
        _ = try await requestRaw("/api/requests/\(id)/decline", method: "POST", body: [String: String]())
    }

    public func voteRequest(id: String) async throws {
        _ = try await requestRaw("/api/requests/\(id)/vote", method: "POST")
    }

    // MARK: - Queue, Calendar, Dropping Today & System Health

    public func fetchQueue() async throws -> [QueueItemDTO] {
        try await request("/api/queue")
    }

    public func retryQueueItem(id: String) async throws {
        _ = try await requestRaw("/api/queue/\(id)/retry", method: "POST")
    }

    public func deleteQueueItem(id: String) async throws {
        _ = try await requestRaw("/api/queue/\(id)", method: "DELETE")
    }

    public func fetchCalendar() async throws -> [CalendarEntryDTO] {
        try await request("/api/calendar")
    }

    public func fetchDroppingToday() async throws -> DroppingTodayReport {
        try await request("/api/household/dropping-today")
    }

    public func fetchSystemStatus() async throws -> SystemStatusResponse {
        try await request("/api/system/status")
    }

    public func triggerBackgroundTask(kind: String) async throws {
        _ = try await requestRaw("/api/system/tasks/\(kind)/run", method: "POST")
    }

    // MARK: - Milestone 2: Interactive Releases, Release Radar & Media Issues

    public func fetchWorkReleases(
        workId: String,
        season: Int? = nil,
        episode: Int? = nil,
        query: String? = nil,
        fresh: Bool = false
    ) async throws -> [WorkReleaseDecisionDTO] {
        var parts: [String] = []
        if let season { parts.append("season=\(season)") }
        if let episode { parts.append("episode=\(episode)") }
        if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty,
           let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            parts.append("q=\(enc)")
        }
        if fresh { parts.append("fresh=1") }
        let suffix = parts.isEmpty ? "" : "?\(parts.joined(separator: "&"))"
        return try await request("/api/works/\(workId)/releases\(suffix)")
    }

    public func grabRelease(workId: String, decision: WorkReleaseDecisionDTO) async throws {
        struct GrabReleasePayload: Encodable {
            let title: String
            let downloadUrl: String
            let `protocol`: String
            let guid: String?
            let indexer: String?
            let size: Double?
        }
        struct GrabBody: Encodable {
            let release: GrabReleasePayload
            let unitIds: [String]?
            let verdict: String?
        }
        let payload = GrabReleasePayload(
            title: decision.release.title,
            downloadUrl: decision.release.downloadUrl,
            protocol: decision.release.protocolName,
            guid: decision.release.guid,
            indexer: decision.release.indexer,
            size: decision.release.size
        )
        let body = GrabBody(
            release: payload,
            unitIds: decision.unitIds?.isEmpty == false ? decision.unitIds : nil,
            verdict: decision.verdict
        )
        _ = try await requestRaw("/api/works/\(workId)/grab", method: "POST", body: body)
    }

    public func blocklistRelease(workId: String, title: String, guid: String? = nil, reason: String? = nil) async throws {
        struct Body: Encodable { let title: String; let guid: String?; let reason: String? }
        _ = try await requestRaw("/api/works/\(workId)/blocklist", method: "POST", body: Body(title: title, guid: guid, reason: reason))
    }

    public func fetchReleaseRadar(daysAhead: Int = 120, daysBehind: Int = 14) async throws -> [ReleaseRadarEntryDTO] {
        try await request("/api/release-radar?daysAhead=\(daysAhead)&daysBehind=\(daysBehind)")
    }

    public func fetchIssues(status: String? = nil) async throws -> [MediaIssueDTO] {
        let qs = status.map { "?status=\($0)" } ?? ""
        return try await request("/api/issues\(qs)")
    }

    public func createIssue(workId: String, kind: String, message: String) async throws {
        struct Body: Encodable { let workId: String; let kind: String; let message: String }
        _ = try await requestRaw("/api/issues", method: "POST", body: Body(workId: workId, kind: kind, message: message))
    }

    public func resolveIssue(id: String) async throws {
        _ = try await requestRaw("/api/issues/\(id)/resolve", method: "POST", body: [String: String]())
    }

    public func replaceIssue(id: String) async throws {
        _ = try await requestRaw("/api/issues/\(id)/replace", method: "POST", body: [String: String]())
    }

    // MARK: - Milestone 3: Smart Collections, Quality Targets, Media Servers, Now Playing & Notifications

    public func fetchSmartCollections() async throws -> [SmartCollectionDTO] {
        try await request("/api/smart-collections")
    }

    public func syncSmartCollections() async throws {
        _ = try await requestRaw("/api/smart-collections/sync", method: "POST", body: [String: String]())
    }

    public func fetchQualityTargets() async throws -> [QualityTargetDTO] {
        try await request("/api/quality/targets")
    }

    public func updateWorkTarget(workId: String, targetId: String?) async throws {
        struct Body: Encodable { let targetId: String? }
        _ = try await requestRaw("/api/works/\(workId)", method: "PATCH", body: Body(targetId: targetId))
    }

    public func fetchMediaServers() async throws -> [MediaServerDTO] {
        try await request("/api/media-servers")
    }

    public func syncMediaServers() async throws {
        _ = try await requestRaw("/api/media-servers/sync", method: "POST", body: [String: Bool]())
    }

    public func fetchNowPlaying() async throws -> [NowPlayingSessionDTO] {
        try await request("/api/now-playing")
    }

    public func stopPlaybackSession(serverId: String, sessionId: String, reason: String? = nil) async throws {
        struct Body: Encodable { let session: String; let reason: String? }
        _ = try await requestRaw("/api/now-playing/\(serverId)/stop", method: "POST", body: Body(session: sessionId, reason: reason))
    }

    public func fetchNotifications() async throws -> [NotificationChannelDTO] {
        try await request("/api/notifications")
    }

    // MARK: - Dual LAN/WAN Routing + Silent Refresh

    private func resolveBaseUrl(for session: StoredServerSession) async -> String {
        if let activeBaseUrl { return activeBaseUrl }
        if let lan = session.lanUrl, !lan.isEmpty, await probeHealth(baseUrl: lan) {
            activeBaseUrl = Self.normalizeBaseUrl(lan)
            activeRoute = .lan
            return activeBaseUrl!
        }
        if let pub = session.publicUrl, !pub.isEmpty, await probeHealth(baseUrl: pub) {
            activeBaseUrl = Self.normalizeBaseUrl(pub)
            activeRoute = .wan
            return activeBaseUrl!
        }
        let fallback = Self.normalizeBaseUrl(session.fallbackUrl)
        activeBaseUrl = fallback
        activeRoute = .direct
        return fallback
    }

    private func probeHealth(baseUrl: String) async -> Bool {
        guard let url = URL(string: "\(Self.normalizeBaseUrl(baseUrl))/api/health") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 1.5
        do {
            let (_, res) = try await urlSession.data(for: req)
            return (res as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    private func request<T: Decodable>(_ path: String, method: String = "GET") async throws -> T {
        let data = try await requestRaw(path, method: method)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw Muse360APIError.decodingError(error.localizedDescription)
        }
    }

    private func requestRaw(_ path: String, method: String = "GET") async throws -> Data {
        try await executeAuthRequest(path: path, method: method, encodedBody: nil)
    }

    private func requestRaw<B: Encodable>(_ path: String, method: String, body: B) async throws -> Data {
        let encoded = try JSONEncoder().encode(body)
        return try await executeAuthRequest(path: path, method: method, encodedBody: encoded)
    }

    private func executeAuthRequest(path: String, method: String, encodedBody: Data?) async throws -> Data {
        guard let session = sessionStore.load() else { throw Muse360APIError.notAuthenticated }
        let base = await resolveBaseUrl(for: session)
        let first = try await perform(baseUrl: base, path: path, method: method, token: session.accessToken, body: encodedBody)
        if first.statusCode != 401 {
            try Self.validateStatus(first.statusCode, data: first.data)
            return first.data
        }
        // Attempt silent rotating token refresh
        let refreshed = try await refreshTokens(baseUrl: base, session: session)
        let second = try await perform(baseUrl: base, path: path, method: method, token: refreshed.accessToken, body: encodedBody)
        try Self.validateStatus(second.statusCode, data: second.data)
        return second.data
    }

    private func refreshTokens(baseUrl: String, session: StoredServerSession) async throws -> StoredServerSession {
        let auth: MobileAuthSessionResponse = try await unauthenticatedRequest(
            baseUrl: baseUrl,
            path: "/api/v1/music/auth/refresh",
            method: "POST",
            body: ["refreshToken": session.refreshToken]
        )
        let updated = session.withUpdatedTokens(
            accessToken: auth.accessToken,
            refreshToken: auth.refreshToken,
            expiresAt: auth.expiresAt
        )
        try sessionStore.save(updated)
        return updated
    }

    private func unauthenticatedRequest<T: Decodable, B: Encodable>(
        baseUrl: String,
        path: String,
        method: String,
        body: B
    ) async throws -> T {
        let encoded = try JSONEncoder().encode(body)
        let res = try await perform(baseUrl: baseUrl, path: path, method: method, token: nil, body: encoded)
        try Self.validateStatus(res.statusCode, data: res.data)
        return try JSONDecoder().decode(T.self, from: res.data)
    }

    private func perform(
        baseUrl: String,
        path: String,
        method: String,
        token: String?,
        body: Data?
    ) async throws -> (statusCode: Int, data: Data) {
        guard let url = URL(string: "\(baseUrl)\(path)") else {
            throw Muse360APIError.invalidURL("\(baseUrl)\(path)")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await urlSession.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (code, data)
    }

    private static func validateHTTP(response: URLResponse, data: Data) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        try validateStatus(code, data: data)
    }

    private static func validateStatus(_ code: Int, data: Data) throws {
        guard (200...299).contains(code) else {
            struct ErrPayload: Decodable { let error: String?; let message: String? }
            let parsed = try? JSONDecoder().decode(ErrPayload.self, from: data)
            let msg = parsed?.error ?? parsed?.message ?? String(data: data, encoding: .utf8) ?? ""
            throw Muse360APIError.httpError(statusCode: code, message: msg)
        }
    }

    public static func normalizeBaseUrl(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if !trimmed.hasPrefix("http://") && !trimmed.hasPrefix("https://") {
            trimmed = "http://\(trimmed)"
        }
        return trimmed
    }
}
