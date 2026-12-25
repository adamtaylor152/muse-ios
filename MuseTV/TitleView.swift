import Muse360Core
import SwiftUI

struct TitleView: View {
    let id: String
    /// What the list already knew, shown until the rest arrives.
    let card: TitleCard?
    @Environment(TVState.self) private var state
    @State private var title: TitleDetail?
    @State private var season: Int?
    @State private var episodes: [Episode] = []
    @State private var problem: String?
    @State private var playing: PlayItem?
    @FocusState private var onPlay: Bool

    var body: some View {
        Group {
            if let title { page(title) } else { Waiting(problem: problem) { Task { await load() } } }
        }
        .background { Stage(images: title?.images ?? card?.images) }
        .task(id: state.version) { await load() }
        .task(id: season) { await loadSeason() }
        .toolbar(.hidden, for: .tabBar)
        .playsFullScreen($playing)
    }

    private func page(_ title: TitleDetail) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 28) {
                Spacer(minLength: title.isShow ? 0 : 240)
                Text(title.title).font(.system(size: 92, weight: .bold).width(.expanded)).lineLimit(2).minimumScaleFactor(0.6).frame(maxWidth: 1300, alignment: .leading)
                Text(Wording.facts(year: title.year, rating: title.rating, minutes: title.isShow ? nil : title.runtimeMinutes, seasons: title.seasons.filter { $0.season > 0 }.count))
                    .font(.title3).foregroundStyle(MuseTheme.textSecondary)
                if let overview = title.overview, !overview.isEmpty { Text(overview).font(.body).lineLimit(4).frame(maxWidth: 1000, alignment: .leading) }
                buttons(title).padding(.top, 12)
                if title.isShow { seasons(title).padding(.top, 36) }
            }
            .padding(.bottom, 80)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollClipDisabled()
        .defaultFocus($onPlay, true)
    }

    @ViewBuilder private func buttons(_ title: TitleDetail) -> some View {
        if let play = title.play {
            HStack(spacing: 28) {
                Button { playing = PlayItem(titleId: title.id, episodeId: play.episodeId, positionMs: play.positionMs) } label: { Label(playLabel(play), systemImage: "play.fill") }
                    .focused($onPlay)
                if play.positionMs > 0 {
                    Button("Play from the start") { playing = PlayItem(titleId: title.id, episodeId: play.episodeId, positionMs: 0) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
        } else {
            Text("Muse has no file to play for this yet.").foregroundStyle(MuseTheme.textSecondary)
        }
    }

    private func playLabel(_ play: TitleDetail.Play) -> String {
        let verb = play.positionMs > 0 ? "Resume" : "Play"
        guard let season = play.season, let episode = play.episode else { return verb }
        return season == 0 ? "\(verb) special \(episode)" : "\(verb) season \(season), episode \(episode)"
    }

    private func seasons(_ title: TitleDetail) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            if title.seasons.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 20) {
                        ForEach(title.seasons) { each in
                            Button(each.name) { season = each.season }.fontWeight(season == each.season ? .bold : .regular)
                                .tint(season == each.season ? MuseTheme.tvIndigo : nil)
                                .accessibilityAddTraits(season == each.season ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 20)
                }
                .scrollClipDisabled().focusSection()
            } else if let only = title.seasons.first {
                Text(only.name).font(.headline).foregroundStyle(MuseTheme.textSecondary)
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(episodes) { episode in
                        NavigationLink(value: episode) { EpisodeCard(episode: episode) }
                            .buttonStyle(.borderless)
                            .onPlayPauseCommand { if episode.playable { playing = episode.playItem(of: title.id) } }
                    }
                }
                .padding(.vertical, 20)
            }
            .scrollClipDisabled().focusSection()
        }
    }

    private func load() async {
        problem = nil
        do {
            let found = try await state.client.title(id)
            title = found
            if season == nil { season = found.play?.season ?? found.seasons.first { $0.playable > 0 }?.season ?? found.seasons.first?.season } else { await loadSeason() }
        } catch {
            if title == nil { problem = PlayerModel.say(error) }
            await state.checkSignIn()
        }
    }

    private func loadSeason() async {
        guard let season, let page = try? await state.client.season(season, of: id), !Task.isCancelled else { return }
        episodes = page.episodes
    }
}

extension Episode {
    var name: String { title ?? "Episode \(episode)" }
    func playItem(of title: String, fromStart: Bool = false) -> PlayItem { PlayItem(titleId: title, episodeId: id, positionMs: fromStart || progress.watched && progress.positionMs == 0 ? 0 : progress.positionMs) }
}

struct EpisodeCard: View {
    let episode: Episode

    var body: some View {
        MusePicture(path: episode.images.still, width: 480) { NamePlate(text: "\(episode.episode)", size: 110) }
            .frame(width: 400, height: 225)
            .overlay(alignment: .bottomLeading) {
                if let fraction = episode.progress.fraction ?? (episode.progress.watched ? 1 : nil) {
                    LensProgress(fraction: fraction, color: MuseTheme.tvIndigo, size: 44).padding(12).background(.black.opacity(0.55), in: Circle()).padding(12)
                }
            }
            .saturation(episode.playable ? 1 : 0).opacity(episode.playable ? 1 : 0.5)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .hoverEffect(.highlight)
        VStack(alignment: .leading, spacing: 4) {
            Text("\(episode.episode). \(episode.name)").font(.callout).lineLimit(1)
            Text(episode.playable ? Wording.left(episode.progress) ?? Wording.length(minutes: episode.runtimeMinutes) ?? " " : "No file yet").font(.caption).foregroundStyle(MuseTheme.textSecondary)
        }
        .frame(width: 400, alignment: .leading)
    }
}

struct EpisodeView: View {
    let id: String
    @Environment(TVState.self) private var state
    @State private var page: EpisodePage?
    @State private var problem: String?
    @State private var playing: PlayItem?
    @FocusState private var onPlay: Bool

    var body: some View {
        Group {
            if let page { content(page) } else { Waiting(problem: problem) { Task { await load() } } }
        }
        .background { Stage(images: page.map { TitleImages(poster: nil, backdrop: $0.episode.images.still ?? $0.title.images.backdrop) }) }
        .task(id: state.version) { await load() }
        .toolbar(.hidden, for: .tabBar)
        .playsFullScreen($playing)
    }

    private func content(_ page: EpisodePage) -> some View {
        let episode = page.episode
        return VStack(alignment: .leading, spacing: 28) {
            Text(page.title.title).font(.title3).foregroundStyle(MuseTheme.textSecondary)
            Text(episode.name).font(.system(size: 84, weight: .bold).width(.expanded)).lineLimit(2).minimumScaleFactor(0.6)
            Text([Wording.place(season: episode.season, episode: episode.episode), Wording.length(minutes: episode.runtimeMinutes)].compactMap { $0 }.joined(separator: ", "))
                .font(.title3).foregroundStyle(MuseTheme.textSecondary)
            if let overview = episode.overview, !overview.isEmpty { Text(overview).lineLimit(5).frame(maxWidth: 1000, alignment: .leading) }
            if episode.playable {
                HStack(spacing: 28) {
                    Button { playing = episode.playItem(of: page.title.id) } label: { Label(episode.progress.positionMs > 0 ? "Resume" : "Play", systemImage: "play.fill") }.focused($onPlay)
                    if episode.progress.positionMs > 0 { Button("Play from the start") { playing = episode.playItem(of: page.title.id, fromStart: true) } }
                }
                .padding(.top, 12)
            } else {
                Text("Muse has no file for this episode yet.").foregroundStyle(MuseTheme.textSecondary)
            }
        }
        .frame(maxWidth: 1300, maxHeight: .infinity, alignment: .bottomLeading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(80)
        .ignoresSafeArea()
        .defaultFocus($onPlay, true)
    }

    private func load() async {
        problem = nil
        do { page = try await state.client.episode(id) } catch {
            if page == nil { problem = PlayerModel.say(error) }
            await state.checkSignIn()
        }
    }
}
