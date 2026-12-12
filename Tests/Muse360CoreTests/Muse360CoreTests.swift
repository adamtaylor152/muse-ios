import Foundation
import Testing
@testable import Muse360Core

private func fixtureData(_ filename: String) throws -> Data {
    let testFile = URL(fileURLWithPath: #filePath)
    let repoRoot = testFile
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let fixtureURL = repoRoot.appendingPathComponent("Fixtures").appendingPathComponent(filename)
    return try Data(contentsOf: fixtureURL)
}

@Test func decodesServerDiscoveryWithImageCdn() throws {
    let data = try fixtureData("server-discovery.json")
    let info = try JSONDecoder().decode(ServerDiscoveryInfo.self, from: data)
    #expect(info.protocolVersion == muse360ProtocolVersion)
    #expect(info.serverName == "Home Muse 360")
    #expect(info.imageCdn?.enabled == true)
    #expect(info.imageCdn?.aggregatorUrl == "https://api.ajtaylor.net")
}

@Test func decodesLibraryPageFixture() throws {
    let data = try fixtureData("library-page.json")
    let page = try JSONDecoder().decode(LibraryPageResponse.self, from: data)
    #expect(page.total == 2)
    #expect(page.items[0].title == "Interstellar")
    #expect(page.items[0].resolution == "2160p")
    #expect(page.items[1].episodes?.have == 9)
    #expect(page.items[1].episodes?.total == 19)
}

@Test func decodesQueueCalendarRequestsSystemAndDroppingTodayFixtures() throws {
    let queue = try JSONDecoder().decode([QueueItemDTO].self, from: fixtureData("queue.json"))
    #expect(queue.count == 1)
    #expect(queue[0].client == "qBittorrent")
    #expect(queue[0].progress == 0.64)

    let calendar = try JSONDecoder().decode([CalendarEntryDTO].self, from: fixtureData("calendar.json"))
    #expect(calendar.count == 2)
    #expect(calendar[0].episodeCode == "S02E01")
    #expect(calendar[1].releaseKind == "digital")

    let requests = try JSONDecoder().decode([MediaRequestDTO].self, from: fixtureData("requests.json"))
    #expect(requests.count == 1)
    #expect(requests[0].voteCount == 2)
    #expect(requests[0].is4k == true)

    let system = try JSONDecoder().decode(SystemStatusResponse.self, from: fixtureData("system-status.json"))
    #expect(system.runtime.museVersion == "0.5.0")
    #expect(system.disks.first?.usedPct == 74)
    #expect(system.tasks.first?.kind == "rss-sync")

    let dropping = try JSONDecoder().decode(DroppingTodayReport.self, from: fixtureData("dropping-today.json"))
    #expect(dropping.total == 2)
    #expect(dropping.episodes.first?.isSeasonPremiere == true)
}

@Test func rewritesAllowlistedArtworkToCloudflareR2Edge2() {
    let cdn = MobileImageCdnConfig(enabled: true, aggregatorUrl: "https://api.ajtaylor.net", webpSupported: true)
    let poster = Muse360APIClient.resolvePosterURL(posterPath: "/gEU2QniE6E77NI6lCU6MxlNBvIx.jpg", width: 500, imageCdn: cdn)
    #expect(poster?.absoluteString.hasPrefix("https://api.ajtaylor.net/v1/img?u=https://image.tmdb.org/t/p/w500/gEU2QniE6E77NI6lCU6MxlNBvIx.jpg") == true)
    #expect(poster?.absoluteString.contains("&w=500") == true)

    let local = Muse360APIClient.resolveEdgeArtworkURL("http://192.168.1.50:4000/poster.jpg", width: 500, imageCdn: cdn)
    #expect(local == "http://192.168.1.50:4000/poster.jpg")
}

@Test func parsesMuse360PairingURI() {
    let parsed = PairingURIParser.parse("muse360://pair?server=https://muse.example.com&code=PAIR9988")
    #expect(parsed?.serverUrl == "https://muse.example.com")
    #expect(parsed?.code == "PAIR9988")
}

@Test func decodesMilestone2ReleasesRadarAndIssuesFixtures() throws {
    let releases = try JSONDecoder().decode([WorkReleaseDecisionDTO].self, from: fixtureData("work-releases.json"))
    #expect(releases.count == 2)
    #expect(releases[0].accepted == true)
    #expect(releases[0].facts?.resolution == "2160p")
    #expect(releases[1].rejections.contains("dvNoHdr"))

    let radar = try JSONDecoder().decode([ReleaseRadarEntryDTO].self, from: fixtureData("release-radar.json"))
    #expect(radar.count == 1)
    #expect(radar[0].nextKind == "digital")
    #expect(radar[0].daysUntil == 6)

    let issues = try JSONDecoder().decode([MediaIssueDTO].self, from: fixtureData("issues.json"))
    #expect(issues.count == 1)
    #expect(issues[0].kind == "subtitles")
    #expect(issues[0].status == "open")
}

@Test func persistsAndReloadsOfflineSnapshot() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("muse360-test-\(UUID().uuidString)")
    let store = OfflineSnapshotStore(directory: dir)
    let snap = AppOfflineSnapshot(
        serverName: "Home Muse 360",
        totalMovies: 42,
        totalTVShows: 15,
        movies: [],
        tvShows: [],
        queue: [],
        calendar: [],
        releaseRadar: [],
        requests: [],
        issues: [],
        droppingToday: nil
    )
    store.save(snap)
    let loaded = store.load()
    #expect(loaded?.serverName == "Home Muse 360")
    #expect(loaded?.totalMovies == 42)
    store.clear()
    #expect(store.load() == nil)
}

@Test func decodesMilestone3CollectionsTargetsMediaServersNowPlayingAndNotifications() throws {
    let cols = try JSONDecoder().decode([SmartCollectionDTO].self, from: fixtureData("smart-collections.json"))
    #expect(cols.count == 1)
    #expect(cols[0].matchCount == 18)

    let targets = try JSONDecoder().decode([QualityTargetDTO].self, from: fixtureData("quality-targets.json"))
    #expect(targets.count == 2)
    #expect(targets[0].isDefault == true)

    let servers = try JSONDecoder().decode([MediaServerDTO].self, from: fixtureData("media-servers.json"))
    #expect(servers.count == 2)
    #expect(servers[0].unmatched?.show == 1)

    let playing = try JSONDecoder().decode([NowPlayingSessionDTO].self, from: fixtureData("now-playing.json"))
    #expect(playing.count == 1)
    #expect(playing[0].displayTitle == "Severance · S02E01")
    #expect(playing[0].progress > 0.35)

    let channels = try JSONDecoder().decode([NotificationChannelDTO].self, from: fixtureData("notifications.json"))
    #expect(channels.count == 1)
    #expect(channels[0].kind == "discord")
}
