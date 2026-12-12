import SwiftUI
import Muse360Core

struct LibraryView: View {
    @Environment(AppState.self) private var appState
    @State private var mediaType = "movie"
    @State private var statusFilter = "all"
    @State private var searchText = ""
    @State private var selectedWork: LibraryEntry?

    private var filteredItems: [LibraryEntry] {
        let base = mediaType == "movie" ? appState.movies : appState.tvShows
        return base.filter { entry in
            let matchesStatus = statusFilter == "all" || entry.status == statusFilter
            let matchesQuery = searchText.trimmingCharacters(in: .whitespaces).isEmpty
                || entry.title.localizedCaseInsensitiveContains(searchText)
            return matchesStatus && matchesQuery
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                MuseTheme.bgBase.ignoresSafeArea()
                VStack(spacing: 12) {
                    Picker("Media Type", selection: $mediaType) {
                        Text("Movies (\(appState.totalMovies))").tag("movie")
                        Text("TV (\(appState.totalTVShows))").tag("tv")
                        Text("Collections (\(appState.smartCollections.count))").tag("collections")
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)

                    if mediaType == "collections" {
                        collectionsList
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                filterChip("All", value: "all")
                                filterChip("Available", value: "available")
                                filterChip("Wanted", value: "wanted")
                                filterChip("Skipped", value: "skipped")
                            }
                            .padding(.horizontal, 16)
                        }

                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 12)], spacing: 14) {
                                ForEach(filteredItems) { item in
                                    Button {
                                        selectedWork = item
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            ZStack(alignment: .topTrailing) {
                                                PosterImageView(url: appState.posterURL(item.posterPath, width: 342), title: item.title)
                                                    .aspectRatio(2 / 3, contentMode: .fit)
                                                statusBadge(item.status)
                                                    .padding(6)
                                            }
                                            Text(item.title)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            HStack(spacing: 4) {
                                                if let year = item.year {
                                                    Text("\(year)")
                                                        .font(.caption2)
                                                        .foregroundStyle(MuseTheme.textSecondary)
                                                }
                                                if let eps = item.episodes {
                                                    Text("\(eps.have)/\(eps.total)")
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(MuseTheme.tvIndigo)
                                                } else if let res = item.resolution {
                                                    Text(res)
                                                        .font(.caption2.weight(.bold))
                                                        .foregroundStyle(MuseTheme.moviesCyan)
                                                }
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(16)
                        }
                        .refreshable {
                            await appState.refreshAll()
                        }
                    }
                }
            }
            .navigationTitle("Library")
            .searchable(text: $searchText, prompt: "Filter titles")
            .sheet(item: $selectedWork) { item in
                WorkDetailSheet(entry: item)
            }
        }
    }

    private var filteredCollections: [SmartCollectionDTO] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return appState.smartCollections }
        return appState.smartCollections.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || ($0.description?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    private var collectionsList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                HStack {
                    Text("Smart Collections").font(.headline)
                    Spacer()
                    Button("Sync All") {
                        Task { await appState.syncSmartCollections() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MuseTheme.tvIndigo)
                    .controlSize(.small)
                }
                if filteredCollections.isEmpty {
                    ContentUnavailableView("No Smart Collections", systemImage: "rectangle.stack", description: Text("Create dynamic rules in Muse 360 to sync collections across Plex, Jellyfin, and Emby."))
                }
                ForEach(filteredCollections) { col in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(col.name).font(.subheadline.weight(.bold))
                            Spacer()
                            Text("\(col.matchCount ?? 0) titles")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(MuseTheme.moviesCyan.opacity(0.2), in: Capsule())
                                .foregroundStyle(MuseTheme.moviesCyan)
                        }
                        if let desc = col.description, !desc.isEmpty {
                            Text(desc).font(.caption).foregroundStyle(MuseTheme.textSecondary)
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

    private func filterChip(_ title: String, value: String) -> some View {
        let active = statusFilter == value
        return Button(title) {
            statusFilter = value
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(active ? MuseTheme.moviesCyan.opacity(0.24) : MuseTheme.surface, in: Capsule())
        .foregroundStyle(active ? MuseTheme.moviesCyan : MuseTheme.textSecondary)
        .overlay(Capsule().stroke(active ? MuseTheme.moviesCyan : MuseTheme.stroke))
    }

    private func statusBadge(_ status: String) -> some View {
        let color: Color = switch status {
        case "available": MuseTheme.success
        case "wanted": MuseTheme.warning
        default: MuseTheme.textSecondary
        }
        return Circle()
            .fill(color)
            .frame(width: 9, height: 9)
            .padding(4)
            .background(.black.opacity(0.65), in: Circle())
    }
}

struct WorkDetailSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let entry: LibraryEntry

    @State private var detail: WorkDetailResponse?
    @State private var monitored: Bool
    @State private var selectedTargetId: String
    @State private var confirmedTargetId: String
    @State private var busy = false
    @State private var showInteractiveSearch = false
    @State private var showReportIssue = false

    init(entry: LibraryEntry) {
        self.entry = entry
        self._monitored = State(initialValue: entry.monitored)
        let initialTarget = entry.targetId ?? ""
        self._selectedTargetId = State(initialValue: initialTarget)
        self._confirmedTargetId = State(initialValue: initialTarget)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                MuseTheme.bgBase.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(alignment: .top, spacing: 14) {
                            PosterImageView(url: appState.posterURL(entry.posterPath, width: 500), title: entry.title)
                                .frame(width: 116, height: 174)
                            VStack(alignment: .leading, spacing: 8) {
                                Text(entry.title)
                                    .font(.title3.weight(.bold))
                                HStack(spacing: 8) {
                                    if let year = entry.year {
                                        Text("\(year)").foregroundStyle(MuseTheme.textSecondary)
                                    }
                                    if let res = entry.resolution {
                                        Text(res)
                                            .font(.caption.weight(.bold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(MuseTheme.moviesCyan.opacity(0.2), in: Capsule())
                                            .foregroundStyle(MuseTheme.moviesCyan)
                                    }
                                }
                                .font(.subheadline)
                                Text("On disk: \(MuseTheme.formatBytes(entry.sizeOnDisk))")
                                    .font(.caption)
                                    .foregroundStyle(MuseTheme.textSecondary)

                                Toggle("Monitored", isOn: $monitored)
                                    .tint(MuseTheme.moviesCyan)
                                    .onChange(of: monitored) { _, newValue in
                                        Task {
                                            try? await appState.api.toggleMonitor(workId: entry.id, monitored: newValue)
                                            await appState.refreshAll()
                                        }
                                    }

                                if !appState.qualityTargets.isEmpty {
                                    Picker("Quality Target", selection: $selectedTargetId) {
                                        Text("Default Target").tag("")
                                        ForEach(appState.qualityTargets) { tgt in
                                            Text(tgt.name).tag(tgt.id)
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .onChange(of: selectedTargetId) { _, newId in
                                        guard newId != confirmedTargetId else { return }
                                        let previous = confirmedTargetId
                                        Task {
                                            let ok = await appState.updateWorkTarget(workId: entry.id, targetId: newId.isEmpty ? nil : newId)
                                            if ok {
                                                confirmedTargetId = newId
                                            } else {
                                                selectedTargetId = previous
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Button {
                            Task {
                                busy = true
                                defer { busy = false }
                                do {
                                    try await appState.api.triggerWorkSearch(workId: entry.id)
                                    appState.showToast("Indexer search started for \(entry.title)")
                                } catch {
                                    appState.showToast(error.localizedDescription)
                                }
                            }
                        } label: {
                            HStack {
                                Spacer()
                                if busy {
                                    ProgressView().tint(.white)
                                } else {
                                    Label("Search Indexers Now", systemImage: "magnifyingglass")
                                        .font(.headline)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 12)
                            .background(MuseTheme.spectrumGradient, in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(.white)
                        }
                        .disabled(busy)

                        HStack(spacing: 10) {
                            Button {
                                showInteractiveSearch = true
                            } label: {
                                Label("Interactive Search", systemImage: "list.bullet.rectangle")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(MuseTheme.moviesCyan)

                            Button {
                                showReportIssue = true
                            } label: {
                                Label("Report Issue", systemImage: "exclamationmark.triangle")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(MuseTheme.warning)
                        }

                        if let overview = detail?.overview ?? entry.overview, !overview.isEmpty {
                            Text(overview)
                                .font(.subheadline)
                                .foregroundStyle(MuseTheme.textSecondary)
                        }

                        if let files = detail?.files, !files.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Files on Disk (\(files.count))").font(.headline)
                                ForEach(files) { file in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(file.releaseTitle ?? URL(fileURLWithPath: file.path).lastPathComponent)
                                            .font(.caption.weight(.semibold))
                                        Text(MuseTheme.formatBytes(file.size))
                                            .font(.caption2)
                                            .foregroundStyle(MuseTheme.textSecondary)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                                }
                            }
                        }

                        if let units = detail?.units?.filter({ $0.kind == "episode" }), !units.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Episodes (\(units.count))").font(.headline)
                                ForEach(units.prefix(30)) { unit in
                                    HStack {
                                        if let s = unit.numbering?.aired?.season, let e = unit.numbering?.aired?.episode {
                                            Text(String(format: "S%02dE%02d", s, e))
                                                .font(.caption.monospacedDigit().weight(.bold))
                                                .foregroundStyle(MuseTheme.tvIndigo)
                                        }
                                        Text(unit.title ?? "Episode")
                                            .font(.caption)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: unit.hasFile == true ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(unit.hasFile == true ? MuseTheme.success : MuseTheme.textSecondary)
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Title Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                detail = try? await appState.api.fetchWorkDetail(id: entry.id)
            }
            .sheet(isPresented: $showInteractiveSearch) {
                InteractiveSearchSheet(entry: entry)
            }
            .sheet(isPresented: $showReportIssue) {
                ReportIssueSheet(entry: entry)
            }
        }
    }
}
