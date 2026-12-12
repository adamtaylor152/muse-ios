import SwiftUI

struct RootTabView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        ZStack(alignment: .top) {
            TabView {
                HomeView()
                    .tabItem { Label("Home", systemImage: "house.fill") }

                LibraryView()
                    .tabItem { Label("Library", systemImage: "film.stack") }

                DiscoverRequestsView()
                    .tabItem { Label("Discover", systemImage: "sparkles") }

                ActivityCalendarView()
                    .tabItem { Label("Activity", systemImage: "arrow.down.circle") }
                    .badge(appState.queue.count)

                SystemHealthView()
                    .tabItem { Label("System", systemImage: "server.rack") }
            }

            if let toast = appState.toastMessage {
                Text(toast)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(MuseTheme.elevated, in: Capsule())
                    .overlay(Capsule().stroke(MuseTheme.moviesCyan.opacity(0.6), lineWidth: 1))
                    .shadow(radius: 12)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task {
            await appState.refreshAll()
        }
    }
}
