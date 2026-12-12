import SwiftUI
import Muse360Core

struct HomeView: View {
    @Environment(AppState.self) private var appState
    @State private var selectedWork: LibraryEntry?

    var body: some View {
        NavigationStack {
            ZStack {
                MuseTheme.bgBase.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        headerBanner
                        kpiStrip

                        if let drop = appState.droppingToday, drop.total > 0 {
                            droppingTodayCard(drop)
                        }

                        if !appState.nowPlaying.isEmpty {
                            nowPlayingSection
                        }

                        if !appState.queue.isEmpty {
                            activeQueueSection
                        }

                        if !appState.movies.isEmpty {
                            posterRail(title: "Recently Added Movies", accent: MuseTheme.moviesCyan, items: Array(appState.movies.prefix(12)))
                        }

                        if !appState.tvShows.isEmpty {
                            posterRail(title: "Recently Added TV", accent: MuseTheme.tvIndigo, items: Array(appState.tvShows.prefix(12)))
                        }
                    }
                    .padding(16)
                }
                .refreshable {
                    await appState.refreshAll()
                }
            }
            .navigationTitle("muse 360")
            .sheet(item: $selectedWork) { item in
                WorkDetailSheet(entry: item)
            }
            .task {
                while !Task.isCancelled {
                    await appState.refreshNowPlaying()
                    try? await Task.sleep(for: .seconds(15))
                }
            }
        }
    }

    private var headerBanner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(appState.session?.serverName ?? "Muse 360")
                    .font(.headline)
                Text("Signed in as \(appState.session?.user.username ?? "user")")
                    .font(.caption)
                    .foregroundStyle(MuseTheme.textSecondary)
            }
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(appState.activeRoute == .lan ? MuseTheme.success : MuseTheme.moviesCyan)
                    .frame(width: 8, height: 8)
                Text(appState.activeRoute.rawValue.uppercased())
                    .font(.caption2.weight(.bold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(MuseTheme.elevated, in: Capsule())
        }
        .padding(14)
        .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(MuseTheme.stroke))
    }

    private var kpiStrip: some View {
        let pendingReqs = appState.requests.filter { $0.status == "pending" }.count
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            kpiCard(title: "Movies", value: "\(appState.totalMovies)", icon: "film", accent: MuseTheme.moviesCyan)
            kpiCard(title: "TV Shows", value: "\(appState.totalTVShows)", icon: "tv", accent: MuseTheme.tvIndigo)
            kpiCard(title: "Active Queue", value: "\(appState.queue.count)", icon: "arrow.down.circle", accent: MuseTheme.musicViolet)
            kpiCard(title: "Pending Requests", value: "\(pendingReqs)", icon: "sparkles", accent: MuseTheme.warning)
        }
    }

    private func kpiCard(title: String, value: String, icon: String, accent: Color) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(MuseTheme.textSecondary)
                Text(value)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
            }
            Spacer()
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(accent)
        }
        .padding(14)
        .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(MuseTheme.stroke))
    }

    private func droppingTodayCard(_ drop: DroppingTodayReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Dropping Today", systemImage: "flame.fill")
                    .font(.headline)
                    .foregroundStyle(MuseTheme.moviesCyan)
                Spacer()
                Text(drop.date)
                    .font(.caption)
                    .foregroundStyle(MuseTheme.textSecondary)
            }
            ForEach(drop.movies) { movie in
                HStack {
                    Text(movie.title).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(movie.releaseType.capitalized)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(MuseTheme.moviesCyan.opacity(0.18), in: Capsule())
                }
            }
            ForEach(drop.episodes) { ep in
                HStack {
                    Text("\(ep.showTitle) · S\(String(format: "%02d", ep.season))E\(String(format: "%02d", ep.episode))")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if ep.isSeasonPremiere {
                        Text("Premiere")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(MuseTheme.tvIndigo.opacity(0.24), in: Capsule())
                    }
                }
            }
        }
        .padding(14)
        .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(MuseTheme.moviesCyan.opacity(0.3)))
    }

    private var nowPlayingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Now Playing (\(appState.nowPlaying.count))", systemImage: "play.tv.fill")
                    .font(.headline)
                    .foregroundStyle(MuseTheme.tvIndigo)
                Spacer()
            }
            ForEach(appState.nowPlaying) { stream in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stream.displayTitle)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text("\(stream.name ?? "User") · \(stream.serverName) · \(stream.player ?? stream.serverKind)")
                                .font(.caption2)
                                .foregroundStyle(MuseTheme.textSecondary)
                        }
                        Spacer()
                        Button("Stop") {
                            Task { await appState.stopPlayback(stream) }
                        }
                        .buttonStyle(.bordered)
                        .tint(MuseTheme.danger)
                        .controlSize(.mini)
                    }
                    ProgressView(value: stream.progress)
                        .tint(MuseTheme.tvIndigo)
                }
                .padding(12)
                .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(MuseTheme.tvIndigo.opacity(0.3)))
            }
        }
    }

    private var activeQueueSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Live Downloads")
                .font(.headline)
            ForEach(appState.queue.prefix(3)) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Spacer()
                        Text("\(Int(item.progress * 100))%")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(MuseTheme.moviesCyan)
                    }
                    ProgressView(value: min(max(item.progress, 0), 1))
                        .tint(MuseTheme.moviesCyan)
                    if let verdict = item.verdict {
                        Text(verdict)
                            .font(.caption2)
                            .foregroundStyle(MuseTheme.textSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(12)
                .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(MuseTheme.stroke))
            }
        }
    }

    private func posterRail(title: String, accent: Color, items: [LibraryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Circle().fill(accent).frame(width: 8, height: 8)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items) { item in
                        Button {
                            selectedWork = item
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                PosterImageView(url: appState.posterURL(item.posterPath, width: 342), title: item.title)
                                    .frame(width: 112, height: 168)
                                Text(item.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                HStack(spacing: 4) {
                                    if let y = item.year {
                                        Text("\(y)").font(.caption2).foregroundStyle(MuseTheme.textSecondary)
                                    }
                                    if let res = item.resolution {
                                        Text(res)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(accent)
                                    }
                                }
                            }
                            .frame(width: 112, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
