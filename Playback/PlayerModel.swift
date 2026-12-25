import AVFoundation
import AVKit
import Muse360Core
import Observation

/// What the person pressed play on.
struct PlayItem: Identifiable, Hashable {
    let titleId: String
    var episodeId: String?
    /// Where to begin. Nil starts where the server says this person stopped.
    var positionMs: Int?
    var id: String { "\(titleId)/\(episodeId ?? "")" }
}

/// One sitting in front of a film or a run of episodes: asks for a plan, plays it in the system player, reports it, and
/// asks again when the stream ends early, the person picks another quality, or the next episode begins.
@MainActor
@Observable
final class PlayerModel {
    enum Phase: Equatable {
        case opening, playing, upNext, finished
        case failed(String)
    }

    /// Something worth one press now.
    enum Offer: Equatable {
        case skip(String, toMs: Int)
        case next(String)
        var label: String { switch self { case .skip(let label, _), .next(let label): label } }
    }

    private(set) var phase = Phase.opening
    private(set) var offer: Offer?
    private(set) var plan: PlaybackPlan?
    private(set) var markers = FileMarkers()
    /// Asked for by the person. Nil is the file's own quality.
    private(set) var maxKbps: Int?
    let player = AVPlayer()

    @ObservationIgnored private let client: PlaybackClient
    @ObservationIgnored private let gateway: StreamGateway
    @ObservationIgnored private let reporter: PlaybackReporter
    @ObservationIgnored private var item: PlayItem
    @ObservationIgnored private var audio: Int?
    @ObservationIgnored private var burned: Int?
    @ObservationIgnored private var changed = false
    /// What this device says it plays: itself first, then streams only, then the plainest stream, as each one fails.
    @ObservationIgnored private var rung = 0
    @ObservationIgnored private var recoveries: [Date] = []
    @ObservationIgnored private var dealtWith: Set<Int> = []
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var watching: [Task<Void, Never>] = []
    @ObservationIgnored private var asleepAt: Int?
    /// Where playing should begin once the picture is there; until then the player says zero.
    @ObservationIgnored private var headingFor = 0

    init(item: PlayItem, client: PlaybackClient) {
        self.item = item
        self.client = client
        gateway = StreamGateway(connection: client.connection)
        reporter = PlaybackReporter(client: client)
        // Tracks are chosen by the person's choices on the server, not by the device's.
        player.appliesMediaSelectionCriteriaAutomatically = false
    }

    var positionMs: Int {
        guard let current = player.currentItem, current.status == .readyToPlay, player.currentTime().isNumeric else { return headingFor }
        return max(0, Int(player.currentTime().seconds * 1000))
    }

    // MARK: - From the screen

    func begin() {
        guard loading == nil else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        load(at: item.positionMs)
        watching = [
            Task { [weak self] in while !Task.isCancelled { await self?.look(); try? await Task.sleep(for: .milliseconds(500)) } },
            Task { [weak self] in while !Task.isCancelled { await self?.report(); try? await Task.sleep(for: .seconds(1)) } },
        ]
    }

    func end() {
        let at = positionMs
        loading?.cancel()
        watching.forEach { $0.cancel() }
        watching = []
        player.pause()
        player.replaceCurrentItem(with: nil)
        let unplayed = phase == .opening ? plan?.stream?.stopUrl : nil
        Task { [reporter, gateway, client] in
            await reporter.stop(positionMs: at)
            await gateway.close()
            if let unplayed { await client.stopStream(unplayed) }
        }
    }

    /// The app is leaving the screen. The server is told, so the place is kept and the stream is not held for nobody.
    func sleep() {
        guard phase == .playing, asleepAt == nil else { return }
        let at = positionMs
        asleepAt = at
        player.pause()
        Task { [reporter] in await reporter.stop(positionMs: at) }
    }

    func wake() {
        guard let at = asleepAt else { return }
        load(at: at)
    }

    func tryAgain() {
        recoveries = []
        rung = 0
        load(at: headingFor)
    }

    func choose(quality: Int?) { maxKbps = quality; reload() }
    func choose(audio index: Int) { audio = index; reload() }
    /// A subtitle track that is pictures, drawn into the video by the server. Nil for none.
    func choose(pictureSubtitles index: Int?) { burned = index; reload() }

    func take(_ offer: Offer) {
        self.offer = nil
        switch offer {
        case .skip(_, let toMs): player.seek(to: CMTime(value: Int64(toMs), timescale: 1000), toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
        case .next: playNext()
        }
    }

    func playNext() {
        guard let next = plan?.next else { return phase = .finished }
        let at = positionMs, ended = phase == .upNext
        item = PlayItem(titleId: item.titleId, episodeId: next.episodeId)
        audio = nil
        burned = nil
        rung = 0
        dealtWith = []
        offer = nil
        player.replaceCurrentItem(with: nil)
        loading?.cancel()
        loading = Task { [reporter] in
            if !ended { await reporter.stop(positionMs: at) }
            await open(at: nil)
        }
    }

    // MARK: - Choices to offer

    /// Qualities below the file's own, in kilobits a second.
    var qualities: [Int] {
        guard let own = plan?.decision?.bitrateKbps else { return [] }
        return [20_000, 12_000, 8000, 4000, 2000, 1000].filter { $0 < own }
    }

    /// The sound tracks, when the system player cannot offer them itself: a converted stream has one.
    var soundTracks: [AudioTrack] {
        guard let plan, plan.stream?.isConverted == true, let tracks = plan.decision?.audio, tracks.count > 1 else { return [] }
        return tracks
    }

    var currentSound: Int? { plan?.stream?.audioStreamIndex ?? plan?.decision?.selected.audioStreamIndex }
    var pictureSubtitles: [SubtitleTrack] { plan?.decision?.subtitles.filter(\.isImage) ?? [] }
    var currentPictureSubtitles: Int? { plan?.stream?.burnSubtitleStreamIndex }

    // MARK: - Opening

    private func reload() {
        changed = true
        load(at: positionMs)
    }

    private func load(at start: Int?) {
        loading?.cancel()
        loading = Task { await open(at: start) }
    }

    private func open(at start: Int?) async {
        phase = .opening
        offer = nil
        do {
            try await prepare(at: start)
            guard !Task.isCancelled else { return }
            phase = .playing
            // Coming back to the app shows the picture where it was, and waits to be told.
            if asleepAt == nil { player.play() }
            asleepAt = nil
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            guard !Task.isCancelled else { return }
            player.replaceCurrentItem(with: nil)
            phase = .failed(Self.say(error))
        }
    }

    private func prepare(at start: Int?) async throws {
        let before = plan?.stream
        let shown = await selectedSubtitle()
        // Kept over a change of quality or sound, started afresh with a new title.
        let sound = audio, pictures = burned
        var request = PlaybackClient.PlanRequest(titleId: item.titleId, episodeId: item.episodeId, profile: [CapabilityProfile.thisDevice, CapabilityProfile.thisDevice.convertedOnly, .safest][rung])
        request.audioStreamIndex = sound
        request.burnSubtitleStreamIndex = pictures
        request.maxKbps = maxKbps
        request.startMs = start
        var plan = try await client.plan(request)
        guard plan.playable, let stream = plan.stream, let session = plan.session, let file = plan.fileId else {
            throw Unplayable(message: plan.message ?? "Muse has nothing it can play here.")
        }
        async let marked = client.markers(file: file)
        async let sheets = client.scrubPreviews(file: file)
        var subtitles: [SubtitleFile] = []
        if let list = plan.subtitlesUrl { subtitles = (try? await client.subtitles(at: list)) ?? [] }
        var starting = session
        if !stream.isConverted, subtitles.contains(where: { $0.url != nil && !$0.isImage }) {
            // The system player shows text beside a file only when it comes as a stream, which costs the server next to
            // nothing while the picture and sound are copied.
            request.profile = CapabilityProfile.thisDevice.convertedOnly
            if let streamed = try? await client.plan(request), streamed.playable, let itsSession = streamed.session {
                if streamed.stream?.how == "remux" {
                    plan = streamed
                    starting = itsSession
                } else if let stop = streamed.stream?.stopUrl {
                    await client.stopStream(stop)
                }
            }
        }
        let position = start ?? plan.startPositionMs ?? 0
        headingFor = position
        do {
            try Task.checkCancellation()
            if await reporter.isRunning {
                if let id = plan.stream?.transcodeId { await reporter.moved(to: id) } else if let old = before?.stopUrl { await client.stopStream(old) }
            } else {
                try await reporter.start(starting, positionMs: position)
            }
            self.plan = plan
            let previews = try? await sheets
            markers = (try? await marked) ?? FileMarkers()
            let url = try await gateway.open(plan, client: client, subtitles: subtitles, previews: previews)
            let playing = AVPlayerItem(url: url)
            describe(playing, plan)
            try Task.checkCancellation()
            player.replaceCurrentItem(with: playing)
            if position > 0 { await player.seek(to: CMTime(value: Int64(position), timescale: 1000)) }
            await chooseTracks(of: playing, plan: plan, subtitle: changed ? .some(shown) : nil)
            changed = false
        } catch {
            if let stop = plan.stream?.stopUrl { Task { [client] in await client.stopStream(stop) } }
            throw error
        }
    }

    private func selectedSubtitle() async -> String? {
        guard let current = player.currentItem, let group = try? await current.asset.loadMediaSelectionGroup(for: .legible) else { return nil }
        return current.currentMediaSelection.selectedMediaOption(in: group)?.displayName
    }

    private func chooseTracks(of playing: AVPlayerItem, plan: PlaybackPlan, subtitle: String??) async {
        if let group = try? await playing.asset.loadMediaSelectionGroup(for: .legible) {
            // After a change of quality, what was on stays on. Otherwise what the person's choices picked.
            let wanted = subtitle.map { name in group.options.first { $0.displayName == name } } ?? group.defaultOption
            playing.select(wanted, in: group)
        }
        // A file played as it is has all its sound tracks, in the order the server lists them.
        if plan.stream?.isConverted == false, let tracks = plan.decision?.audio, let index = tracks.firstIndex(where: { $0.index == plan.decision?.selected.audioStreamIndex }),
           let group = try? await playing.asset.loadMediaSelectionGroup(for: .audible), group.options.count == tracks.count {
            playing.select(group.options[index], in: group)
        }
    }

    private func describe(_ playing: AVPlayerItem, _ plan: PlaybackPlan) {
        var facts: [(AVMetadataIdentifier, String)] = [(.commonIdentifierTitle, plan.episode?.title ?? plan.title)]
        if let episode = plan.episode { facts.append((.iTunesMetadataTrackSubTitle, "\(plan.title), season \(episode.season), episode \(episode.episode)")) }
        playing.externalMetadata = facts.map { Self.fact($0, $1) }
        #if os(tvOS)
        let chapters = markers.chapters.enumerated().map { n, chapter in
            AVTimedMetadataGroup(items: [Self.fact(.commonIdentifierTitle, chapter.title ?? "Chapter \(n + 1)")],
                                 timeRange: CMTimeRange(start: CMTime(value: Int64(chapter.startMs), timescale: 1000), end: CMTime(value: Int64(chapter.endMs), timescale: 1000)))
        }
        if chapters.count > 1 { playing.navigationMarkerGroups = [AVNavigationMarkersGroup(title: "Chapters", timedNavigationMarkers: chapters)] }
        #endif
    }

    private static func fact(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as NSString
        item.extendedLanguageTag = "und"
        return item
    }

    // MARK: - While it plays

    private func look() async {
        guard phase == .playing, asleepAt == nil, let current = player.currentItem else { return }
        let refusal = await gateway.refusal
        guard phase == .playing, current === player.currentItem else { return }
        if current.status == .failed || refusal == "transcode-gone" || refusal == "no-session" || refusal == "transcode-failed" {
            return recover(refusal: refusal)
        }
        guard current.status == .readyToPlay else { return }
        let at = positionMs, length = plan?.durationMs ?? Int((current.duration.isNumeric ? current.duration.seconds : 0) * 1000)
        // The end of a stream can be a little short of the length the file states.
        if length > 0, at >= length - 400, player.timeControlStatus != .playing { return finish(at: length) }
        let segment = markers.segment(at: at)
        guard let segment, !dealtWith.contains(segment.startMs) else { return offer = nil }
        let toTheEnd = segment.kind == "credits" && length > 0 && segment.endMs >= length - 5000
        switch plan?.decision?.preferences?.skip(segment.kind) ?? "off" {
        case "auto":
            dealtWith.insert(segment.startMs)
            if toTheEnd { finish(at: length) } else { take(.skip("", toMs: segment.endMs)) }
        case "ask":
            if toTheEnd, plan?.next != nil { offer = .next("Next episode") } else { offer = .skip("Skip \(segment.kind)", toMs: segment.endMs) }
        default: offer = nil
        }
    }

    private func finish(at length: Int) {
        player.pause()
        offer = nil
        phase = plan?.next == nil ? .finished : .upNext
        Task { [reporter] in await reporter.stop(positionMs: length) }
    }

    /// The stream ended early or would not open. The same again for a stream the server let go of, something plainer for
    /// one the player could not open, and the reason when neither helps.
    private func recover(refusal: String?) {
        let at = positionMs
        recoveries = recoveries.filter { $0.timeIntervalSinceNow > -60 } + [Date()]
        if refusal == nil { rung += 1 }
        guard recoveries.count <= 3, rung < 3 else {
            player.replaceCurrentItem(with: nil)
            headingFor = at
            rung = 0
            Task { [reporter] in await reporter.stop(positionMs: at) }
            return phase = .failed(refusal == "unreachable" ? Self.unreachable : "Muse could not play this here.")
        }
        load(at: at)
    }

    private func report() async {
        guard phase == .playing, asleepAt == nil, player.currentItem?.status == .readyToPlay else { return }
        switch await reporter.update(positionMs: positionMs, playing: player.timeControlStatus != .paused) {
        case .carryOn: break
        case .lapsed: load(at: positionMs)
        case .ended(let message):
            headingFor = positionMs
            player.replaceCurrentItem(with: nil)
            phase = .failed(message)
        }
    }

    // MARK: - Words

    private struct Unplayable: Error { let message: String }
    private static let unreachable = "Muse cannot be reached. Check that this device and the server are on the network."

    static func say(_ error: Error) -> String {
        switch error {
        case let error as Unplayable: error.message
        case is URLError: unreachable
        default: error.localizedDescription
        }
    }
}

extension AudioTrack {
    var name: String {
        let spoken = language.flatMap { Locale.current.localizedString(forIdentifier: Locale.canonicalLanguageIdentifier(from: $0)) } ?? "Unknown language"
        let layout = channels.map { switch $0 { case 1: ", mono"; case 2: ", stereo"; case 6: ", 5.1"; case 8: ", 7.1"; default: "" } } ?? ""
        return spoken + (title.map { ", \($0)" } ?? "") + layout
    }
}

extension SubtitleTrack {
    var name: String {
        let spoken = language.flatMap { Locale.current.localizedString(forIdentifier: Locale.canonicalLanguageIdentifier(from: $0)) } ?? "Unknown language"
        return spoken + (title.map { ", \($0)" } ?? "") + (isForced ? " (forced)" : "") + (isHearingImpaired ? " for deaf and hard of hearing" : "")
    }
}

func qualityName(_ kbps: Int) -> String { kbps >= 1000 ? "\(kbps / 1000) Mbps" : "\(kbps) kbps" }
