import Foundation

// The answers of the Muse Playback API, version 1 (docs/API.md in adamtaylor152/muse). Within a version the server only
// adds: a field or a value not named here is ignored, and what the page says may be missing is optional.

public struct PlaybackProgress: Codable, Sendable, Hashable {
    public let positionMs: Int
    public let durationMs: Int?
    public let watched: Bool

    public init(positionMs: Int, durationMs: Int?, watched: Bool) {
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.watched = watched
    }

    /// How far in, from 0 to 1. Nil when nothing has been played or the length is not known.
    public var fraction: Double? {
        guard positionMs > 0, let durationMs, durationMs > 0 else { return nil }
        return min(1, Double(positionMs) / Double(durationMs))
    }
}

public struct TitleImages: Codable, Sendable, Hashable {
    public let poster: String?
    public let backdrop: String?

    public init(poster: String?, backdrop: String?) {
        self.poster = poster
        self.backdrop = backdrop
    }
}

public struct EpisodeRef: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let season: Int
    public let episode: Int
    public let title: String?
}

/// A film or show as a list draws it.
public struct TitleCard: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let kind: String
    public let title: String
    public let year: Int?
    public let rating: String?
    public let images: TitleImages
    public let progress: PlaybackProgress?
    /// On Continue watching and Next up, the episode of the show.
    public let episode: EpisodeRef?

    public var isShow: Bool { kind == "series" }
}

public struct HomeRow: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let items: [TitleCard]
}

public struct PlaybackLibrary: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let kind: String
    public let titles: Int
}

public struct TitlePage: Codable, Sendable, Hashable {
    public let items: [TitleCard]
    public let next: String?
}

public enum LibrarySort: String, Sendable, CaseIterable, Identifiable {
    case title, added, year
    public var id: String { rawValue }
}

public struct TitleDetail: Codable, Sendable, Hashable, Identifiable {
    public struct Season: Codable, Sendable, Hashable, Identifiable {
        public let season: Int
        public let episodes: Int
        public let playable: Int
        public let watched: Int
        public var id: Int { season }
        public var name: String { season == 0 ? "Specials" : "Season \(season)" }
    }
    /// What the Play button starts.
    public struct Play: Codable, Sendable, Hashable {
        public let episodeId: String?
        public let season: Int?
        public let episode: Int?
        public let positionMs: Int
    }
    public let id: String
    public let kind: String
    public let title: String
    public let year: Int?
    public let rating: String?
    public let images: TitleImages
    public let progress: PlaybackProgress?
    public let overview: String?
    public let genres: [String]
    public let runtimeMinutes: Int?
    public let addedAt: String?
    public let seasons: [Season]
    public let play: Play?

    public var isShow: Bool { kind == "series" }
}

public struct Episode: Codable, Sendable, Hashable, Identifiable {
    public struct Images: Codable, Sendable, Hashable { public let still: String? }
    public let id: String
    public let season: Int
    public let episode: Int
    public let title: String?
    public let overview: String?
    public let airDate: String?
    public let runtimeMinutes: Int?
    public let images: Images
    public let playable: Bool
    public let progress: PlaybackProgress
}

public struct SeasonPage: Codable, Sendable, Hashable {
    public let title: TitleCard
    public let season: Int
    public let episodes: [Episode]
}

public struct EpisodePage: Codable, Sendable, Hashable {
    public let title: TitleCard
    public let episode: Episode
    public let next: Episode?
}

public struct HouseholdProfile: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let avatar: String?
    public let hasPin: Bool
    public let managed: Bool
    public let ratingCap: String?
    public let current: Bool
}

// MARK: - Playing

public struct AudioTrack: Codable, Sendable, Hashable, Identifiable {
    public let index: Int
    public let codec: String?
    public let language: String?
    public let title: String?
    public let channels: Int?
    public let isDefault: Bool
    public var id: Int { index }
}

/// A subtitle track as the plan lists it. `SubtitleFile` is the same track with its address.
public struct SubtitleTrack: Codable, Sendable, Hashable, Identifiable {
    public let index: Int
    public let language: String?
    public let title: String?
    public let isForced: Bool
    public let isHearingImpaired: Bool
    public let isText: Bool
    public let isImage: Bool
    public var id: Int { index }
}

public struct SubtitleFile: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    /// `file` for one beside the video, `embedded` for one inside it (then `idx` is its number in the file).
    public let source: String
    public let idx: Int?
    public let language: String?
    public let title: String?
    public let isDefault: Bool
    public let isForced: Bool
    public let isHearingImpaired: Bool
    public let isImage: Bool
    /// The track as WebVTT. Nil for a track that is pictures.
    public let url: String?
}

/// The person's own playback choices, kept on the server.
public struct PlaybackPreferences: Codable, Sendable, Hashable {
    public let audioLanguage: String?
    public let subtitleLanguage: String?
    public let subtitleMode: String?
    public let autoPlayNext: Bool?
    public let skipBackSeconds: Int?
    public let skipForwardSeconds: Int?
    public let skipIntro: String?
    public let skipCredits: String?
    public let skipRecap: String?
    public let skipPreview: String?

    /// What to do at a segment of this kind: `off`, `ask` or `auto`.
    public func skip(_ kind: String) -> String {
        switch kind {
        case "intro": skipIntro ?? "ask"
        case "credits": skipCredits ?? "ask"
        case "recap": skipRecap ?? "ask"
        case "preview": skipPreview ?? "off"
        default: "off"
        }
    }
}

public struct PlaybackPlan: Codable, Sendable, Hashable {
    public struct Next: Codable, Sendable, Hashable {
        public let episodeId: String
        public let season: Int
        public let episode: Int
        public let title: String?
    }
    public struct Decision: Codable, Sendable, Hashable {
        public struct Selected: Codable, Sendable, Hashable {
            public let audioStreamIndex: Int?
            public let subtitleStreamIndex: Int?
        }
        public let selected: Selected
        public let audio: [AudioTrack]
        public let subtitles: [SubtitleTrack]
        public let bitrateKbps: Int?
        public let preferences: PlaybackPreferences?
    }
    public struct Stream: Codable, Sendable, Hashable {
        /// `file`: the file as it is. `hls`: converted for this device.
        public let type: String
        public let url: String
        public let signedUrl: String?
        public let transcodeId: String?
        public let stopUrl: String?
        /// For a converted stream: `remux`, `transcode audio` or `transcode`.
        public let how: String?
        public let height: Int?
        public let videoKbps: Int?
        public let audioStreamIndex: Int?
        public let burnSubtitleStreamIndex: Int?
        public var isConverted: Bool { type == "hls" }
    }
    /// What to send when playback starts.
    public struct SessionStart: Codable, Sendable, Hashable {
        public let startUrl: String
        public let fileId: String
        public let unitId: String?
        public let transcodeId: String?
    }
    public let titleId: String
    public let kind: String
    public let title: String
    public let episode: EpisodeRef?
    public let next: Next?
    public let playable: Bool
    public let reason: String?
    public let message: String?
    public let fileId: String?
    public let durationMs: Int?
    public let startPositionMs: Int?
    public let decision: Decision?
    public let stream: Stream?
    public let subtitlesUrl: String?
    public let session: SessionStart?
}

public struct PlaybackSession: Codable, Sendable, Hashable {
    public let id: String
    public let state: String
    public let positionMs: Int
    public let endMessage: String?
}

public struct FileMarkers: Codable, Sendable, Hashable {
    public struct Chapter: Codable, Sendable, Hashable {
        public let startMs: Int
        public let endMs: Int
        public let title: String?
    }
    public struct Segment: Codable, Sendable, Hashable {
        public let kind: String
        public let startMs: Int
        public let endMs: Int
    }
    public let chapters: [Chapter]
    public let segments: [Segment]

    public init(chapters: [Chapter] = [], segments: [Segment] = []) {
        self.chapters = chapters
        self.segments = segments
    }

    public func segment(at ms: Int) -> Segment? { segments.first { ms >= $0.startMs && ms < $0.endMs } }
}

/// Small pictures of the film at regular intervals, tiled into sheets.
public struct ScrubPreviews: Codable, Sendable, Hashable {
    public let ready: Bool
    public let pending: Bool?
    public let intervalSec: Double?
    public let width: Int?
    public let height: Int?
    public let cols: Int?
    public let rows: Int?
    public let count: Int?
    public let sheetUrl: String?

    /// Where picture `index` is: its sheet's address and its place on it, in pixels.
    public func place(of index: Int) -> (sheet: String, x: Int, y: Int, width: Int, height: Int)? {
        guard ready, let width, let height, let cols, let rows, cols > 0, rows > 0, let count, let sheetUrl, (0..<count).contains(index) else { return nil }
        let (sheet, at) = index.quotientAndRemainder(dividingBy: cols * rows)
        return (sheetUrl.replacingOccurrences(of: "{n}", with: String(sheet)), at % cols * width, at / cols * height, width, height)
    }
}

// MARK: - Keeping for offline

public struct Download: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let titleId: String
    public let episodeId: String?
    public let fileId: String
    /// `original` or `converted`.
    public let quality: String
    public let sizeBytes: Int?
    public let durationMs: Int?
    public let contentType: String
    public let expiresAt: String
    public let fileUrl: String?
    public let conversionUrl: String?
}

public struct Conversion: Codable, Sendable, Hashable {
    public let id: String
    public let playlistUrl: String
    public let stopUrl: String
}
