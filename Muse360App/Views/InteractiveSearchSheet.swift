import SwiftUI
import Muse360Core

struct InteractiveSearchSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let entry: LibraryEntry

    @State private var releases: [WorkReleaseDecisionDTO] = []
    @State private var loading = true
    @State private var onlyAccepted = false
    @State private var busyId: String?

    private var visibleReleases: [WorkReleaseDecisionDTO] {
        onlyAccepted ? releases.filter(\.accepted) : releases
    }

    var body: some View {
        NavigationStack {
            ZStack {
                MuseTheme.bgBase.ignoresSafeArea()
                VStack(spacing: 10) {
                    Toggle("Accepted releases only", isOn: $onlyAccepted)
                        .tint(MuseTheme.moviesCyan)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)

                    if loading {
                        Spacer()
                        ProgressView("Searching indexers for \(entry.title)…")
                        Spacer()
                    } else if visibleReleases.isEmpty {
                        ContentUnavailableView(
                            "No Releases Found",
                            systemImage: "magnifyingglass",
                            description: Text("Try toggling off Accepted-only or refreshing fresh indexer results.")
                        )
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(visibleReleases) { decision in
                                    releaseCard(decision)
                                }
                            }
                            .padding(16)
                        }
                    }
                }
            }
            .navigationTitle("Interactive Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Fresh") {
                        Task { await load(fresh: true) }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await load(fresh: false)
            }
        }
    }

    private func load(fresh: Bool) async {
        loading = true
        defer { loading = false }
        do {
            releases = try await appState.api.fetchWorkReleases(workId: entry.id, fresh: fresh)
        } catch {
            appState.showToast(error.localizedDescription)
        }
    }

    private func releaseCard(_ decision: WorkReleaseDecisionDTO) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text("#\(decision.rank)")
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(decision.accepted ? MuseTheme.success.opacity(0.22) : MuseTheme.danger.opacity(0.22), in: Capsule())
                    .foregroundStyle(decision.accepted ? MuseTheme.success : MuseTheme.danger)

                Text(decision.release.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(3)
            }

            HStack(spacing: 8) {
                if let quality = decision.facts?.quality, !quality.isEmpty {
                    pill(quality.uppercased(), color: MuseTheme.moviesCyan)
                }
                if let hdr = decision.facts?.hdr?.first, !hdr.isEmpty {
                    pill(hdr.uppercased(), color: MuseTheme.musicViolet)
                }
                if let indexer = decision.release.indexer {
                    pill(indexer, color: MuseTheme.tvIndigo)
                }
                Spacer()
                Text(MuseTheme.formatBytes(decision.release.size))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(MuseTheme.textSecondary)
                if let seeders = decision.release.seeders {
                    Text("▲ \(seeders)")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(MuseTheme.success)
                }
            }

            Text(decision.verdict)
                .font(.caption2)
                .foregroundStyle(decision.accepted ? MuseTheme.textSecondary : MuseTheme.warning)

            HStack(spacing: 8) {
                Button {
                    Task {
                        busyId = decision.id
                        defer { busyId = nil }
                        await appState.grabRelease(workId: entry.id, decision: decision)
                    }
                } label: {
                    if busyId == decision.id {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Grab", systemImage: "arrow.down.circle.fill")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(MuseTheme.moviesCyan)
                .controlSize(.small)
                .disabled(busyId != nil)

                Button("Blocklist") {
                    Task {
                        busyId = decision.id
                        defer { busyId = nil }
                        await appState.blocklistRelease(workId: entry.id, decision: decision)
                    }
                }
                .buttonStyle(.bordered)
                .tint(MuseTheme.danger)
                .controlSize(.small)
                .disabled(busyId != nil)
            }
        }
        .padding(12)
        .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(decision.accepted ? MuseTheme.stroke : MuseTheme.danger.opacity(0.35)))
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}
