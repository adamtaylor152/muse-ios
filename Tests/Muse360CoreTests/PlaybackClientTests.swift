import Foundation
import Testing
@testable import Muse360Core

// The answers in Fixtures/playback were recorded from a Muse server built from its main branch, playing generated clips.

func playbackFixture(_ name: String) -> Data {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return try! Data(contentsOf: root.appendingPathComponent("Fixtures/playback/\(name).json"))
}

/// A server that answers from a script. Each test has its own, found by the host name it is asked at.
final class FakeServer: @unchecked Sendable {
    struct Call: Sendable { let method: String; let path: String; let token: String?; let body: [String: any Sendable] }
    typealias Answer = (status: Int, body: Data)

    let host = "\(UUID().uuidString.lowercased()).test"
    var base: String { "http://\(host)" }
    private let lock = NSLock()
    private var recorded: [Call] = []
    private let handler: @Sendable (Call) -> Answer

    init(_ handler: @escaping @Sendable (Call) -> Answer) {
        self.handler = handler
        Self.registry.withLock { $0[host] = self }
    }

    var calls: [Call] { lock.withLock { recorded } }

    /// Waits until this many requests have arrived, so a test can act while one is held.
    func hears(_ count: Int) async throws {
        for _ in 0..<1000 where calls.count < count { try await Task.sleep(for: .milliseconds(5)) }
        #expect(calls.count >= count)
    }

    fileprivate func answer(_ call: Call) -> Answer {
        lock.withLock { recorded.append(call) }
        return handler(call)
    }

    static let registry = Registry()
    final class Registry: @unchecked Sendable {
        private let lock = NSLock()
        private var servers: [String: FakeServer] = [:]
        func withLock<T>(_ body: (inout [String: FakeServer]) -> T) -> T { lock.withLock { body(&servers) } }
    }

    var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        return URLSession(configuration: config)
    }

    /// Without a `serverId` the stored one is an address, as for a server that did not say who it is.
    func connection(signedIn: Bool = true, serverId: String? = nil) -> MuseConnection {
        MuseConnection(store: InMemorySessionStore(initial: signedIn ? StoredServerSession(
            serverId: serverId ?? base, serverName: "Muse", lanUrl: nil, publicUrl: nil, fallbackUrl: base,
            accessToken: "old", refreshToken: "refresh-1", expiresAt: "", user: MobileUserDTO(id: "u", username: "owner")) : nil), urlSession: session)
    }

    func client() -> PlaybackClient { PlaybackClient(connection: connection(), clientDeviceId: "this-tv") }

    private final class Stub: URLProtocol, @unchecked Sendable {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        // On its own thread: one held answer must not hold the others.
        override func startLoading() { DispatchQueue.global().async { self.load() } }
        private func load() {
            let url = request.url!
            guard let server = FakeServer.registry.withLock({ $0[url.host()!] }) else {
                client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost)); return
            }
            var body = Data()
            if let stream = request.httpBodyStream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while case let n = stream.read(&buffer, maxLength: buffer.count), n > 0 { body.append(contentsOf: buffer[..<n]) }
                stream.close()
            }
            let fields = (try? JSONSerialization.jsonObject(with: body)) as? [String: any Sendable] ?? [:]
            let path = url.path() + (url.query().map { "?" + $0 } ?? "")
            let answer = server.answer(Call(method: request.httpMethod!, path: path, token: request.value(forHTTPHeaderField: "Authorization"), body: fields))
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: answer.body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

private let appleTV = DeviceIdentity(clientDeviceId: "this-tv", name: "Living room", platform: "tvos", appVersion: "1.0")

@Test func signsInWithACodeAndKeepsTheCertificate() async throws {
    let polls = Counter()
    let server = FakeServer { call in
        switch call.path {
        case "/api/v1/auth/device/start": (201, playbackFixture("device-start"))
        case "/api/v1/auth/device/poll": polls.next() == 1 ? (202, playbackFixture("device-pending")) : (200, playbackFixture("device-approved"))
        case "/api/v1/music/discovery": (200, playbackFixture("discovery"))
        default: (404, Data())
        }
    }
    let connection = server.connection(signedIn: false)
    let code = try await connection.startDeviceSignIn(serverUrl: server.base, device: appleTV)
    #expect(code.userCode == "ABCD-2345")
    #expect(server.calls[0].body["platform"] as? String == "tvos")
    #expect(try await connection.pollDeviceSignIn(serverUrl: server.base, code: code) == nil)
    let session = try #require(try await connection.pollDeviceSignIn(serverUrl: server.base, code: code))
    #expect(session.user.username == "owner")
    #expect(session.serverName == "Muse test server")
    #expect(session.certificate?.spkiSha256.isEmpty == false)
    #expect(await connection.currentSession() == session)
}

@Test func aRefusedOrSpentCodeSaysSo() async throws {
    let server = FakeServer { _ in (410, playbackFixture("device-gone")) }
    let code = try JSONDecoder().decode(DeviceCode.self, from: playbackFixture("device-start"))
    await #expect { try await server.connection(signedIn: false).pollDeviceSignIn(serverUrl: server.base, code: code) } throws: {
        ($0 as? Muse360APIError)?.code == "device-code-gone"
    }
}

@Test func signsInWithAPasswordAtTheAddressTheServerHas() async throws {
    let server = FakeServer { call in call.path == "/api/v1/auth/mobile/login" ? (200, playbackFixture("mobile-login")) : (401, Data()) }
    let session = try await server.connection(signedIn: false).signIn(serverUrl: server.base, username: "owner", password: "secret", device: appleTV)
    #expect(session.user.username == "owner")
    #expect(session.certificate != nil)
    #expect(server.calls.first?.body["clientDeviceId"] as? String == "this-tv")
}

/// Using a refresh token twice signs the device out, so many requests failing at once must renew once.
@Test func manyRequestsRenewTheTokenOnce() async throws {
    let server = FakeServer { call in
        if call.path == "/api/v1/auth/mobile/refresh" { Thread.sleep(forTimeInterval: 0.05); return (200, playbackFixture("refresh")) }
        return call.token == "Bearer old" ? (401, Data()) : (200, playbackFixture("home"))
    }
    let client = server.client()
    try await withThrowingTaskGroup(of: Void.self) { group in
        for _ in 0..<12 { group.addTask { _ = try await client.home() } }
        try await group.waitForAll()
    }
    #expect(server.calls.filter { $0.path.hasSuffix("/refresh") }.count == 1)
    #expect(await client.connection.currentSession()?.refreshToken == "muse_mr_example")
}

@Test func aDeviceSignedOutOnTheServerIsSignedOutHere() async throws {
    let server = FakeServer { _ in (401, Data(#"{"error":"Device session expired or revoked"}"#.utf8)) }
    let client = server.client()
    await #expect(throws: Muse360APIError.self) { try await client.home() }
    #expect(await client.connection.currentSession() == nil)
}

@Test func aServerErrorWhileRenewingKeepsTheSignIn() async throws {
    let server = FakeServer { call in call.path.hasSuffix("/refresh") ? (503, Data()) : (401, Data()) }
    let client = server.client()
    await #expect(throws: Muse360APIError.self) { try await client.home() }
    #expect(await client.connection.currentSession() != nil)
}

@Test func readsWhatBrowsingAnswers() throws {
    let decode = JSONDecoder()
    struct Home: Decodable { let rows: [HomeRow] }
    let rows = try decode.decode(Home.self, from: playbackFixture("home")).rows
    #expect(rows.map(\.id).prefix(2) == ["continue", "next-up"])
    #expect(rows[0].items.contains { $0.episode != nil && $0.progress?.fraction != nil })
    #expect(try decode.decode(TitlePage.self, from: playbackFixture("library-titles")).next != nil)

    let film = try decode.decode(TitleDetail.self, from: playbackFixture("title-movie"))
    #expect(!film.isShow && film.seasons.isEmpty && film.play?.episodeId == nil && film.play != nil)
    let show = try decode.decode(TitleDetail.self, from: playbackFixture("title-series"))
    #expect(show.isShow && show.play?.episodeId != nil && show.seasons.first?.name == "Season 1")

    let season = try decode.decode(SeasonPage.self, from: playbackFixture("season"))
    #expect(season.episodes.contains { $0.playable } && season.episodes.map(\.episode) == season.episodes.map(\.episode).sorted())
    #expect(try decode.decode(EpisodePage.self, from: playbackFixture("episode")).next?.episode == 2)
    #expect(try decode.decode([HouseholdProfile].self, from: playbackFixture("profiles")).contains { $0.hasPin && $0.managed })
}

@Test func readsEachKindOfPlan() throws {
    let plan = { (name: String) in try JSONDecoder().decode(PlaybackPlan.self, from: playbackFixture(name)) }
    let file = try plan("plan-file")
    #expect(file.playable && file.stream?.isConverted == false && file.stream?.signedUrl != nil && file.session?.transcodeId == nil)
    let converted = try plan("plan-hls")
    #expect(converted.stream?.isConverted == true && converted.stream?.how == "remux")
    #expect(converted.session?.transcodeId == converted.stream?.transcodeId)
    #expect(converted.next?.episode == 2)
    #expect(converted.decision?.audio.count == 2 && converted.decision?.preferences?.skip("intro") == "ask")
    let not = try plan("plan-unplayable")
    #expect(!not.playable && not.stream == nil && not.reason == "needs-converting" && not.message?.isEmpty == false)
}

@Test func readsWhatThePlayerNeeds() throws {
    let decode = JSONDecoder()
    let subtitles = try decode.decode([SubtitleFile].self, from: playbackFixture("subtitles"))
    #expect(subtitles.map(\.source) == ["file", "embedded"] && subtitles[1].idx == 3)
    let markers = try decode.decode(FileMarkers.self, from: playbackFixture("markers"))
    #expect(markers.chapters.count == 5)
    #expect(markers.segment(at: 6_000)?.kind == "intro")
    #expect(markers.segment(at: 18_000) == nil)
    let previews = try decode.decode(ScrubPreviews.self, from: playbackFixture("trickplay"))
    let place = try #require(previews.place(of: 6))
    #expect(place.x == 6 * place.width && place.y == 0 && place.sheet.contains("/trickplay/0.jpg"))
    #expect(previews.place(of: 7) == nil)
    let kept = try decode.decode(Download.self, from: playbackFixture("download-original"))
    #expect(kept.fileUrl != nil && kept.conversionUrl == nil)
    #expect(try decode.decode(Download.self, from: playbackFixture("download-converted")).conversionUrl != nil)
    #expect(try decode.decode(Conversion.self, from: playbackFixture("conversion")).playlistUrl.hasSuffix("index.m3u8"))
}

@Test func searchEscapesWhatWasTyped() async throws {
    #expect(PlaybackClient.path("/s", ["q": "rock + roll & more", "cursor": nil]) == "/s?q=rock%20%2B%20roll%20%26%20more")
    let server = FakeServer { _ in (200, playbackFixture("search")) }
    #expect(try await server.client().search("  ").isEmpty)
    #expect(server.calls.isEmpty)
    #expect(try await server.client().search("pi\u{0}").first?.title == "Pioneer One")
    #expect(server.calls[0].path == "/api/v1/playback/search?limit=50&q=pi")
}

@Test func aPlanSaysWhichDeviceAsksAndAProfileAsksForItsPin() async throws {
    let server = FakeServer { call in call.path.hasSuffix("/plan") ? (200, playbackFixture("plan-hls")) : (400, playbackFixture("switch-needs-pin")) }
    let client = server.client()
    _ = try await client.plan(.init(titleId: "t", profile: .safest))
    #expect(server.calls[0].body["deviceId"] as? String == "this-tv")
    await #expect { try await client.switchProfile(to: "p") } throws: { ($0 as? Muse360APIError)?.code == "pin" }
}

@Test func readsTheQRCodeMuseShows() {
    let code = PairingURIParser.parse("musemusic://pair?code=ABCD-2345&lan=http%3A%2F%2F192.168.1.50%3A4000&public=https%3A%2F%2Fmuse.example&pin=x")
    #expect(code == PairingPayload(serverUrl: "http://192.168.1.50:4000", code: "ABCD-2345", pin: "x"))
}

// MARK: - Whose token goes where

private let discovered = "/api/v1/music/discovery"
private let refused = Data(#"{"error":"Sign in to continue"}"#.utf8)

/// Away from home, something else can have the address the server has there, and answer everything.
@Test func somethingElseAtTheServersAddressGetsNoToken() async throws {
    let other = FakeServer { _ in (200, playbackFixture("discovery")) }
    let connection = other.connection(serverId: "another-server")
    await #expect(throws: URLError.self) { try await connection.data("/api/v1/playback/home") }
    #expect(other.calls.allSatisfy { $0.token == nil && $0.path == discovered })
    #expect(await connection.currentSession() != nil)
}

/// The same, noticed only when the token is refused: no refresh token is sent, and the sign-in is kept.
@Test func aRefusalFromSomethingElseDoesNotSignOut() async throws {
    let asked = Counter()
    let mine = try JSONDecoder().decode(ServerDiscoveryInfo.self, from: playbackFixture("discovery")).serverId
    let server = FakeServer { call in
        guard call.path == discovered else { return (401, refused) }
        return asked.next() == 1 ? (200, playbackFixture("discovery")) : (200, Data("<html>Sign in to the Wi-Fi</html>".utf8))
    }
    let connection = server.connection(serverId: mine)
    await #expect(throws: URLError.self) { try await connection.data("/api/v1/playback/home") }
    #expect(!server.calls.contains { $0.path.hasSuffix("/refresh") })
    #expect(await connection.currentSession() != nil)
}

@Test func aRequestFromBeforeASignInIsNotRepeatedAfterIt() async throws {
    let new = FakeServer { _ in (200, playbackFixture("mobile-login")) }
    let answer = DispatchSemaphore(value: 0)
    let old = FakeServer { _ in answer.wait(); return (401, refused) }
    let connection = old.connection()
    let late = Task { try await connection.data("/api/v1/playback/home") }
    try await old.hears(1)
    defer { answer.signal() }
    _ = try await connection.signIn(serverUrl: new.base, username: "owner", password: "secret", device: appleTV)
    answer.signal()
    await #expect(throws: CancellationError.self) { try await late.value }
    #expect(old.calls.map(\.token) == ["Bearer old"] && new.calls.allSatisfy { $0.token == nil })
    #expect(try await connection.url("/x").host() == new.host)
}

@Test func signingOutDoesNotWaitForTheServer() async throws {
    let answer = DispatchSemaphore(value: 0)
    let server = FakeServer { _ in answer.wait(); return (200, Data()) }
    let connection = server.connection()
    let told = await connection.signOut()
    // The server has been asked and has not answered.
    try await server.hears(1)
    #expect(await connection.currentSession() == nil)
    answer.signal()
    await told.value
    #expect(server.calls.map(\.path) == ["/api/v1/auth/logout"] && server.calls[0].token == "Bearer old")
}

@Test func aSignInGivenUpDoesNotComeBack() async throws {
    let answer = DispatchSemaphore(value: 0)
    let server = FakeServer { _ in answer.wait(); return (200, playbackFixture("mobile-login")) }
    let connection = server.connection(signedIn: false)
    let late = Task { try await connection.signIn(serverUrl: server.base, username: "owner", password: "secret", device: appleTV) }
    try await server.hears(1)
    await connection.forget()
    answer.signal()
    await #expect(throws: CancellationError.self) { try await late.value }
    #expect(await connection.currentSession() == nil)
}

@Test func theFingerprintOnTheScreenWinsOverTheOneInTheAnswer() async throws {
    let server = FakeServer { _ in (200, playbackFixture("mobile-login")) }
    let session = try await server.connection(signedIn: false).redeemPairingCode(serverUrl: server.base, code: "c", pin: "ab-_", device: appleTV)
    #expect(session.certificate?.spkiSha256 == "ab+/")
}

@Test func movingToAnotherProfileChangesWhoIsSignedIn() async throws {
    let server = FakeServer { call in (200, Data((call.path == "/api/v1/me" ? #"{"id":"r","username":"Robin","roles":[]}"# : #"{"ok":true}"#).utf8)) }
    let client = server.client()
    try await client.switchProfile(to: "r")
    #expect(await client.connection.currentSession()?.user.username == "Robin")
    #expect(await client.connection.currentSession()?.accessToken == "old")
}

@Test func readsASignInSavedByTheVersionBefore() throws {
    let old = #"{"serverId":"s","serverName":"Muse","fallbackUrl":"http://a","accessToken":"a","refreshToken":"r","expiresAt":"","user":{"id":"u","username":"owner"}}"#
    #expect(try JSONDecoder().decode(StoredServerSession.self, from: Data(old.utf8)).user.username == "owner")
}

// MARK: - Reporting

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func next() -> Int { lock.withLock { n += 1; return n } }
}

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var time = Date(timeIntervalSince1970: 0)
    var now: Date { lock.withLock { time } }
    func pass(_ seconds: Double) { lock.withLock { time += seconds } }
}

private let start = PlaybackPlan.SessionStart(startUrl: "/api/v1/playback/sessions", fileId: "f", unitId: nil, transcodeId: nil)

@Test func reportsWhatChangedAndNotEverySecond() async throws {
    let server = FakeServer { call in call.path.hasSuffix("/sessions") ? (201, playbackFixture("session")) : (200, Data("{}".utf8)) }
    let clock = Clock()
    let reporter = PlaybackReporter(client: server.client(), now: { clock.now })
    try await reporter.start(start, positionMs: 0)
    func sent() -> [String] { server.calls.dropFirst().map { $0.path.components(separatedBy: "/").last! } }
    for second in 1...12 { clock.pass(1); #expect(await reporter.update(positionMs: second * 1000, playing: true) == .carryOn) }
    #expect(sent() == ["progress"])
    clock.pass(1); _ = await reporter.update(positionMs: 40_000, playing: true) // a seek
    #expect(sent() == ["progress", "progress"])
    clock.pass(1); _ = await reporter.update(positionMs: 41_000, playing: false)
    #expect(sent().last == "pause")
    for _ in 1...50 { clock.pass(1); _ = await reporter.update(positionMs: 41_000, playing: false) }
    #expect(sent().suffix(2) == ["pause", "heartbeat"])
    await reporter.moved(to: "stream-2")
    clock.pass(1); _ = await reporter.update(positionMs: 41_000, playing: true)
    #expect(server.calls.last?.body["transcodeId"] as? String == "stream-2")
    await reporter.stop(positionMs: 42_000)
    #expect(sent().last == "stop")
    #expect(await !reporter.isRunning)
}

@Test func aChangedStreamIsReportedUntilTheServerHearsIt() async throws {
    let reports = Counter()
    let server = FakeServer { call in
        if call.path.hasSuffix("/sessions") { return (201, playbackFixture("session")) }
        return reports.next() == 1 ? (503, Data()) : (200, Data("{}".utf8))
    }
    let clock = Clock()
    let reporter = PlaybackReporter(client: server.client(), now: { clock.now })
    try await reporter.start(start, positionMs: 0)
    await reporter.moved(to: "stream-2")
    for second in 1...6 { clock.pass(1); _ = await reporter.update(positionMs: second * 1000, playing: true) }
    #expect(server.calls.dropFirst().map { $0.body["transcodeId"] as? String } == ["stream-2", "stream-2"])
}

@Test func leavingWhileItStartsEndsTheSession() async throws {
    let answer = DispatchSemaphore(value: 0)
    let server = FakeServer { call in
        if call.path.hasSuffix("/sessions") { answer.wait(); return (201, playbackFixture("session")) }
        return (200, Data("{}".utf8))
    }
    let reporter = PlaybackReporter(client: server.client())
    let starting = Task { try await reporter.start(start, positionMs: 0) }
    try await server.hears(1)
    await reporter.stop(positionMs: 1000)
    answer.signal()
    await #expect(throws: CancellationError.self) { try await starting.value }
    #expect(server.calls.last?.path.hasSuffix("/stop") == true)
    #expect(await !reporter.isRunning)
}

@Test(arguments: [(5.0, PlaybackReporter.Verdict.ended("Playback was stopped from Muse.")), (400.0, .lapsed)])
func aSessionThatEndedStopsOrIsStartedAgain(silence: Double, expected: PlaybackReporter.Verdict) async throws {
    let server = FakeServer { call in call.path.hasSuffix("/sessions") ? (201, playbackFixture("session")) : (409, playbackFixture("session-ended")) }
    let clock = Clock()
    let reporter = PlaybackReporter(client: server.client(), now: { clock.now })
    try await reporter.start(start, positionMs: 0)
    clock.pass(silence)
    #expect(await reporter.update(positionMs: 60_000, playing: true) == expected)
    #expect(await !reporter.isRunning)
}

@Test func aSessionEndedByAnAdminShowsTheirWords() async throws {
    let server = FakeServer { call in
        call.path.hasSuffix("/sessions") ? (201, playbackFixture("session"))
            : (409, Data(#"{"error":"x","code":"session-ended","session":{"id":"1","state":"stopped","positionMs":0,"endMessage":"Dinner is ready"}}"#.utf8))
    }
    let reporter = PlaybackReporter(client: server.client())
    try await reporter.start(start, positionMs: 0)
    #expect(await reporter.update(positionMs: 60_000, playing: true) == .ended("Dinner is ready"))
}

#if canImport(AVFoundation)
@Test func thisDeviceNeverClaimsToOpenMatroska() {
    let profile = CapabilityProfile.thisDevice
    #expect(profile.containers == ["mp4", "mov"] && profile.video.contains { $0.codec == "h264" } && profile.audio.contains { $0.codec == "aac" })
    #expect(profile.convertedOnly.containers.isEmpty && profile.convertedOnly.video == profile.video)
}
#endif
