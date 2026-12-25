import Foundation

/// The playlists the app writes around a converted stream, so that the system player's own menus have the subtitles
/// and its own scrubber has the pictures.
public enum StreamPlaylists {
    public struct Subtitle: Sendable, Equatable {
        public let name: String
        /// As the system writes languages (`en`), or nil.
        public let language: String?
        public let isForced: Bool
        public let isHearingImpaired: Bool
        /// On when playing starts.
        public let isChosen: Bool
        /// Its text on the Muse server.
        public let path: String
    }

    /// The text tracks as the menu names them. Two tracks may not have one name, or the player shows only one.
    public static func subtitles(_ files: [SubtitleFile], chosen: SubtitleFile?, locale: Locale = .current) -> [Subtitle] {
        var used: [String: Int] = [:]
        return files.compactMap { file in
            guard let path = file.url, !file.isImage else { return nil }
            let language = file.language.map { Locale.canonicalLanguageIdentifier(from: $0) }
            var name = language.flatMap { locale.localizedString(forIdentifier: $0) } ?? "Unknown language"
            if let title = file.title, !title.isEmpty, title.caseInsensitiveCompare(name) != .orderedSame { name += ", \(title)" }
            if file.isHearingImpaired { name += " for deaf and hard of hearing" }
            if file.isForced { name += " (forced)" }
            let seen = used[name, default: 0]
            used[name] = seen + 1
            return Subtitle(name: seen == 0 ? name : "\(name) \(seen + 1)", language: language, isForced: file.isForced,
                            isHearingImpaired: file.isHearingImpaired, isChosen: file.id == chosen?.id, path: path)
        }
    }

    /// `media` is the converted stream's own playlist. `range` is `PQ` or `HLG` for HDR.
    public static func main(media: String, subtitles: [Subtitle], kbps: Int?, range: String?, previews: ScrubPreviews?) -> String {
        var lines = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-INDEPENDENT-SEGMENTS"]
        for (n, track) in subtitles.enumerated() {
            var parts = ["TYPE=SUBTITLES", "GROUP-ID=\"subs\"", "NAME=\"\(quoted(track.name))\"", "URI=\"subtitles/\(n).m3u8\"",
                         "DEFAULT=\(track.isChosen ? "YES" : "NO")", "AUTOSELECT=\(track.isChosen || track.isForced ? "YES" : "NO")", "FORCED=\(track.isForced ? "YES" : "NO")"]
            if let language = track.language { parts.append("LANGUAGE=\"\(quoted(language))\"") }
            if track.isHearingImpaired { parts.append("CHARACTERISTICS=\"public.accessibility.transcribes-spoken-dialog,public.accessibility.describes-music-and-sound\"") }
            lines.append("#EXT-X-MEDIA:" + parts.joined(separator: ","))
        }
        var stream = ["BANDWIDTH=\((kbps ?? 20_000) * 1250)", "CLOSED-CAPTIONS=NONE"]
        if let range { stream.append("VIDEO-RANGE=\(range)") }
        if !subtitles.isEmpty { stream.append("SUBTITLES=\"subs\"") }
        lines += ["#EXT-X-STREAM-INF:" + stream.joined(separator: ","), media]
        if let previews, previews.ready, let width = previews.width, let height = previews.height {
            lines.append("#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=200000,CODECS=\"avc1.42c01e\",RESOLUTION=\(width)x\(height),URI=\"previews.m3u8\"")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// One text track as a playlist of a single part as long as the film.
    public static func subtitle(_ path: String, durationMs: Int) -> String {
        let seconds = Double(max(1, durationMs)) / 1000
        return """
        #EXTM3U
        #EXT-X-VERSION:7
        #EXT-X-TARGETDURATION:\(Int(seconds.rounded(.up)))
        #EXT-X-PLAYLIST-TYPE:VOD
        #EXTINF:\(seconds),
        \(path)
        #EXT-X-ENDLIST

        """
    }

    public static func previews(count: Int, intervalSec: Double) -> String {
        var lines = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-TARGETDURATION:\(Int(intervalSec.rounded(.up)))", "#EXT-X-PLAYLIST-TYPE:VOD",
                     "#EXT-X-I-FRAMES-ONLY", "#EXT-X-MAP:URI=\"previews/init.mp4\""]
        for n in 0..<count { lines += ["#EXTINF:\(intervalSec),", "previews/\(n).m4s"] }
        return (lines + ["#EXT-X-ENDLIST", ""]).joined(separator: "\n")
    }

    /// `PQ` or `HLG` when the start of a stream says its picture is HDR. The player shows it wrong unless told.
    public static func videoRange(ofStart data: Data) -> String? {
        guard let box = data.range(of: Data("colrnclx".utf8)), data.endIndex - box.upperBound >= 4 else { return nil }
        // Two bytes of colour primaries, then two of transfer characteristics (ISO 23091-2).
        switch Int(data[box.upperBound + 2]) << 8 | Int(data[box.upperBound + 3]) {
        case 16: return "PQ"
        case 18: return "HLG"
        default: return nil
        }
    }

    private static func quoted(_ text: String) -> String {
        String(text.map { $0 == "\"" ? "'" : $0.isNewline ? " " : $0 })
    }
}

extension PlaybackPlan {
    /// The text track to begin with. The plan names one only when it is inside the file, so for one beside the video the
    /// person's own choices are read here the way the server reads them.
    public func chosenSubtitle(among files: [SubtitleFile]) -> SubtitleFile? {
        if let index = decision?.selected.subtitleStreamIndex { return files.first { $0.idx == index } }
        guard let choices = decision?.preferences, let mode = choices.subtitleMode, mode != "off" else { return nil }
        let heard = decision?.audio.first { $0.index == decision?.selected.audioStreamIndex }?.language
        guard let wanted = choices.subtitleLanguage ?? choices.audioLanguage ?? heard else { return nil }
        let same = { (file: SubtitleFile) in
            file.language.map { Locale.canonicalLanguageIdentifier(from: $0) } == Locale.canonicalLanguageIdentifier(from: wanted)
        }
        let candidates = files.filter { !$0.isImage && $0.url != nil && same($0) }
        return mode == "always" ? candidates.first { !$0.isForced } ?? candidates.first : candidates.first { $0.isForced }
    }
}
