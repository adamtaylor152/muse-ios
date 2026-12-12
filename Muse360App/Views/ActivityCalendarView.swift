import SwiftUI
import Muse360Core

struct ActivityCalendarView: View {
    @Environment(AppState.self) private var appState
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            ZStack {
                MuseAmbientBackdrop(intensity: 0.8)
                VStack(spacing: 12) {
                    Picker("Activity View", selection: $tab) {
                        Text("Queue (\(appState.queue.count))").tag(0)
                        Text("Calendar").tag(1)
                        Text("Radar").tag(2)
                        Text("Issues (\(appState.issues.filter { $0.status == "open" }.count))").tag(3)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)

                    switch tab {
                    case 0: queueList
                    case 1: calendarList
                    case 2: releaseRadarList
                    default: issuesList
                    }
                }
            }
            .navigationTitle("Activity")
        }
    }

    private var queueList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if appState.queue.isEmpty {
                    ContentUnavailableView("Queue Clear", systemImage: "checkmark.circle", description: Text("No active downloads right now."))
                }
                ForEach(appState.queue) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(item.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(MuseTheme.textPrimary)
                            Spacer()
                            Text("\(Int(item.progress * 100))%")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(MuseTheme.moviesCyan)
                        }
                        if let rel = item.release {
                            Text(rel)
                                .font(.caption2)
                                .foregroundStyle(MuseTheme.textSecondary)
                                .lineLimit(2)
                        }
                        ProgressView(value: min(max(item.progress, 0), 1))
                            .tint(item.status == "failed" ? MuseTheme.danger : MuseTheme.moviesCyan)
                        HStack {
                            Text(item.client ?? item.status.capitalized)
                                .font(.caption2)
                                .foregroundStyle(MuseTheme.textSecondary)
                            Spacer()
                            Button("Retry") {
                                Task { await appState.retryQueueItem(item) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)

                            Button("Remove") {
                                Task { await appState.removeQueueItem(item) }
                            }
                            .buttonStyle(.bordered)
                            .tint(MuseTheme.danger)
                            .controlSize(.mini)
                        }
                    }
                    .padding(14)
                    .museCard(cornerRadius: 16)
                }
            }
            .padding(16)
        }
        .refreshable {
            await appState.refreshAll()
        }
    }

    private var calendarList: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if appState.calendar.isEmpty {
                    ContentUnavailableView("No Upcoming Releases", systemImage: "calendar", description: Text("Monitored movies and TV episodes airing soon appear here."))
                }
                ForEach(appState.calendar) { entry in
                    HStack(spacing: 12) {
                        PosterImageView(url: appState.posterURL(entry.posterPath, width: 342), title: entry.seriesTitle)
                            .frame(width: 48, height: 72)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.seriesTitle)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(MuseTheme.textPrimary)
                            HStack(spacing: 6) {
                                if let code = entry.episodeCode {
                                    Text(code)
                                        .font(.caption2.monospacedDigit().weight(.bold))
                                        .foregroundStyle(MuseTheme.tvIndigo)
                                } else {
                                    Text(entry.kind.capitalized)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(MuseTheme.moviesCyan)
                                }
                                if let epTitle = entry.title, !epTitle.isEmpty {
                                    Text(epTitle)
                                        .font(.caption)
                                        .foregroundStyle(MuseTheme.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            Text(entry.airDate ?? "TBA")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(MuseTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: entry.hasFile ? "checkmark.circle.fill" : (entry.downloading ? "arrow.down.circle.fill" : "clock"))
                            .foregroundStyle(entry.hasFile ? MuseTheme.success : (entry.downloading ? MuseTheme.moviesCyan : MuseTheme.textSecondary))
                    }
                    .padding(12)
                    .museCard(cornerRadius: 16)
                }
            }
            .padding(16)
        }
        .refreshable {
            await appState.refreshAll()
        }
    }

    private var releaseRadarList: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if appState.releaseRadar.isEmpty {
                    ContentUnavailableView("Release Radar Empty", systemImage: "dot.radiowaves.left.and.right", description: Text("Upcoming Theatrical, Digital, and Physical movie drops appear here."))
                }
                ForEach(appState.releaseRadar) { entry in
                    HStack(spacing: 12) {
                        PosterImageView(url: appState.posterURL(entry.posterPath, width: 342), title: entry.title)
                            .frame(width: 52, height: 78)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entry.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(MuseTheme.textPrimary)
                            HStack(spacing: 6) {
                                Text(entry.nextKind.capitalized)
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(MuseTheme.moviesCyan.opacity(0.2), in: Capsule())
                                    .foregroundStyle(MuseTheme.moviesCyan)
                                Text(entry.nextDate)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(MuseTheme.textSecondary)
                            }
                            HStack(spacing: 10) {
                                if let t = entry.theatrical {
                                    Label(t, systemImage: "film")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(MuseTheme.textSecondary)
                                }
                                if let d = entry.digital {
                                    Label(d, systemImage: "icloud.and.arrow.down")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(MuseTheme.moviesCyan)
                                }
                                if let p = entry.physical {
                                    Label(p, systemImage: "opticaldisc")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(MuseTheme.tvIndigo)
                                }
                            }
                            .labelStyle(.titleAndIcon)
                            .lineLimit(1)
                        }
                        Spacer()
                        Text(entry.daysUntil <= 0 ? "Out" : "in \(entry.daysUntil)d")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(entry.hasFile ? MuseTheme.success : MuseTheme.warning)
                    }
                    .padding(12)
                    .museCard(cornerRadius: 16)
                }
            }
            .padding(16)
        }
        .refreshable {
            await appState.refreshAll()
        }
    }

    private var issuesList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if appState.issues.isEmpty {
                    ContentUnavailableView("No Media Issues", systemImage: "checkmark.shield", description: Text("Reported playback, audio, or subtitle problems appear here."))
                }
                ForEach(appState.issues) { issue in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(issue.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(MuseTheme.textPrimary)
                            Spacer()
                            Text(issue.kind.uppercased())
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(MuseTheme.warning.opacity(0.22), in: Capsule())
                                .foregroundStyle(MuseTheme.warning)
                        }
                        Text(issue.message)
                            .font(.caption)
                            .foregroundStyle(MuseTheme.textSecondary)
                        HStack(spacing: 8) {
                            Text("\(issue.status.capitalized) · \(issue.username ?? "member")")
                                .font(.caption2)
                                .foregroundStyle(MuseTheme.textSecondary)
                            Spacer()
                            if issue.status == "open" {
                                Button("Replace") {
                                    Task { await appState.replaceIssue(issue) }
                                }
                                .buttonStyle(.bordered)
                                .tint(MuseTheme.moviesCyan)
                                .controlSize(.mini)

                                Button("Resolve") {
                                    Task { await appState.resolveIssue(issue) }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(MuseTheme.success)
                                .controlSize(.mini)
                            }
                        }
                    }
                    .padding(14)
                    .museCard(cornerRadius: 16)
                }
            }
            .padding(16)
        }
        .refreshable {
            await appState.refreshAll()
        }
    }
}
