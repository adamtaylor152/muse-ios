import Muse360Core
import SwiftUI

/// One title at a time fills the screen, and the rows it came from run along the bottom.
struct HomeView: View {
    @Environment(TVState.self) private var state
    @State private var rows: [HomeRow] = []
    @State private var problem: String?
    @State private var shown: TitleCard?
    @State private var path = NavigationPath()
    @State private var playing: PlayItem?
    @FocusState private var focused: Spot?

    struct Spot: Hashable { let row: String; let card: String }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if rows.isEmpty {
                    if problem == nil && loadedOnce {
                        VStack(spacing: 20) {
                            Text("Nothing to watch yet").font(.system(size: 56, weight: .bold).width(.expanded))
                            Text("Films and shows appear here once Muse has files for them.").foregroundStyle(MuseTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Waiting(problem: problem) { Task { await load() } }
                    }
                } else {
                    content
                }
            }
            .background { Stage(images: shown?.images) }
            .titleDestinations()
        }
        .task(id: state.version) { await load() }
        .onChange(of: focused) { _, spot in
            guard let spot, let card = rows.first(where: { $0.id == spot.row })?.items.first(where: { $0.id == spot.card }) else { return }
            withAnimation(.easeInOut(duration: 0.35)) { shown = card }
        }
        .playsFullScreen($playing)
    }

    @State private var loadedOnce = false

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let shown { Billing(card: shown).frame(height: 330, alignment: .bottomLeading).padding(.horizontal, 80).id(shown) }
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 36) {
                    ForEach(rows) { row in shelf(row) }
                }
                .padding(.top, 36).padding(.bottom, 80)
            }
            .scrollClipDisabled(false)
        }
        .ignoresSafeArea(edges: [.horizontal, .bottom])
    }

    private func shelf(_ row: HomeRow) -> some View {
        // Something already begun is a scene to go back to; everything else is a poster to consider.
        let begun = row.id == "continue" || row.id == "next-up"
        return VStack(alignment: .leading, spacing: 20) {
            Text(row.title).font(.headline).foregroundStyle(MuseTheme.textSecondary).padding(.horizontal, 80)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(row.items) { card in
                        Button { begun ? playing = card.playItem : path.append(card) } label: {
                            if begun { SceneCard(card: card) } else { PosterCard(card: card) }
                        }
                        .buttonStyle(.borderless)
                        .focused($focused, equals: Spot(row: row.id, card: card.id))
                        .onPlayPauseCommand { playing = card.playItem }
                        .contextMenu {
                            Button("Play", systemImage: "play") { playing = card.playItem }
                            Button(card.isShow ? "Go to the show" : "Go to the film", systemImage: "info.circle") { path.append(card) }
                        }
                    }
                }
                .padding(.horizontal, 80).padding(.vertical, 24)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private func load() async {
        problem = nil
        do {
            rows = try await state.client.home()
            loadedOnce = true
            // What was just played may have moved to another row.
            if let shown, rows.contains(where: { $0.items.contains(shown) }) { return }
            shown = rows.first?.items.first
        } catch {
            if rows.isEmpty { problem = PlayerModel.say(error) }
            await state.checkSignIn()
        }
    }
}

/// The picture behind everything, dark where words stand on it.
struct Stage: View {
    let images: TitleImages?

    var body: some View {
        ZStack {
            MuseTheme.bgBase
            if let images {
                MusePicture(path: images.backdrop, width: 1200) { MuseAmbientBackdrop() }.id(images.backdrop).transition(.opacity)
            }
            LinearGradient(stops: [.init(color: MuseTheme.bgBase.opacity(0.92), location: 0), .init(color: .clear, location: 0.7)], startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: .clear, location: 0.25), .init(color: MuseTheme.bgBase.opacity(0.95), location: 0.72)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

/// The name of what is focused, large enough to read from the sofa.
struct Billing: View {
    let card: TitleCard

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(card.title).font(.system(size: 84, weight: .bold).width(.expanded)).lineLimit(2).minimumScaleFactor(0.6)
            Text(line).font(.title3).foregroundStyle(MuseTheme.textSecondary)
        }
        .frame(maxWidth: 1240, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var line: String {
        guard let episode = card.episode else { return [Wording.facts(year: card.year, rating: card.rating, minutes: nil), Wording.left(card.progress)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }
        return [episode.title.map { "\($0), \(episode.place.prefix(1).lowercased() + episode.place.dropFirst())" } ?? episode.place, Wording.left(card.progress)].compactMap { $0 }.joined(separator: ", ")
    }
}

struct SceneCard: View {
    let card: TitleCard

    var body: some View {
        MusePicture(path: card.images.backdrop, width: 480) { NamePlate(text: card.title, color: card.color) }
            .frame(width: 400, height: 225)
            .overlay(alignment: .bottomLeading) {
                if let fraction = card.progress?.fraction {
                    LensProgress(fraction: fraction, color: card.color, size: 48)
                        .padding(14).background(.black.opacity(0.55), in: Circle()).padding(14)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .hoverEffect(.highlight)
        Text(card.episode.map(\.place) ?? card.title).font(.callout).lineLimit(1).frame(width: 400, alignment: .leading)
    }
}

struct PosterCard: View {
    let card: TitleCard
    var width: CGFloat = 230

    var body: some View {
        MusePicture(path: card.images.poster, width: Int(width) * 2) { NamePlate(text: card.title, color: card.color) }
            .frame(width: width, height: width * 1.5)
            .overlay(alignment: .bottomTrailing) {
                if card.progress?.watched == true {
                    Image(systemName: "checkmark").font(.system(size: 20, weight: .bold)).padding(10).background(.black.opacity(0.7), in: Circle()).padding(10)
                        .accessibilityLabel("Watched")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .hoverEffect(.highlight)
            .accessibilityLabel(card.title)
    }
}

extension View {
    /// Shows the player, and tells the app that places may have changed when it closes.
    func playsFullScreen(_ item: Binding<PlayItem?>) -> some View { modifier(PlaysFullScreen(item: item)) }

    func titleDestinations() -> some View {
        navigationDestination(for: TitleCard.self) { TitleView(id: $0.id, card: $0) }
            .navigationDestination(for: Episode.self) { EpisodeView(id: $0.id) }
    }
}

private struct PlaysFullScreen: ViewModifier {
    @Binding var item: PlayItem?
    @Environment(TVState.self) private var state

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $item, onDismiss: {
            // The last report is on its way; the page is read again once it has had time to arrive.
            Task { try? await Task.sleep(for: .seconds(1)); state.played() }
        }) { item in
            PlayerScreen(item: item, client: state.client).environment(\.playback, state.client)
        }
    }
}
