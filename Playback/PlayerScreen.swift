import AVKit
import Muse360Core
import SwiftUI

/// A film or an episode, full screen, in the system's own player.
struct PlayerScreen: View {
    @State private var model: PlayerModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    private let item: PlayItem

    init(item: PlayItem, client: PlaybackClient) {
        self.item = item
        _model = State(initialValue: PlayerModel(item: item, client: client))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.phase {
            case .opening:
                ProgressView().controlSize(.large).tint(.white).accessibilityLabel("Opening")
            case .playing:
                SystemPlayer(model: model, offer: model.offer, maxKbps: model.maxKbps, plan: model.plan).ignoresSafeArea()
            case .upNext:
                UpNext(model: model, leave: { dismiss() })
            case .failed(let message):
                PlayerMessage(message: message, tryAgain: model.tryAgain, leave: { dismiss() })
            case .finished:
                Color.black.onAppear { dismiss() }
            }
        }
        .onAppear(perform: model.begin)
        .onDisappear(perform: model.end)
        .onChange(of: scene) { _, now in
            if now == .background { model.sleep() } else if now == .active { model.wake() }
        }
    }
}

struct PlayerMessage: View {
    let message: String
    let tryAgain: () -> Void
    let leave: () -> Void

    var body: some View {
        VStack(spacing: 28) {
            Text(message).font(.title3).multilineTextAlignment(.center).foregroundStyle(MuseTheme.textPrimary).frame(maxWidth: 900)
            HStack(spacing: 24) {
                Button("Try again", action: tryAgain)
                Button("Go back", action: leave)
            }
        }
        .padding()
    }
}

/// What follows, with time to say no.
struct UpNext: View {
    let model: PlayerModel
    let leave: () -> Void
    @Environment(\.playback) private var client
    @State private var episode: Episode?
    @State private var left = 10
    @FocusState private var onPlay: Bool

    private var automatic: Bool { model.plan?.decision?.preferences?.autoPlayNext ?? true }

    var body: some View {
        if let next = model.plan?.next {
            ZStack(alignment: .bottomLeading) {
                MusePicture(path: episode?.images.still, width: 1200) { MuseTheme.bgBase }.opacity(0.45).ignoresSafeArea()
                LinearGradient(colors: [.black.opacity(0.9), .clear], startPoint: .bottomLeading, endPoint: .topTrailing).ignoresSafeArea()
                VStack(alignment: .leading, spacing: 14) {
                    Text(automatic ? "Next episode in \(left)" : "Next episode").font(.headline).foregroundStyle(MuseTheme.textSecondary).monospacedDigit()
                    Text(next.title ?? "Episode \(next.episode)").font(.largeTitle.bold()).fontWidth(.expanded).foregroundStyle(MuseTheme.textPrimary)
                    Text("\(model.plan?.title ?? ""), season \(next.season), episode \(next.episode)").foregroundStyle(MuseTheme.textSecondary)
                    HStack(spacing: 24) {
                        Button("Play now", action: model.playNext).focused($onPlay)
                        Button("Stop here", action: leave)
                    }
                    .padding(.top, 12)
                }
                .padding(PlayerLayout.margin)
            }
            .onAppear { onPlay = true }
            .task { episode = try? await client?.episode(next.episodeId).episode }
            .task {
                guard automatic else { return }
                while left > 0 {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    left -= 1
                }
                model.playNext()
            }
        }
    }
}

enum PlayerLayout {
    #if os(tvOS)
    static let margin: CGFloat = 80
    #else
    static let margin: CGFloat = 28
    #endif
}

/// The system player with what Muse adds to it.
struct SystemPlayer: UIViewControllerRepresentable {
    let model: PlayerModel
    // Passed so the player is updated when they change.
    let offer: PlayerModel.Offer?
    let maxKbps: Int?
    let plan: PlaybackPlan?

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let screen = AVPlayerViewController()
        screen.player = model.player
        #if os(tvOS)
        screen.transportBarIncludesTitleView = true
        #endif
        return screen
    }

    func updateUIViewController(_ screen: AVPlayerViewController, context: Context) {
        #if os(tvOS)
        screen.contextualActions = offer.map { offer in [UIAction(title: offer.label) { _ in model.take(offer) }] } ?? []
        screen.transportBarCustomMenuItems = menus()
        #endif
    }

    #if os(tvOS)
    private func menus() -> [UIMenuElement] {
        func menu(_ title: String, _ picture: String, _ choices: [UIAction]) -> UIMenu {
            UIMenu(title: title, image: UIImage(systemName: picture), options: .singleSelection, children: choices)
        }
        func choice(_ name: String, _ on: Bool, _ act: @escaping @MainActor () -> Void) -> UIAction {
            UIAction(title: name, state: on ? .on : .off) { _ in act() }
        }
        var menus: [UIMenu] = []
        if !model.soundTracks.isEmpty {
            menus.append(menu("Soundtrack", "person.wave.2", model.soundTracks.map { track in choice(track.name, track.index == model.currentSound) { model.choose(audio: track.index) } }))
        }
        if !model.pictureSubtitles.isEmpty {
            menus.append(menu("Subtitles in the picture", "text.below.photo", [choice("None", model.currentPictureSubtitles == nil) { model.choose(pictureSubtitles: nil) }]
                + model.pictureSubtitles.map { track in choice(track.name, track.index == model.currentPictureSubtitles) { model.choose(pictureSubtitles: track.index) } }))
        }
        if !model.qualities.isEmpty {
            menus.append(menu("Quality", "slider.horizontal.3", [choice("Original", maxKbps == nil) { model.choose(quality: nil) }]
                + model.qualities.map { kbps in choice(qualityName(kbps), maxKbps == kbps) { model.choose(quality: kbps) } }))
        }
        return menus
    }
    #endif
}
