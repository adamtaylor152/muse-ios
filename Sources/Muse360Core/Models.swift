import Foundation

public let muse360ProtocolVersion = 1

// MARK: - Discovery & Auth

public struct AuthMethodsDTO: Codable, Sendable, Equatable {
    public let local: Bool
    public let plex: Bool
    public let jellyfin: Bool
    public let oidc: Bool

    public init(local: Bool = true, plex: Bool = false, jellyfin: Bool = false, oidc: Bool = false) {
        self.local = local
        self.plex = plex
        self.jellyfin = jellyfin
        self.oidc = oidc
    }
}

public struct MobileImageCdnConfig: Codable, Sendable, Equatable {
    public let enabled: Bool
    public let aggregatorUrl: String?
    public let webpSupported: Bool?

    public init(enabled: Bool, aggregatorUrl: String? = nil, webpSupported: Bool? = true) {
        self.enabled = enabled
        self.aggregatorUrl = aggregatorUrl
        self.webpSupported = webpSupported
    }
}

public struct ServerDiscoveryInfo: Codable, Sendable, Equatable {
    public let protocolVersion: Int
    public let serverId: String
    public let serverName: String
    public let version: String
    public let lanUrl: String?
    public let publicUrl: String?
    public let authRequired: Bool
    public let authMethods: AuthMethodsDTO
    public let imageCdn: MobileImageCdnConfig?
}

public struct MobileUserDTO: Codable, Sendable, Equatable {
    public let id: String
    public let username: String
    public let role: String
    public let avatar: String?
}

public struct MobileAuthSessionResponse: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String
    public let expiresAt: String
    public let deviceId: String?
    public let user: MobileUserDTO
}

public enum ConnectionRoute: String, Codable, Sendable {
    case lan
    case wan
    case direct
}

public struct StoredServerSession: Codable, Sendable, Equatable {
    public let serverId: String
    public let serverName: String
    public let lanUrl: String?
    public let publicUrl: String?
    public let fallbackUrl: String
    public let accessToken: String
    public let refreshToken: String
    public let expiresAt: String
    public let user: MobileUserDTO
    public let imageCdn: MobileImageCdnConfig?

    public init(
        serverId: String,
        serverName: String,
        lanUrl: String?,
        publicUrl: String?,
        fallbackUrl: String,
        accessToken: String,
        refreshToken: String,
        expiresAt: String,
        user: MobileUserDTO,
        imageCdn: MobileImageCdnConfig? = nil
    ) {
        self.serverId = serverId
        self.serverName = serverName
        self.lanUrl = lanUrl
        self.publicUrl = publicUrl
        self.fallbackUrl = fallbackUrl
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.user = user
        self.imageCdn = imageCdn
    }

    public func withUpdatedTokens(accessToken: String, refreshToken: String, expiresAt: String) -> StoredServerSession {
        StoredServerSession(
            serverId: serverId,
            serverName: serverName,
            lanUrl: lanUrl,
            publicUrl: publicUrl,
            fallbackUrl: fallbackUrl,
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: expiresAt,
            user: user,
            imageCdn: imageCdn
        )
    }
}

public struct PairingPayload: Sendable, Equatable {
    public let serverUrl: String
    public let code: String
}

public enum PairingURIParser {
    /// Parses `muse360://pair?server=https://...&code=ABCD1234` or `musemusic://pair?...`.
    public static func parse(_ raw: String) -> PairingPayload? {
        guard let components = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = components.scheme?.lowercased(),
              scheme == "muse360" || scheme == "musemusic" || scheme == "https" || scheme == "http"
        else { return nil }
        let items = components.queryItems ?? []
        guard let server = items.first(where: { $0.name == "server" || $0.name == "url" })?.value,
              let code = items.first(where: { $0.name == "code" })?.value,
              !server.isEmpty,
              !code.isEmpty
        else { return nil }
        return PairingPayload(serverUrl: server, code: code)
    }
}

// MARK: - Library & Works

public struct EpisodeProgress: Codable, Sendable, Equatable {
    public let have: Int
    public let total: Int
}

public struct LibraryEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let type: String
    public let kind: String
    public let tmdbId: Int?
    public let title: String
    public let year: Int?
    public let monitored: Bool
    public let addedAt: String?
    public let status: String
    public let overview: String?
    public let posterPath: String?
    public let backdropPath: String?
    public let path: String?
    public let targetId: String?
    public let ordering: String?
    public let versions: [String]?
    public let sizeOnDisk: Double?
    public let episodes: EpisodeProgress?
    public let resolution: String?
}

public struct LibraryPageResponse: Codable, Sendable, Equatable {
    public let total: Int
    public let items: [LibraryEntry]
    public let decades: [Int]?
    public let genres: [String]?
    public let tags: [String]?
}

public struct WorkFileDTO: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let path: String
    public let size: Double?
    public let releaseTitle: String?
    public let importedAt: String?
}

public struct EpisodeNumbering: Codable, Sendable, Equatable {
    public struct Aired: Codable, Sendable, Equatable {
        public let season: Int?
        public let episode: Int?
    }
    public let aired: Aired?
}

public struct WorkUnitDTO: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let kind: String
    public let title: String?
    public let airDate: String?
    public let numbering: EpisodeNumbering?
    public let monitored: Bool?
    public let status: String?
    public let hasFile: Bool?
}

public struct WorkDetailResponse: Codable, Sendable, Equatable {
    public let id: String
    public let type: String?
    public let kind: String?
    public let tmdbId: Int?
    public let title: String
    public let year: Int?
    public let monitored: Bool
    public let status: String
    public let overview: String?
    public let posterPath: String?
    public let backdropPath: String?
    public let sizeOnDisk: Double?
    public let resolution: String?
    public let files: [WorkFileDTO]?
    public let units: [WorkUnitDTO]?
}

// MARK: - Discover & Requests

public struct TmdbSearchResult: Codable, Sendable, Equatable, Identifiable {
    public let id: Int
    public let mediaType: String?
    public let title: String?
    public let name: String?
    public let overview: String?
    public let posterPath: String?
    public let backdropPath: String?
    public let releaseDate: String?
    public let firstAirDate: String?
    public let voteAverage: Double?

    enum CodingKeys: String, CodingKey {
        case id
        case mediaType = "media_type"
        case title
        case name
        case overview
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case voteAverage = "vote_average"
    }

    public var displayTitle: String { title ?? name ?? "Untitled" }
    public var displayYear: String? {
        let raw = releaseDate ?? firstAirDate ?? ""
        return raw.count >= 4 ? String(raw.prefix(4)) : nil
    }
    public var resolvedMediaType: String {
        if let mediaType, mediaType == "movie" || mediaType == "tv" { return mediaType }
        return title != nil ? "movie" : "tv"
    }
}

public struct TmdbSearchResponse: Codable, Sendable, Equatable {
    public let results: [TmdbSearchResult]
}

public struct MediaRequestDTO: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let status: String
    public let seasons: [Int]?
    public let is4k: Bool?
    public let note: String?
    public let createdAt: String?
    public let workId: String?
    public let title: String
    public let year: Int?
    public let kind: String?
    public let tmdbId: String?
    public let posterPath: String?
    public let username: String?
    public let voteCount: Int?
    public let votedByMe: Bool?
    public let autoApproveVotes: Int?
}

// MARK: - Queue, Calendar & Dropping Today

public struct QueueItemDTO: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let workId: String
    public let title: String
    public let release: String?
    public let status: String
    public let error: String?
    public let verdict: String?
    public let grabbedAt: String?
    public let client: String?
    public let progress: Double
    public let etaSeconds: Int?
    public let state: String?
    public let sizeBytes: Double?
}

public struct CalendarEntryDTO: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let workId: String
    public let kind: String
    public let seriesTitle: String
    public let title: String?
    public let airDate: String?
    public let numbering: EpisodeNumbering?
    public let monitored: Bool
    public let tmdbId: String?
    public let hasFile: Bool
    public let downloading: Bool
    public let posterPath: String?
    public let releaseKind: String?

    public var episodeCode: String? {
        guard let s = numbering?.aired?.season, let e = numbering?.aired?.episode else { return nil }
        return String(format: "S%02dE%02d", s, e)
    }
}

public struct DroppingTodayMovieDTO: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let year: Int?
    public let releaseType: String
}

public struct DroppingTodayEpisodeDTO: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(workId)-s\(season)e\(episode)" }
    public let workId: String
    public let showTitle: String
    public let season: Int
    public let episode: Int
    public let episodeTitle: String?
    public let isSeasonPremiere: Bool
}

public struct DroppingTodayAlbumDTO: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let artistName: String?
}

public struct DroppingTodayReport: Codable, Sendable, Equatable {
    public let date: String
    public let movies: [DroppingTodayMovieDTO]
    public let episodes: [DroppingTodayEpisodeDTO]
    public let albums: [DroppingTodayAlbumDTO]
    public let total: Int
}

// MARK: - System Health

public struct SystemRuntimeDTO: Codable, Sendable, Equatable {
    public let museVersion: String
    public let nodeVersion: String
    public let platform: String
    public let uptimeSeconds: Int
    public let memoryRssBytes: Double
    public let ffprobeAvailable: Bool
    public let workerEnabled: Bool
    public let pendingReleases: Int
}

public struct DiskStatusDTO: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let path: String
    public let kind: String
    public let works: Int
    public let exists: Bool
    public let totalBytes: Double?
    public let freeBytes: Double?
    public let usedBytes: Double?
    public let usedPct: Int?
    public let lowSpace: Bool?
}

public struct IndexerStatusDTO: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let implementation: String
    public let enabled: Bool
    public let inCooldown: Bool?
}

public struct DownloadClientStatusDTO: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let implementation: String
    public let enabled: Bool
    public let category: String?
}

public struct BackgroundTaskStatusDTO: Codable, Sendable, Equatable, Identifiable {
    public var id: String { kind }
    public let kind: String
    public let label: String
    public let lastStatus: String?
    public let lastFinishedAt: String?
    public let lastError: String?
    public let queued: Int
    public let running: Int
}

public struct SystemStatusResponse: Codable, Sendable, Equatable {
    public let runtime: SystemRuntimeDTO
    public let disks: [DiskStatusDTO]
    public let indexers: [IndexerStatusDTO]
    public let clients: [DownloadClientStatusDTO]
    public let tasks: [BackgroundTaskStatusDTO]
}
