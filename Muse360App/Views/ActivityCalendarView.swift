import SwiftUI
import Muse360Core

struct ActivityCalendarView: View {
    @Environment(AppState.self) private var appState
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            ZStack {
                MuseTheme.bgBase.ignoresSafeArea()
                VStack(spacing: 12) {
                    Picker("Activity View", selection: $tab) {
                        Text("Queue (\(appState.queue.count))").tag(0)
                        Text("Calendar (\(appState.calendar.count))").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)

                    if tab == 0 {
                        queueList
                    } else {
                        calendarList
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
                            Text(item.title).font(.subheadline.weight(.bold))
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
                    .padding(12)
                    .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(MuseTheme.stroke))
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
                                .font(.caption2)
                                .foregroundStyle(MuseTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: entry.hasFile ? "checkmark.circle.fill" : (entry.downloading ? "arrow.down.circle.fill" : "clock"))
                            .foregroundStyle(entry.hasFile ? MuseTheme.success : (entry.downloading ? MuseTheme.moviesCyan : MuseTheme.textSecondary))
                    }
                    .padding(12)
                    .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(MuseTheme.stroke))
                }
            }
            .padding(16)
        }
        .refreshable {
            await appState.refreshAll()
        }
    }
}
