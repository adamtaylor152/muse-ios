import Foundation

/// What the Apple TV, iPhone and iPad apps ask of the Muse Playback API: browsing, a plan for playing, and reporting.
public struct PlaybackClient: Sendable {
    public let connection: MuseConnection
    /// The id this device signed in with, so the person's saved choices for it apply.
    public let clientDeviceId: String

    public init(connection: MuseConnection, clientDeviceId: String) {
        self.connection = connection
        self.clientDeviceId = clientDeviceId
    }

    // MARK: - Browse

    public func home(limit: Int = 20) async throws -> [HomeRow] {
        struct Home: Decodable { let rows: [HomeRow] }
        let home: Home = try await connection.value("/api/v1/playback/home?limit=\(limit)")
        return home.rows
    }

    public func libraries() async throws -> [PlaybackLibrary] {
        struct Libraries: Decodable { let libraries: [PlaybackLibrary] }
        let answer: Libraries = try await connection.value("/api/v1/playback/libraries")
        return answer.libraries
    }

    public func titles(in library: String, sort: LibrarySort = .title, after cursor: String? = nil, limit: Int = 60) async throws -> TitlePage {
        try await connection.value(Self.path("/api/v1/playback/libraries/\(library)/titles", ["limit": String(limit), "sort": sort.rawValue, "cursor": cursor]))
    }

    public func search(_ text: String) async throws -> [TitleCard] {
        // What the server accepts: 1 to 100 characters, none of them control characters.
        let q = String(text.trimmingCharacters(in: .whitespacesAndNewlines).filter { $0.unicodeScalars.allSatisfy { $0.properties.generalCategory != .control } }.prefix(100))
        guard !q.isEmpty else { return [] }
        struct Found: Decodable { let items: [TitleCard] }
        let found: Found = try await connection.value(Self.path("/api/v1/playback/search", ["q": q, "limit": "50"]))
        return found.items
    }

    public func title(_ id: String) async throws -> TitleDetail { try await connection.value("/api/v1/playback/titles/\(id)") }
    public func season(_ season: Int, of title: String) async throws -> SeasonPage { try await connection.value("/api/v1/playback/titles/\(title)/seasons/\(season)") }
    public func episode(_ id: String) async throws -> EpisodePage { try await connection.value("/api/v1/playback/episodes/\(id)") }

    /// A picture the API named, at the width it is drawn at.
    public func image(_ path: String, width: Int) async throws -> Data {
        try await connection.data("\(path)&w=\(min(1200, max(64, width)))")
    }

    // MARK: - Profiles

    public func profiles() async throws -> [HouseholdProfile] { try await connection.value("/api/v1/profiles") }

    /// Moves this device to another profile. A refusal with `code == "pin"` or `"password"` says what to ask for.
    public func switchProfile(to id: String, pin: String? = nil, password: String? = nil) async throws {
        _ = try await connection.data("/api/v1/profiles/\(id)/switch", method: "POST", body: ["pin": pin, "password": password].compactMapValues { $0 })
        // The switch is done whether or not this answers.
        try? await connection.refreshUser()
    }

    // MARK: - Play

    public struct PlanRequest: Encodable, Sendable {
        public var titleId: String
        public var episodeId: String?
        public var profile: CapabilityProfile
        public var audioStreamIndex: Int?
        public var burnSubtitleStreamIndex: Int?
        public var maxKbps: Int?
        public var startMs: Int?
        var deviceId: String?

        public init(titleId: String, episodeId: String? = nil, profile: CapabilityProfile) {
            self.titleId = titleId
            self.episodeId = episodeId
            self.profile = profile
        }
    }

    /// How to play a title here. It may start the server's converter, so ask only when the person presses play.
    public func plan(_ request: PlanRequest) async throws -> PlaybackPlan {
        var request = request
        request.deviceId = clientDeviceId
        return try await connection.value("/api/v1/playback/plan", method: "POST", body: request)
    }

    public func subtitles(at path: String) async throws -> [SubtitleFile] { try await connection.value(path) }
    public func markers(file: String) async throws -> FileMarkers { try await connection.value("/api/v1/video/files/\(file)/markers") }
    public func scrubPreviews(file: String) async throws -> ScrubPreviews { try await connection.value("/api/v1/video/files/\(file)/trickplay") }

    /// Ends a converted stream that no session is playing.
    public func stopStream(_ stopUrl: String) async { _ = try? await connection.data(stopUrl, method: "DELETE") }

    // MARK: - Report

    public func startSession(_ start: PlaybackPlan.SessionStart, positionMs: Int) async throws -> PlaybackSession {
        struct Body: Encodable { let fileId: String; let unitId: String?; let transcodeId: String?; let positionMs: Int }
        return try await connection.value(start.startUrl, method: "POST", body: Body(fileId: start.fileId, unitId: start.unitId, transcodeId: start.transcodeId, positionMs: positionMs))
    }

    public func report(_ session: String, positionMs: Int, state: String, transcodeId: String? = nil) async throws {
        struct Body: Encodable { let positionMs: Int; let state: String; let transcodeId: String? }
        _ = try await connection.data("/api/v1/playback/sessions/\(session)/progress", method: "POST", body: Body(positionMs: positionMs, state: state, transcodeId: transcodeId))
    }

    public func pause(_ session: String, positionMs: Int) async throws {
        _ = try await connection.data("/api/v1/playback/sessions/\(session)/pause", method: "POST", body: ["positionMs": positionMs])
    }

    public func heartbeat(_ session: String) async throws {
        _ = try await connection.data("/api/v1/playback/sessions/\(session)/heartbeat", method: "POST")
    }

    public func stop(_ session: String, positionMs: Int) async throws {
        _ = try await connection.data("/api/v1/playback/sessions/\(session)/stop", method: "POST", body: ["positionMs": positionMs])
    }

    // MARK: -

    static func path(_ path: String, _ query: [String: String?]) -> String {
        var parts = URLComponents()
        parts.queryItems = query.sorted { $0.key < $1.key }.compactMap { name, value in value.map { URLQueryItem(name: name, value: $0) } }
        // A plus sign is a space to the server unless it is escaped, and URLComponents leaves it as it is.
        return path + "?" + (parts.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
    }
}
