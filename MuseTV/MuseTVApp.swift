import Muse360Core
import SwiftUI

@main
struct MuseTVApp: App {
    @State private var state = TVState()

    var body: some Scene {
        WindowGroup {
            Group {
                switch state.place {
                case .signIn: SignInView()
                case .opening: ZStack { MuseAmbientBackdrop(); MuseLogoMark(size: 160) }
                case .profiles: ProfilesView()
                case .home: MainView()
                }
            }
            .background(MuseTheme.bgBase.ignoresSafeArea())
            .environment(state)
            .environment(\.playback, state.client)
            .preferredColorScheme(.dark)
        }
    }
}

/// Who is signed in here, and which of the three places the app is in.
@MainActor
@Observable
final class TVState {
    enum Place { case signIn, opening, profiles, home }

    let client: PlaybackClient
    private(set) var place: Place
    private(set) var profiles: [HouseholdProfile] = []
    /// Goes up when what is on screen may be out of date: another profile, or something was played.
    private(set) var version = 0
    /// Why the person is back at signing in, when they did not ask to be.
    private(set) var notice: String?

    var device: DeviceIdentity {
        DeviceIdentity(clientDeviceId: client.clientDeviceId, name: UIDevice.current.name, platform: "tvos",
                       appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0")
    }

    init() {
        let store = KeychainSessionStore()
        client = PlaybackClient(connection: MuseConnection(store: store), clientDeviceId: DeviceIdentity.keptId())
        place = store.load() == nil ? .signIn : .opening
        if place == .opening { Task { await askWho() } }
    }

    func signedIn() async {
        notice = nil
        place = .opening
        await askWho()
    }

    /// Asks who is watching, in a household of more than one.
    func askWho() async {
        await loadProfiles()
        if place != .signIn { place = profiles.count > 1 ? .profiles : .home }
    }

    func loadProfiles() async {
        if let found = try? await client.profiles() { profiles = found }
        await checkSignIn()
    }

    func chose() {
        version += 1
        place = .home
    }

    func played() { version += 1 }

    func signOut() async {
        await client.connection.signOut()
        profiles = []
        place = .signIn
    }

    /// Back to signing in when the server has ended this device's sign-in.
    func checkSignIn() async {
        guard place != .signIn, await client.connection.currentSession() == nil else { return }
        notice = "This Apple TV was signed out. Sign in again to keep watching."
        place = .signIn
    }
}

struct MainView: View {
    var body: some View {
        TabView {
            Tab("Home", systemImage: "house") { HomeView() }
            Tab("Library", systemImage: "square.grid.2x2") { LibraryView() }
            Tab("Search", systemImage: "magnifyingglass") { SearchView() }
            Tab("You", systemImage: "person") { YouView() }
        }
    }
}

/// Loading, and what to do when it did not work.
struct Waiting: View {
    let problem: String?
    let again: () -> Void

    var body: some View {
        Group {
            if let problem {
                VStack(spacing: 32) {
                    Text(problem).multilineTextAlignment(.center).frame(maxWidth: 900)
                    Button("Try again", action: again)
                }
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
