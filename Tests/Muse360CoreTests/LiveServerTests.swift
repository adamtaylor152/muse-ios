import AVFoundation
import Foundation
import Testing
@testable import Muse360Core

// Against a Muse server you run yourself, with a film and a show whose episodes have files:
//   MUSE_TEST_SERVER=http://127.0.0.1:4000 MUSE_TEST_USER=… MUSE_TEST_PASSWORD=… swift test --filter Live
// Skipped everywhere else, CI included.
private let env = ProcessInfo.processInfo.environment

/// One at a time: a person may have only so many converted streams, and the oldest gives way.
@Suite(.serialized, .enabled(if: env["MUSE_TEST_SERVER"] != nil)) struct Live {

@Test func liveServerSignsInBrowsesPlaysAndResumes() async throws {
    let base = env["MUSE_TEST_SERVER"]!
    let connection = MuseConnection(store: InMemorySessionStore())
    _ = try await connection.signIn(serverUrl: base, username: env["MUSE_TEST_USER"] ?? "", password: env["MUSE_TEST_PASSWORD"] ?? "",
                                    device: DeviceIdentity(clientDeviceId: "live-test", name: "Live test", platform: "ios", appVersion: "1"))
    let client = PlaybackClient(connection: connection, clientDeviceId: "live-test")
    #expect(try await !client.home().isEmpty)
    var plans: [PlaybackPlan] = []
    for library in try await client.libraries() {
        for card in try await client.titles(in: library.id).items {
            let detail = try await client.title(card.id)
            #expect(detail.title == card.title)
            let plan = try await client.plan(.init(titleId: card.id, profile: .thisDevice))
            if plan.playable { plans.append(plan) } else { #expect(plan.message?.isEmpty == false) }
        }
    }
    // One of each kind of stream, reported and resumed.
    let file = try #require(plans.first { $0.stream?.isConverted == false })
    let reporter = PlaybackReporter(client: client)
    try await reporter.start(#require(file.session), positionMs: 0)
    #expect(await reporter.update(positionMs: 30_000, playing: true) == .carryOn)
    await reporter.stop(positionMs: 40_000)
    // Asked of the title: a plan for something already watched once starts at the beginning, whatever was reached since.
    #expect(try await client.title(file.titleId).play?.positionMs == 40_000)
    for plan in plans { if let stop = plan.stream?.stopUrl { await client.stopStream(stop) } }
    // The device can always ask for a converted stream instead of the file.
    let converted = try await client.plan(.init(titleId: file.titleId, profile: CapabilityProfile.thisDevice.convertedOnly))
    let stream = try #require(converted.stream)
    #expect(stream.isConverted && stream.how == "remux")
    #expect(try await String(decoding: connection.data(stream.url), as: UTF8.self).hasPrefix("#EXTM3U"))
    await client.stopStream(stream.stopUrl!)
    await connection.signOut().value
}

/// The system player itself, on a converted stream: subtitles in its menu, the whole length, pictures for scrubbing.
@Test func liveSystemPlayerOpensAConvertedStream() async throws {
    let connection = MuseConnection(store: InMemorySessionStore())
    _ = try await connection.signIn(serverUrl: env["MUSE_TEST_SERVER"]!, username: env["MUSE_TEST_USER"] ?? "", password: env["MUSE_TEST_PASSWORD"] ?? "",
                                    device: DeviceIdentity(clientDeviceId: "live-player", name: "Live player", platform: "ios", appVersion: "1"))
    let client = PlaybackClient(connection: connection, clientDeviceId: "live-player")
    let gateway = StreamGateway(connection: connection)
    for card in try await client.search(env["MUSE_TEST_TITLE"] ?? "Pioneer One") {
        let plan = try await client.plan(.init(titleId: card.id, profile: .thisDevice))
        let file = try #require(plan.fileId), subtitles = try await client.subtitles(at: #require(plan.subtitlesUrl))
        let previews = try await client.scrubPreviews(file: file)
        let url = try await gateway.open(plan, client: client, subtitles: subtitles, previews: previews)
        let asset = AVURLAsset(url: url)
        let legible = try await asset.loadMediaSelectionGroup(for: .legible)
        #expect(legible?.options.map(\.displayName).count == subtitles.count { !$0.isImage })
        #expect(try await abs(asset.load(.duration).seconds * 1000 - Double(plan.durationMs ?? 0)) < 1500)
        #expect(try await asset.load(.variants).count == 1)
        if previews.ready {
            let first = try await URLSession.shared.data(from: gateway.url(of: "previews/init.mp4")).0
            var film = first
            for n in 0..<(previews.count ?? 0) { film += try await URLSession.shared.data(from: gateway.url(of: "previews/\(n).m4s")).0 }
            let kept = FileManager.default.temporaryDirectory.appendingPathComponent("previews-\(UUID().uuidString).mp4")
            try film.write(to: kept)
            defer { try? FileManager.default.removeItem(at: kept) }
            #expect(try await AVURLAsset(url: kept).loadTracks(withMediaType: .video).count == 1)
        }
        let player = await AVPlayer(playerItem: AVPlayerItem(asset: asset))
        await player.seek(to: CMTime(value: 30, timescale: 1))
        await player.play()
        for _ in 0..<40 where await player.currentTime().seconds < 31 { try await Task.sleep(for: .milliseconds(250)) }
        let reached = await player.currentTime().seconds, problem = await player.currentItem?.error, refusal = await gateway.refusal
        #expect(reached >= 31, "\(String(describing: problem)) \(refusal ?? "")")
        await player.replaceCurrentItem(with: nil)
        if let stop = plan.stream?.stopUrl { await client.stopStream(stop) }
    }
    await gateway.close()
    await connection.signOut().value
}
}
