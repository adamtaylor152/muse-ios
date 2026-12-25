import Foundation

/// Tells the server what is playing, so resume and Continue watching work on every device.
///
/// The player says where it is as often as it likes; this decides what is worth sending: a change at once, a position
/// every ten seconds, and while paused a sign of life well inside the three minutes the server waits.
public actor PlaybackReporter {
    public enum Verdict: Sendable, Equatable {
        case carryOn
        /// The server ended the session on purpose. Stop, and show this.
        case ended(String)
        /// It ended because this device was asleep or out of reach. Ask for a new plan and carry on from here.
        case lapsed
    }

    private let client: PlaybackClient
    private let now: @Sendable () -> Date
    private var session: String?
    private var heard = Date.distantPast
    private var sent: (at: Date, positionMs: Int, playing: Bool)?
    private var transcodeId: String?

    public init(client: PlaybackClient, now: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client
        self.now = now
    }

    public var isRunning: Bool { session != nil }

    /// Starts the session. Throws `code == "stream-limit"` when the person is already playing on as many devices as they may.
    public func start(_ start: PlaybackPlan.SessionStart, positionMs: Int) async throws {
        let made = try await client.startSession(start, positionMs: positionMs)
        session = made.id
        heard = now()
        sent = (now(), positionMs, true)
        transcodeId = nil
    }

    /// The converted stream changed (another quality or sound track): named in the next report, which ends the old one.
    public func moved(to stream: String?) { transcodeId = stream }

    public func update(positionMs: Int, playing: Bool) async -> Verdict {
        guard let session else { return .carryOn }
        let time = now()
        if let sent, transcodeId == nil, sent.playing == playing {
            let since = time.timeIntervalSince(sent.at)
            // A jump is a seek: the position is not where ten seconds or less of playing would have put it.
            let expected = sent.positionMs + (playing ? Int(since * 1000) : 0)
            let seeked = abs(positionMs - expected) > 5_000
            if !seeked && since < (playing ? 10 : 45) { return .carryOn }
            if !seeked && !playing {
                self.sent = (time, positionMs, false)
                return await send { try await $0.heartbeat(session) }
            }
        }
        sent = (time, positionMs, playing)
        if let stream = transcodeId {
            transcodeId = nil
            return await send { try await $0.report(session, positionMs: positionMs, state: playing ? "playing" : "paused", transcodeId: stream) }
        }
        return await send {
            if playing { try await $0.report(session, positionMs: positionMs, state: "playing") } else { try await $0.pause(session, positionMs: positionMs) }
        }
    }

    public func stop(positionMs: Int) async {
        guard let session else { return }
        self.session = nil
        try? await client.stop(session, positionMs: positionMs)
    }

    private func send(_ report: (PlaybackClient) async throws -> Void) async -> Verdict {
        do {
            try await report(client)
            heard = now()
            return .carryOn
        } catch let error as Muse360APIError where error.statusCode == 404 || error.statusCode == 409 {
            session = nil
            if error.code == "transcode-gone" { return .lapsed }
            if case .refused(_, _, _, let said?) = error, !said.isEmpty { return .ended(said) }
            return now().timeIntervalSince(heard) > 170 ? .lapsed : .ended("Playback was stopped from Muse.")
        } catch {
            // Out of reach for a moment. The film goes on, and the next report catches up.
            return .carryOn
        }
    }
}
