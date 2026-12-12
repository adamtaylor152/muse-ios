import SwiftUI

enum MuseSection: String, CaseIterable, Identifiable {
    case home = "Home"
    case library = "Library"
    case discover = "Discover"
    case activity = "Activity"
    case system = "System"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: "house.fill"
        case .library: "film.stack"
        case .discover: "sparkles"
        case .activity: "arrow.down.circle"
        case .system: "server.rack"
        }
    }
}

struct RootTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selectedSection: MuseSection = .home

    var body: some View {
        ZStack(alignment: .top) {
            if sizeClass == .regular {
                // iPadOS adaptive multi-column obsidian sidebar layout
                NavigationSplitView {
                    List(selection: Binding(
                        get: { Optional(selectedSection) },
                        set: { if let v = $0 { selectedSection = v } }
                    )) {
                        Section {
                            ForEach(MuseSection.allCases) { section in
                                Label(section.rawValue, systemImage: section.icon)
                                    .font(.body.weight(selectedSection == section ? .semibold : .regular))
                                    .badge(section == .activity ? appState.queue.count : 0)
                                    .tag(section)
                                    .listRowBackground(
                                        selectedSection == section
                                            ? MuseTheme.tvIndigo.opacity(0.22)
                                            : Color.clear
                                    )
                            }
                        } header: {
                            Muse360Lockup(markSize: 28, fontSize: 19)
                                .textCase(nil)
                                .padding(.bottom, 10)
                        }
                    }
                    .listStyle(.sidebar)
                    .scrollContentBackground(.hidden)
                    .background(MuseTheme.surface.ignoresSafeArea())
                    .navigationBarTitleDisplayMode(.inline)
                } detail: {
                    sectionView(selectedSection)
                }
                .tint(MuseTheme.moviesCyan)
            } else {
                TabView(selection: $selectedSection) {
                    HomeView()
                        .tag(MuseSection.home)
                        .tabItem { Label("Home", systemImage: "house.fill") }

                    LibraryView()
                        .tag(MuseSection.library)
                        .tabItem { Label("Library", systemImage: "film.stack") }

                    DiscoverRequestsView()
                        .tag(MuseSection.discover)
                        .tabItem { Label("Discover", systemImage: "sparkles") }

                    ActivityCalendarView()
                        .tag(MuseSection.activity)
                        .tabItem { Label("Activity", systemImage: "arrow.down.circle") }
                        .badge(appState.queue.count)

                    SystemHealthView()
                        .tag(MuseSection.system)
                        .tabItem { Label("System", systemImage: "server.rack") }
                }
                .tint(MuseTheme.moviesCyan)
            }

            if let toast = appState.toastMessage {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(MuseTheme.moviesCyan)
                    Text(toast)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(MuseTheme.elevated, in: Capsule())
                .overlay(Capsule().stroke(MuseTheme.moviesCyan.opacity(0.6), lineWidth: 1))
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task {
            await appState.refreshAll()
        }
    }

    @ViewBuilder
    private func sectionView(_ section: MuseSection) -> some View {
        switch section {
        case .home: HomeView()
        case .library: LibraryView()
        case .discover: DiscoverRequestsView()
        case .activity: ActivityCalendarView()
        case .system: SystemHealthView()
        }
    }
}
