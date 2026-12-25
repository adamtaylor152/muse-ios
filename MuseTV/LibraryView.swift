import Muse360Core
import SwiftUI

/// Every film or show. Choices and the focused title stay put on the left while the posters move.
struct LibraryView: View {
    @Environment(TVState.self) private var state
    @State private var libraries: [PlaybackLibrary] = []
    @State private var library: PlaybackLibrary?
    @State private var sort = LibrarySort.title
    @State private var titles: [TitleCard] = []
    @State private var next: String?
    @State private var problem: String?
    @State private var path = NavigationPath()
    @State private var playing: PlayItem?
    @FocusState private var focused: String?
    @State private var shown: TitleCard?

    private struct Choice: Hashable { let library: String?; let sort: LibrarySort; let version: Int }

    var body: some View {
        NavigationStack(path: $path) {
            HStack(alignment: .top, spacing: 60) {
                panel.frame(width: 390, alignment: .leading)
                if titles.isEmpty { Waiting(problem: problem) { Task { await loadLibraries(); await load() } } } else { grid }
            }
            .padding(.leading, 80)
            .ignoresSafeArea(edges: [.horizontal, .bottom])
            .background(MuseAmbientBackdrop(intensity: 0.7))
            .titleDestinations()
        }
        .task(id: state.version) { await loadLibraries() }
        .task(id: Choice(library: library?.id, sort: sort, version: state.version)) { await load() }
        .onChange(of: focused) { _, id in if let id, let card = titles.first(where: { $0.id == id }) { shown = card } }
        .playsFullScreen($playing)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(libraries) { each in
                Button { library = each } label: {
                    HStack { Text(each.name); Spacer(); Text("\(each.titles)").foregroundStyle(.secondary).monospacedDigit() }
                        .fontWeight(each == library ? .bold : .regular)
                }
                .tint(each == library ? (each.kind == "series" ? MuseTheme.tvIndigo : MuseTheme.moviesCyan) : nil)
                .accessibilityAddTraits(each == library ? .isSelected : [])
            }
            Picker("Order", selection: $sort) {
                Text("By name").tag(LibrarySort.title)
                Text("Newest here first").tag(LibrarySort.added)
                Text("By year").tag(LibrarySort.year)
            }
            .pickerStyle(.menu)
            Spacer()
            if let shown {
                VStack(alignment: .leading, spacing: 10) {
                    Text(shown.title).font(.system(size: 40, weight: .bold).width(.expanded)).lineLimit(4).minimumScaleFactor(0.7)
                    Text(Wording.facts(year: shown.year, rating: shown.rating, minutes: nil)).foregroundStyle(MuseTheme.textSecondary)
                    if let left = Wording.left(shown.progress) { Text(left).foregroundStyle(shown.color) }
                }
                .padding(.bottom, 80)
                .accessibilityHidden(true)
            }
        }
        .padding(.top, 40)
        .focusSection()
    }

    private var grid: some View {
        ScrollView(.vertical) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(230), spacing: 40), count: 5), alignment: .leading, spacing: 48) {
                ForEach(titles) { card in
                    NavigationLink(value: card) { PosterCard(card: card) }
                        .buttonStyle(.borderless)
                        .focused($focused, equals: card.id)
                        .onPlayPauseCommand { playing = PlayItem(titleId: card.id) }
                        .onAppear { if card.id == titles.last?.id { Task { await more() } } }
                }
            }
            .padding(.vertical, 40).padding(.trailing, 80)
        }
        .scrollClipDisabled()
        .focusSection()
    }

    private func loadLibraries() async {
        do {
            libraries = try await state.client.libraries()
            library = libraries.first { $0.id == library?.id } ?? libraries.first
            if libraries.isEmpty { problem = "There are no film or show libraries for this profile." }
        } catch {
            if libraries.isEmpty { problem = PlayerModel.say(error) }
            await state.checkSignIn()
        }
    }

    private func load() async {
        guard let library else { return }
        problem = nil
        do {
            let page = try await state.client.titles(in: library.id, sort: sort)
            guard !Task.isCancelled else { return }
            titles = page.items
            next = page.next
            shown = titles.first
            if titles.isEmpty { problem = "Nothing in \(library.name) can be played yet." }
        } catch {
            if !Task.isCancelled, titles.isEmpty { problem = PlayerModel.say(error) }
        }
    }

    private func more() async {
        guard let library, let cursor = next else { return }
        next = nil
        guard let page = try? await state.client.titles(in: library.id, sort: sort, after: cursor), library == self.library else { return next = cursor }
        titles += page.items
        next = page.next
    }
}

struct SearchView: View {
    @Environment(TVState.self) private var state
    @State private var text = ""
    @State private var found: [TitleCard] = []
    @State private var searched = ""
    @State private var path = NavigationPath()
    @State private var playing: PlayItem?

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView(.vertical) {
                if found.isEmpty, !searched.isEmpty {
                    Text("Nothing in your libraries is called \u{201C}\(searched)\u{201D}.").foregroundStyle(MuseTheme.textSecondary).frame(maxWidth: .infinity).padding(.top, 80)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(230), spacing: 40), count: 6), alignment: .leading, spacing: 48) {
                    ForEach(found) { card in
                        NavigationLink(value: card) { PosterCard(card: card) }.buttonStyle(.borderless)
                            .onPlayPauseCommand { playing = PlayItem(titleId: card.id) }
                    }
                }
                .padding(.vertical, 40)
            }
            .scrollClipDisabled()
            .background(MuseAmbientBackdrop(intensity: 0.7))
            .searchable(text: $text, prompt: "Films and shows in your libraries")
            .titleDestinations()
        }
        .task(id: text) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let answer = try? await state.client.search(text)
            guard !Task.isCancelled, let answer else { return }
            found = answer
            searched = text.trimmingCharacters(in: .whitespaces)
        }
        .playsFullScreen($playing)
    }
}
