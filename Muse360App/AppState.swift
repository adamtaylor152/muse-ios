import Foundation
import Observation
import UIKit
import Muse360Core

@MainActor
@Observable
final class AppState {
    private let snapshotStore = OfflineSnapshotStore()
    let connection: MuseConnection
    let api: Muse360APIClient

    private var device: DeviceIdentity {
        DeviceIdentity(
            clientDeviceId: DeviceIdentity.keptId(),
            name: UIDevice.current.name,
            platform: UIDevice.current.userInterfaceIdiom == .pad ? "ipados" : "ios",
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        )
    }

    var session: StoredServerSession?
    var activeRoute: ConnectionRoute = .direct
    var isLoading = false
    var toastMessage: String?

    // Home & Library
    var movies: [LibraryEntry] = []
    var tvShows: [LibraryEntry] = []
    var totalMovies: Int = 0
    var totalTVShows: Int = 0
    var droppingToday: DroppingTodayReport?

    // Discover & Requests
    var trending: [TmdbSearchResult] = []
    var searchResults: [TmdbSearchResult] = []
    var requests: [MediaRequestDTO] = []

    // Activity, Release Radar, Issues & System
    var queue: [QueueItemDTO] = []
    var calendar: [CalendarEntryDTO] = []
    var releaseRadar: [ReleaseRadarEntryDTO] = []
    var issues: [MediaIssueDTO] = []
    var smartCollections: [SmartCollectionDTO] = []
    var qualityTargets: [QualityTargetDTO] = []
    var mediaServers: [MediaServerDTO] = []
    var nowPlaying: [NowPlayingSessionDTO] = []
    var notificationChannels: [NotificationChannelDTO] = []
    var systemStatus: SystemStatusResponse?

    // Deep link pairing prefill
    var pendingPairingServer: String?
    var pendingPairingCode: String?

    var isSignedIn: Bool { session != nil }

    init() {
        let store = KeychainSessionStore()
        let connection = MuseConnection(store: store)
        self.connection = connection
        self.api = Muse360APIClient(connection: connection)
        self.session = store.load()
        if let cached = snapshotStore.load() {
            self.totalMovies = cached.totalMovies
            self.totalTVShows = cached.totalTVShows
            self.movies = cached.movies
            self.tvShows = cached.tvShows
            self.queue = cached.queue
            self.calendar = cached.calendar
            self.releaseRadar = cached.releaseRadar
            self.requests = cached.requests
            self.issues = cached.issues
            self.droppingToday = cached.droppingToday
        }
    }

    var imageCdn: MobileImageCdnConfig? {
        session?.imageCdn
    }

    func posterURL(_ path: String?, width: Int = 500) -> URL? {
        Muse360APIClient.resolvePosterURL(posterPath: path, width: width, imageCdn: imageCdn)
    }

    func handleIncomingURL(_ url: URL) {
        guard let parsed = PairingURIParser.parse(url.absoluteString) else { return }
        // A link from anywhere can open the app. It must not swap the server under someone who is signed in.
        guard !isSignedIn else { return showToast("You are already signed in. Sign out first to pair with another server.") }
        pendingPairingServer = parsed.serverUrl
        pendingPairingCode = parsed.code
        Task {
            await redeemPairing(serverUrl: parsed.serverUrl, code: parsed.code, pin: parsed.pin)
        }
    }

    func signIn(serverUrl: String, username: String, password: String) async {
        isLoading = true
        defer { isLoading = false }
        do {
            session = try await connection.signIn(serverUrl: serverUrl, username: username, password: password, device: device)
            await refreshAll()
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func redeemPairing(serverUrl: String, code: String, pin: String? = nil) async {
        isLoading = true
        defer { isLoading = false }
        do {
            session = try await connection.redeemPairingCode(serverUrl: serverUrl, code: code, pin: pin, device: device)
            pendingPairingServer = nil
            pendingPairingCode = nil
            await refreshAll()
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func signOut() async {
        await api.signOut()
        snapshotStore.clear()
        session = nil
        movies = []
        tvShows = []
        queue = []
        calendar = []
        releaseRadar = []
        requests = []
        issues = []
        droppingToday = nil
        systemStatus = nil
    }

    func refreshAll() async {
        guard isSignedIn else { return }
        isLoading = true
        defer { isLoading = false }

        async let moviePageTask = try? api.fetchLibraryPage(type: "movie", limit: 80)
        async let tvPageTask = try? api.fetchLibraryPage(type: "tv", limit: 80)
        async let queueTask = try? api.fetchQueue()
        async let calendarTask = try? api.fetchCalendar()
        async let radarTask = try? api.fetchReleaseRadar()
        async let requestsTask = try? api.fetchRequests()
        async let issuesTask = try? api.fetchIssues()
        async let droppingTask = try? api.fetchDroppingToday()
        async let trendingTask = try? api.fetchTrending()
        async let collectionsTask = try? api.fetchSmartCollections()
        async let targetsTask = try? api.fetchQualityTargets()
        async let serversTask = try? api.fetchMediaServers()
        async let nowPlayingTask = try? api.fetchNowPlaying()
        async let notifTask = try? api.fetchNotifications()
        async let statusTask = try? api.fetchSystemStatus()

        if let mp = await moviePageTask {
            movies = mp.items
            totalMovies = mp.total
        }
        if let tp = await tvPageTask {
            tvShows = tp.items
            totalTVShows = tp.total
        }
        if let q = await queueTask { queue = q }
        if let c = await calendarTask { calendar = c }
        if let rr = await radarTask { releaseRadar = rr }
        if let r = await requestsTask { requests = r }
        if let iss = await issuesTask { issues = iss }
        if let drop = await droppingTask { droppingToday = drop }
        if let t = await trendingTask { trending = t }
        if let cols = await collectionsTask { smartCollections = cols }
        if let tgts = await targetsTask { qualityTargets = tgts }
        if let srvs = await serversTask { mediaServers = srvs }
        if let np = await nowPlayingTask { nowPlaying = np }
        if let nc = await notifTask { notificationChannels = nc }
        systemStatus = await statusTask
        activeRoute = await api.currentRoute()
        // The person signed out here while this was loading.
        guard session != nil else { return }
        // Signed out on the Devices page, or by the server: back to signing in, not an app full of old answers.
        guard await connection.currentSession() != nil else {
            await signOut()
            showToast("This device was signed out. Sign in again.")
            return
        }

        snapshotStore.save(AppOfflineSnapshot(
            serverName: session?.serverName ?? "Muse 360",
            totalMovies: totalMovies,
            totalTVShows: totalTVShows,
            movies: Array(movies.prefix(40)),
            tvShows: Array(tvShows.prefix(40)),
            queue: queue,
            calendar: calendar,
            releaseRadar: releaseRadar,
            requests: requests,
            issues: issues,
            droppingToday: droppingToday
        ))

        Muse360WidgetBridge.save(Muse360WidgetSummary(
            serverName: session?.serverName ?? "Muse 360",
            activeDownloads: queue.count,
            topDownloadTitle: queue.first?.title,
            topDownloadProgress: queue.first?.progress ?? 0,
            droppingTodayCount: droppingToday?.total ?? 0,
            pendingRequests: requests.filter { $0.status == "pending" }.count,
            updatedAt: Date()
        ))
    }

    func grabRelease(workId: String, decision: WorkReleaseDecisionDTO) async {
        do {
            try await api.grabRelease(workId: workId, decision: decision)
            showToast("Grabbed release for download")
            queue = (try? await api.fetchQueue()) ?? queue
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func blocklistRelease(workId: String, decision: WorkReleaseDecisionDTO) async {
        do {
            try await api.blocklistRelease(
                workId: workId,
                title: decision.release.title,
                guid: decision.release.guid,
                reason: "Blocklisted from Muse 360 iOS"
            )
            showToast("Blocklisted release")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func reportIssue(workId: String, kind: String, message: String) async {
        do {
            try await api.createIssue(workId: workId, kind: kind, message: message)
            showToast("Reported issue")
            issues = (try? await api.fetchIssues()) ?? issues
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func resolveIssue(_ issue: MediaIssueDTO) async {
        do {
            try await api.resolveIssue(id: issue.id)
            showToast("Resolved issue for \(issue.title)")
            issues = (try? await api.fetchIssues()) ?? issues
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func replaceIssue(_ issue: MediaIssueDTO) async {
        do {
            try await api.replaceIssue(id: issue.id)
            showToast("Blocklisted & searching replacement for \(issue.title)")
            issues = (try? await api.fetchIssues()) ?? issues
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func searchDiscover(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        do {
            searchResults = try await api.searchTmdb(query: trimmed)
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func addTitle(type: String, tmdbId: Int, title: String) async {
        do {
            try await api.addToLibrary(type: type, tmdbId: tmdbId)
            showToast("Added \(title) to library")
            await refreshAll()
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func requestTitle(type: String, tmdbId: Int, title: String, is4k: Bool = false) async {
        do {
            try await api.createRequest(type: type, tmdbId: tmdbId, is4k: is4k)
            showToast("Requested \(title)")
            requests = (try? await api.fetchRequests()) ?? requests
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func approveRequest(_ req: MediaRequestDTO) async {
        do {
            try await api.approveRequest(id: req.id)
            showToast("Approved \(req.title)")
            requests = (try? await api.fetchRequests()) ?? requests
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func declineRequest(_ req: MediaRequestDTO) async {
        do {
            try await api.declineRequest(id: req.id)
            showToast("Declined \(req.title)")
            requests = (try? await api.fetchRequests()) ?? requests
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func voteRequest(_ req: MediaRequestDTO) async {
        do {
            try await api.voteRequest(id: req.id)
            requests = (try? await api.fetchRequests()) ?? requests
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func retryQueueItem(_ item: QueueItemDTO) async {
        do {
            try await api.retryQueueItem(id: item.id)
            showToast("Retrying \(item.title)")
            queue = (try? await api.fetchQueue()) ?? queue
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func removeQueueItem(_ item: QueueItemDTO) async {
        do {
            try await api.deleteQueueItem(id: item.id)
            showToast("Removed \(item.title)")
            queue = (try? await api.fetchQueue()) ?? queue
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func triggerTask(_ task: BackgroundTaskStatusDTO) async {
        do {
            try await api.triggerBackgroundTask(kind: task.kind)
            showToast("Queued \(task.label)")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func syncSmartCollections() async {
        do {
            try await api.syncSmartCollections()
            showToast("Smart Collections sync queued")
            smartCollections = (try? await api.fetchSmartCollections()) ?? smartCollections
        } catch {
            showToast(error.localizedDescription)
        }
    }

    @discardableResult
    func updateWorkTarget(workId: String, targetId: String?) async -> Bool {
        do {
            try await api.updateWorkTarget(workId: workId, targetId: targetId)
            showToast("Updated quality target")
            await refreshAll()
            return true
        } catch {
            showToast(error.localizedDescription)
            return false
        }
    }

    func refreshNowPlaying() async {
        guard isSignedIn else { return }
        if let streams = try? await api.fetchNowPlaying() {
            nowPlaying = streams
        }
    }

    func syncMediaServers() async {
        do {
            try await api.syncMediaServers()
            showToast("Media server sync started")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func stopPlayback(_ session: NowPlayingSessionDTO) async {
        do {
            try await api.stopPlaybackSession(serverId: session.serverId, sessionId: session.id, reason: "Stopped from Muse 360 iOS")
            showToast("Stopped stream for \(session.name ?? session.displayTitle)")
            nowPlaying = (try? await api.fetchNowPlaying()) ?? nowPlaying
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if toastMessage == message {
                toastMessage = nil
            }
        }
    }
}
