import Foundation
import Testing
@testable import Muse360Core

// Against a Muse server you run yourself, with a film and a show whose episodes have files:
//   MUSE_TEST_SERVER=http://127.0.0.1:4000 MUSE_TEST_USER=… MUSE_TEST_PASSWORD=… swift test --filter live
// Skipped everywhere else, CI included.
private let env = ProcessInfo.processInfo.environment

@Test(.enabled(if: env["MUSE_TEST_SERVER"] != nil))
func liveServerSignsInBrowsesPlaysAndResumes() async throws {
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
