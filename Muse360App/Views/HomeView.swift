import SwiftUI
import Muse360Core

struct HomeView: View {
    @Environment(AppState.self) private var appState
    @State private var selectedWork: LibraryEntry?

    var body: some View {
        NavigationStack {
            ZStack {
                MuseAmbientBackdrop()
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
                            posterRail(title: "Recently Added Movies", icon: "film", accent: MuseTheme.moviesCyan, items: Array(appState.movies.prefix(12)))
                        }

                        if !appState.tvShows.isEmpty {
                            posterRail(title: "Recently Added TV", icon: "tv", accent: MuseTheme.tvIndigo, items: Array(appState.tvShows.prefix(12)))
                        }
                    }
                    .padding(16)
                }
                .refreshable {
                    await appState.refreshAll()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(appState.activeRoute == .lan ? MuseTheme.success : MuseTheme.moviesCyan)
                            .frame(width: 7, height: 7)
                        Text(appState.activeRoute.rawValue.uppercased())
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(MuseTheme.textPrimary)
                    }
                    .padding(.horizontal, 4)
                }
            }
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
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Muse360Lockup(markSize: 32, fontSize: 22)
                Spacer()
                Button {
                    Task { await appState.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(MuseTheme.moviesCyan)
                        .frame(width: 34, height: 34)
                        .background(MuseTheme.elevated, in: Circle())
                        .overlay(Circle().stroke(MuseTheme.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Refresh Server Data")
            }

            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(MuseTheme.moviesCyan.opacity(0.14))
                        .frame(width: 38, height: 38)
                    Image(systemName: "server.rack")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(MuseTheme.moviesCyan)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(appState.session?.serverName ?? "Muse 360")
                        .font(.headline)
                        .foregroundStyle(MuseTheme.textPrimary)
                    Text("Signed in as \(appState.session?.user.username ?? "user")")
                        .font(.caption)
                        .foregroundStyle(MuseTheme.textSecondary)
                }
                Spacer()
            }
            .padding(14)
            .museCard(cornerRadius: 18)
        }
    }

    private var kpiStrip: some View {
        let pendingReqs = appState.requests.filter { $0.status == "pending" }.count
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            kpiCard(title: "Movies", value: "\(appState.totalMovies)", icon: "film", accent: MuseTheme.moviesCyan)
            kpiCard(title: "TV Shows", value: "\(appState.totalTVShows)", icon: "tv", accent: MuseTheme.tvIndigo)
            kpiCard(title: "Active Queue", value: "\(appState.queue.count)", icon: "arrow.down.circle", accent: MuseTheme.musicViolet)
            kpiCard(title: "Requests", value: "\(pendingReqs)", icon: "sparkles", accent: MuseTheme.warning)
        }
    }

    private func kpiCard(title: String, value: String, icon: String, accent: Color) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(MuseTheme.textSecondary)
                    .lineLimit(1)
                Text(value)
                    .font(.title2.monospacedDigit().weight(.bold))
                    .foregroundStyle(MuseTheme.textPrimary)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 4)
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(accent.opacity(0.16))
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(accent)
            }
        }
        .padding(14)
        .museCard(cornerRadius: 16)
    }

    private func droppingTodayCard(_ drop: DroppingTodayReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Dropping Today", systemImage: "flame.fill")
                    .font(.headline)
                    .foregroundStyle(MuseTheme.moviesCyan)
                Spacer()
                Text(drop.date)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(MuseTheme.textSecondary)
            }
            ForEach(drop.movies) { movie in
                HStack {
                    Text(movie.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(MuseTheme.textPrimary)
                    Spacer()
                    Text(movie.releaseType.capitalized)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(MuseTheme.moviesCyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(MuseTheme.moviesCyan.opacity(0.18), in: Capsule())
                }
            }
            ForEach(drop.episodes) { ep in
                HStack {
                    Text("\(ep.showTitle) · S\(String(format: "%02d", ep.season))E\(String(format: "%02d", ep.episode))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(MuseTheme.textPrimary)
                    Spacer()
                    if ep.isSeasonPremiere {
                        Text("Premiere")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(MuseTheme.tvIndigo)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(MuseTheme.tvIndigo.opacity(0.24), in: Capsule())
                    }
                }
            }
        }
        .padding(14)
        .museCard(cornerRadius: 16, accent: MuseTheme.moviesCyan)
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
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stream.displayTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(MuseTheme.textPrimary)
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
                .museCard(cornerRadius: 14, accent: MuseTheme.tvIndigo)
            }
        }
    }

    private var activeQueueSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Live Downloads", systemImage: "arrow.down.circle.fill")
                .font(.headline)
                .foregroundStyle(MuseTheme.textPrimary)
            ForEach(appState.queue.prefix(3)) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(MuseTheme.textPrimary)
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
                .museCard(cornerRadius: 14)
            }
        }
    }

    private func posterRail(title: String, icon: String, accent: Color, items: [LibraryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(MuseTheme.textPrimary)
                Spacer()
                Text("\(items.count)")
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(accent.opacity(0.16), in: Capsule())
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items) { item in
                        Button {
                            selectedWork = item
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .bottomLeading) {
                                    PosterImageView(url: appState.posterURL(item.posterPath, width: 342), title: item.title)
                                        .frame(width: 114, height: 171)
                                    if let res = item.resolution {
                                        Text(res)
                                            .font(.system(size: 9, weight: .heavy))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(.black.opacity(0.76), in: Capsule())
                                            .overlay(Capsule().stroke(accent.opacity(0.6), lineWidth: 0.75))
                                            .padding(6)
                                    }
                                }
                                Text(item.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(MuseTheme.textPrimary)
                                    .lineLimit(1)
                                if let y = item.year {
                                    Text(String(y))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(MuseTheme.textSecondary)
                                }
                            }
                            .frame(width: 114, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
