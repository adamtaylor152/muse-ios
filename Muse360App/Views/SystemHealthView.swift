import SwiftUI
import Muse360Core

struct SystemHealthView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        NavigationStack {
            ZStack {
                MuseTheme.bgBase.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let status = appState.systemStatus {
                            runtimeCard(status.runtime)
                        }
                        if !appState.mediaServers.isEmpty {
                            mediaServersCard
                        }
                        if let status = appState.systemStatus {
                            disksCard(status.disks)
                            integrationsCard(indexers: status.indexers, clients: status.clients)
                        }
                        if !appState.notificationChannels.isEmpty {
                            notificationsCard
                        }
                        if let status = appState.systemStatus {
                            tasksCard(status.tasks)
                        } else if appState.mediaServers.isEmpty && appState.notificationChannels.isEmpty {
                            ContentUnavailableView(
                                "System Telemetry Unavailable",
                                systemImage: "server.rack",
                                description: Text("Admin privileges are required to inspect disk runway, indexers, and background tasks.")
                            )
                        }

                        Button(role: .destructive) {
                            Task { await appState.signOut() }
                        } label: {
                            HStack {
                                Spacer()
                                Label("Sign Out of \(appState.session?.serverName ?? "Server")", systemImage: "rectangle.portrait.and.arrow.right")
                                    .font(.headline)
                                Spacer()
                            }
                            .padding(.vertical, 14)
                            .background(MuseTheme.danger.opacity(0.18), in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(MuseTheme.danger)
                        }
                    }
                    .padding(16)
                }
                .refreshable {
                    await appState.refreshAll()
                }
            }
            .navigationTitle("System")
        }
    }

    private func runtimeCard(_ rt: SystemRuntimeDTO) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Server Runtime").font(.headline)
            LabeledContent("Muse 360 Version", value: "v\(rt.museVersion)")
            LabeledContent("Node Runtime", value: "\(rt.nodeVersion) (\(rt.platform))")
            LabeledContent("Uptime", value: "\(rt.uptimeSeconds / 3600)h \((rt.uptimeSeconds % 3600) / 60)m")
            LabeledContent("Memory RSS", value: MuseTheme.formatBytes(rt.memoryRssBytes))
            LabeledContent("FFprobe", value: rt.ffprobeAvailable ? "Available" : "Missing")
        }
        .font(.subheadline)
        .padding(14)
        .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(MuseTheme.stroke))
    }

    private var mediaServersCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Media Servers").font(.headline)
                Spacer()
                Button("Sync All") {
                    Task { await appState.syncMediaServers() }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            ForEach(appState.mediaServers) { srv in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(srv.name).font(.subheadline.weight(.semibold))
                        Text(srv.kind.capitalized).font(.caption2).foregroundStyle(MuseTheme.textSecondary)
                    }
                    Spacer()
                    let unmatched = (srv.unmatched?.movie ?? 0) + (srv.unmatched?.show ?? 0)
                    Text(unmatched == 0 ? "Matched" : "\(unmatched) unmatched")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(unmatched == 0 ? MuseTheme.success : MuseTheme.warning)
                }
            }
        }
        .padding(14)
        .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(MuseTheme.stroke))
    }

    private var notificationsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Notification Channels").font(.headline)
            ForEach(appState.notificationChannels) { ch in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ch.name).font(.subheadline.weight(.semibold))
                        Text("\(ch.kind.capitalized) · \(ch.eventTypes.count) events")
                            .font(.caption2)
                            .foregroundStyle(MuseTheme.textSecondary)
                    }
                    Spacer()
                    Text(ch.enabled ? "Active" : "Paused")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ch.enabled ? MuseTheme.success : MuseTheme.textSecondary)
                }
            }
        }
        .padding(14)
        .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(MuseTheme.stroke))
    }

    private func disksCard(_ disks: [DiskStatusDTO]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Storage Runway").font(.headline)
            ForEach(disks) { disk in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(disk.path).font(.caption.weight(.semibold))
                        Spacer()
                        Text("\(disk.usedPct ?? 0)% used")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(disk.lowSpace == true ? MuseTheme.danger : MuseTheme.moviesCyan)
                    }
                    ProgressView(value: Double(disk.usedPct ?? 0) / 100.0)
                        .tint(disk.lowSpace == true ? MuseTheme.danger : MuseTheme.moviesCyan)
                    Text("Free: \(MuseTheme.formatBytes(disk.freeBytes)) · \(disk.works) titles")
                        .font(.caption2)
                        .foregroundStyle(MuseTheme.textSecondary)
                }
            }
        }
        .padding(14)
        .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(MuseTheme.stroke))
    }

    private func integrationsCard(indexers: [IndexerStatusDTO], clients: [DownloadClientStatusDTO]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Indexers & Download Clients").font(.headline)
            ForEach(indexers) { idx in
                HStack {
                    Text(idx.name).font(.subheadline)
                    Spacer()
                    Text(idx.inCooldown == true ? "Cooldown" : (idx.enabled ? "Healthy" : "Disabled"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(idx.inCooldown == true ? MuseTheme.warning : (idx.enabled ? MuseTheme.success : MuseTheme.textSecondary))
                }
            }
            ForEach(clients) { cli in
                HStack {
                    Text(cli.name).font(.subheadline)
                    Spacer()
                    Text(cli.enabled ? cli.implementation : "Disabled")
                        .font(.caption)
                        .foregroundStyle(cli.enabled ? MuseTheme.moviesCyan : MuseTheme.textSecondary)
                }
            }
        }
        .padding(14)
        .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(MuseTheme.stroke))
    }

    private func tasksCard(_ tasks: [BackgroundTaskStatusDTO]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Background Tasks").font(.headline)
            ForEach(tasks.prefix(8)) { task in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.label).font(.subheadline.weight(.medium))
                        Text(task.lastStatus ?? "Idle")
                            .font(.caption2)
                            .foregroundStyle(MuseTheme.textSecondary)
                    }
                    Spacer()
                    Button("Run") {
                        Task { await appState.triggerTask(task) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
        }
        .padding(14)
        .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(MuseTheme.stroke))
    }
}
