import SwiftUI
import Muse360Core

struct DiscoverRequestsView: View {
    @Environment(AppState.self) private var appState
    @State private var query = ""
    @State private var section = 0

    var body: some View {
        NavigationStack {
            ZStack {
                MuseTheme.bgBase.ignoresSafeArea()
                VStack(spacing: 12) {
                    Picker("Section", selection: $section) {
                        Text("Discover").tag(0)
                        Text("Requests (\(appState.requests.count))").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)

                    if section == 0 {
                        discoverList
                    } else {
                        requestsList
                    }
                }
            }
            .navigationTitle("Discover")
            .searchable(text: $query, prompt: "Search TMDB movies & TV")
            .onSubmit(of: .search) {
                Task { await appState.searchDiscover(query) }
            }
            .onChange(of: query) { _, newValue in
                if newValue.isEmpty { appState.searchResults = [] }
            }
        }
    }

    private var discoverList: some View {
        let items = query.isEmpty ? appState.trending : appState.searchResults
        return ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(items) { item in
                    HStack(alignment: .top, spacing: 12) {
                        PosterImageView(url: appState.posterURL(item.posterPath, width: 342), title: item.displayTitle)
                            .frame(width: 72, height: 108)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.displayTitle)
                                .font(.subheadline.weight(.bold))
                            HStack(spacing: 6) {
                                Text(item.resolvedMediaType.uppercased())
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(MuseTheme.tvIndigo.opacity(0.24), in: Capsule())
                                if let y = item.displayYear {
                                    Text(y).font(.caption).foregroundStyle(MuseTheme.textSecondary)
                                }
                                if let vote = item.voteAverage, vote > 0 {
                                    Label(String(format: "%.1f", vote), systemImage: "star.fill")
                                        .font(.caption2)
                                        .foregroundStyle(MuseTheme.warning)
                                }
                            }
                            if let overview = item.overview, !overview.isEmpty {
                                Text(overview)
                                    .font(.caption)
                                    .foregroundStyle(MuseTheme.textSecondary)
                                    .lineLimit(2)
                            }
                            HStack(spacing: 8) {
                                Button("Add") {
                                    Task {
                                        await appState.addTitle(
                                            type: item.resolvedMediaType,
                                            tmdbId: item.id,
                                            title: item.displayTitle
                                        )
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .tint(MuseTheme.moviesCyan)

                                Button("Request") {
                                    Task {
                                        await appState.requestTitle(
                                            type: item.resolvedMediaType,
                                            tmdbId: item.id,
                                            title: item.displayTitle
                                        )
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        Spacer(minLength: 0)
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

    private var requestsList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if appState.requests.isEmpty {
                    ContentUnavailableView("No Requests", systemImage: "sparkles", description: Text("Household movie and TV requests appear here."))
                }
                ForEach(appState.requests) { req in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            PosterImageView(url: appState.posterURL(req.posterPath, width: 342), title: req.title)
                                .frame(width: 56, height: 84)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(req.title).font(.subheadline.weight(.bold))
                                HStack(spacing: 6) {
                                    Text(req.status.capitalized)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(statusColor(req.status).opacity(0.22), in: Capsule())
                                        .foregroundStyle(statusColor(req.status))
                                    if req.is4k == true {
                                        Text("4K")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(MuseTheme.moviesCyan)
                                    }
                                    if let user = req.username {
                                        Text("by \(user)")
                                            .font(.caption2)
                                            .foregroundStyle(MuseTheme.textSecondary)
                                    }
                                }
                                if let note = req.note, !note.isEmpty {
                                    Text("“\(note)”")
                                        .font(.caption)
                                        .foregroundStyle(MuseTheme.textSecondary)
                                }
                            }
                            Spacer()
                        }

                        if req.status == "pending" {
                            HStack(spacing: 8) {
                                Button {
                                    Task { await appState.voteRequest(req) }
                                } label: {
                                    Label("\(req.voteCount ?? 0)", systemImage: req.votedByMe == true ? "hand.thumbsup.fill" : "hand.thumbsup")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Spacer()

                                Button("Decline") {
                                    Task { await appState.declineRequest(req) }
                                }
                                .buttonStyle(.bordered)
                                .tint(MuseTheme.danger)
                                .controlSize(.small)

                                Button("Approve") {
                                    Task { await appState.approveRequest(req) }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(MuseTheme.success)
                                .controlSize(.small)
                            }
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

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "approved", "available": MuseTheme.success
        case "declined": MuseTheme.danger
        default: MuseTheme.warning
        }
    }
}
