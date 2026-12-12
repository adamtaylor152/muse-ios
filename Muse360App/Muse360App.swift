import SwiftUI
import Muse360Core

@main
struct Muse360App: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            Group {
                if appState.isSignedIn {
                    RootTabView()
                } else {
                    OnboardingView()
                }
            }
            .environment(appState)
            .preferredColorScheme(.dark)
            .tint(MuseTheme.moviesCyan)
            .onOpenURL { url in
                appState.handleIncomingURL(url)
            }
        }
    }
}
