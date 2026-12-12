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
                            disksCard(status.disks)
                            integrationsCard(indexers: status.indexers, clients: status.clients)
                            tasksCard(status.tasks)
                        } else {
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
