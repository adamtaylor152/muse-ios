import Foundation
import Testing
@testable import Muse360Core

@Test func thePlayerReadsTheServerThroughTheGatewayAndNobodyElseDoes() async throws {
    let film = Data((0..<200_000).map { UInt8($0 % 251) })
    let server = FakeServer { call in
        if call.path.hasSuffix("/refresh") { return (200, playbackFixture("refresh")) }
        if call.token == "Bearer old" { return (401, Data()) }
        return call.path == "/api/v1/film" ? (200, film) : (404, Data(#"{"error":"Gone","code":"transcode-gone"}"#.utf8))
    }
    let gateway = StreamGateway(connection: server.connection())
    try await gateway.serve(["main.m3u8": .init(type: "application/vnd.apple.mpegurl") { Data("#EXTM3U".utf8) }])
    func get(_ url: URL, range: String? = nil) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        if let range { request.setValue(range, forHTTPHeaderField: "Range") }
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, response as! HTTPURLResponse)
    }
    let main = try await gateway.url(of: "main.m3u8")
    #expect(try await get(main).0 == Data("#EXTM3U".utf8))
    let part = try await get(main, range: "bytes=1-3")
    #expect(part.1.statusCode == 206 && part.0 == Data("EXT".utf8))
    // The token is added, and renewed when it has ended.
    let (body, answer) = try await get(gateway.url(onServer: "/api/v1/film"))
    #expect(answer.statusCode == 200 && body == film)
    // Why the player stopped is kept, since the player only knows that it did.
    #expect(try await get(gateway.url(onServer: "/api/v1/gone")).1.statusCode == 404)
    #expect(await gateway.refusal == "transcode-gone")
    // Another app that finds the port does not know the key.
    let guess = URL(string: "http://127.0.0.1:\(main.port!)/s/api/v1/film")!
    #expect(try await get(guess).1.statusCode == 404)
    await gateway.close()
}

@Test func readsRangesTheWayThePlayerAsks() {
    #expect(ByteRange.parse("bytes=0-1", size: 10) == 0..<2)
    #expect(ByteRange.parse("bytes=4-", size: 10) == 4..<10)
    #expect(ByteRange.parse("bytes=-3", size: 10) == 7..<10)
    #expect(ByteRange.parse("bytes=2-99", size: 10) == 2..<10)
    #expect(ByteRange.parse("bytes=10-", size: 10) == nil)
    #expect(ByteRange.parse("bytes=5-2", size: 10) == nil)
}

@Test func writesPlaylistsWithSubtitlesAndPreviews() throws {
    let files = try JSONDecoder().decode([SubtitleFile].self, from: playbackFixture("subtitles"))
    let tracks = StreamPlaylists.subtitles(files + files, chosen: files[1], locale: Locale(identifier: "en"))
    #expect(tracks.map(\.name) == ["Spanish", "English", "Spanish 2", "English 2"])
    #expect(tracks.map(\.language) == ["es", "en", "es", "en"])
    let previews = try JSONDecoder().decode(ScrubPreviews.self, from: playbackFixture("trickplay"))
    let main = StreamPlaylists.main(media: "s/x.m3u8", subtitles: tracks, kbps: 2000, range: "PQ", previews: previews)
    #expect(main.contains("BANDWIDTH=2500000,CLOSED-CAPTIONS=NONE,VIDEO-RANGE=PQ,SUBTITLES=\"subs\"\ns/x.m3u8\n"))
    #expect(main.contains("NAME=\"English\",URI=\"subtitles/1.m3u8\",DEFAULT=YES") && main.contains("RESOLUTION=240x134"))
    #expect(StreamPlaylists.previews(count: 7, intervalSec: 10).components(separatedBy: "#EXTINF").count == 8)
}

@Test func findsWhetherAStreamIsHDR() {
    let box = { (transfer: UInt8) in Data([0, 0, 0, 19]) + Data("colrnclx".utf8) + Data([0, 9, 0, transfer, 0, 9, 0]) }
    #expect(StreamPlaylists.videoRange(ofStart: box(16)) == "PQ")
    #expect(StreamPlaylists.videoRange(ofStart: box(18)) == "HLG")
    #expect(StreamPlaylists.videoRange(ofStart: box(1)) == nil)
    #expect(StreamPlaylists.videoRange(ofStart: Data("colrnclx".utf8)) == nil)
}
