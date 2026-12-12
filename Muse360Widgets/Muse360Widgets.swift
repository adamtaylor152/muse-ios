import WidgetKit
import SwiftUI
#if canImport(ActivityKit)
import ActivityKit
#endif

struct Muse360StatusEntry: TimelineEntry {
    let date: Date
    let summary: Muse360WidgetSummary
}

struct Muse360StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> Muse360StatusEntry {
        Muse360StatusEntry(date: Date(), summary: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (Muse360StatusEntry) -> Void) {
        completion(Muse360StatusEntry(date: Date(), summary: Muse360WidgetBridge.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Muse360StatusEntry>) -> Void) {
        let entry = Muse360StatusEntry(date: Date(), summary: Muse360WidgetBridge.load())
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct Muse360StatusWidgetView: View {
    let entry: Muse360StatusEntry
    private let cyan = Color(red: 100 / 255, green: 210 / 255, blue: 255 / 255)
    private let indigo = Color(red: 125 / 255, green: 122 / 255, blue: 255 / 255)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                HStack(spacing: 2) {
                    Text("muse")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                    Text("360")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(LinearGradient(colors: [cyan, indigo], startPoint: .leading, endPoint: .trailing))
                }
                Spacer()
                Text(entry.summary.serverName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let title = entry.summary.topDownloadTitle, entry.summary.activeDownloads > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    ProgressView(value: min(max(entry.summary.topDownloadProgress, 0), 1))
                        .tint(cyan)
                }
            } else {
                Text("Queue Clear")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
            }

            Spacer(minLength: 0)

            HStack(spacing: 12) {
                Label("\(entry.summary.droppingTodayCount) drops", systemImage: "flame.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(cyan)
                Label("\(entry.summary.pendingRequests) reqs", systemImage: "sparkles")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(indigo)
            }
        }
        .padding(4)
        .containerBackground(for: .widget) {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 17 / 255, green: 17 / 255, blue: 28 / 255), Color(red: 7 / 255, green: 7 / 255, blue: 13 / 255)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [cyan.opacity(0.16), .clear],
                    center: .topLeading,
                    startRadius: 4,
                    endRadius: 120
                )
            }
        }
    }
}

struct Muse360StatusWidget: Widget {
    let kind = "Muse360StatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Muse360StatusProvider()) { entry in
            Muse360StatusWidgetView(entry: entry)
        }
        .configurationDisplayName("Muse 360 Status")
        .description("Live downloads, Dropping Today alerts, and pending household requests.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

#if canImport(ActivityKit)
struct Muse360DownloadLiveActivity: Widget {
    private let cyan = Color(red: 100 / 255, green: 210 / 255, blue: 255 / 255)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DownloadActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(context.attributes.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(Int(context.state.progress * 100))%")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(cyan)
                }
                ProgressView(value: min(max(context.state.progress, 0), 1))
                    .tint(cyan)
                Text("\(context.attributes.clientName) · \(context.state.statusText)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .activityBackgroundTint(Color(red: 12 / 255, green: 12 / 255, blue: 20 / 255))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.attributes.title)
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(Int(context.state.progress * 100))%")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(cyan)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(value: min(max(context.state.progress, 0), 1))
                        .tint(cyan)
                }
            } compactLeading: {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(cyan)
            } compactTrailing: {
                Text("\(Int(context.state.progress * 100))%")
                    .font(.caption2.monospacedDigit().weight(.bold))
            } minimal: {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(cyan)
            }
        }
    }
}
#endif

@main
struct Muse360WidgetsBundle: WidgetBundle {
    var body: some Widget {
        Muse360StatusWidget()
        #if canImport(ActivityKit)
        Muse360DownloadLiveActivity()
        #endif
    }
}
