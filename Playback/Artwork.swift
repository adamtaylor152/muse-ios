import Muse360Core
import SwiftUI

extension EnvironmentValues {
    /// Whom the screens ask for titles and pictures.
    @Entry var playback: PlaybackClient?
}

/// Pictures by address, kept while the app runs. They need the token, which the system's own image view cannot send.
@MainActor
enum Pictures {
    private static let kept: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 200 << 20
        return cache
    }()

    static func already(_ path: String, width: Int) -> UIImage? { kept.object(forKey: "\(path)|\(width)" as NSString) }

    static func fetch(_ path: String, width: Int, from client: PlaybackClient) async -> UIImage? {
        if let image = already(path, width: width) { return image }
        guard let data = try? await client.image(path, width: width), let image = await UIImage(data: data)?.byPreparingForDisplay() else { return nil }
        kept.setObject(image, forKey: "\(path)|\(width)" as NSString, cost: Int(image.size.width * image.size.height * 4))
        return image
    }
}

/// A picture that fills its place, over `fallback` until it is there or when there is none.
struct MusePicture<Fallback: View>: View {
    let path: String?
    let width: Int
    @ViewBuilder var fallback: Fallback
    @Environment(\.playback) private var client
    @State private var loaded: (path: String, image: UIImage)?

    var body: some View {
        // Laid over a clear shape so a picture of another shape never changes the size of its place.
        Color.clear.overlay {
            if let path, let image = loaded?.path == path ? loaded?.image : Pictures.already(path, width: width) {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            } else {
                fallback
            }
        }
        .clipped()
        .task(id: path) {
            guard let path, let client, let image = await Pictures.fetch(path, width: width, from: client), !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { loaded = (path, image) }
        }
    }
}

/// The three arcs of the Muse mark, filled as far as something has been watched.
struct LensProgress: View {
    /// 0 to 1.
    let fraction: Double
    var color: Color = MuseTheme.textPrimary
    var size: CGFloat = 44
    /// How thick the arcs are, as a part of the size.
    var weight: CGFloat = 0.12

    // The mark's own angles: each arc covers 92 degrees and 28 are left open between two.
    static let starts = [-136.0, -16.0, 104.0]

    var body: some View {
        Canvas { context, area in
            let line = size * weight, radius = (min(area.width, area.height) - line) / 2
            let center = CGPoint(x: area.width / 2, y: area.height / 2)
            let style = StrokeStyle(lineWidth: line, lineCap: .round)
            func arc(_ from: Double, _ sweep: Double) -> Path {
                Path { $0.addArc(center: center, radius: radius, startAngle: .degrees(from), endAngle: .degrees(from + sweep), clockwise: false) }
            }
            for (n, start) in Self.starts.enumerated() {
                context.stroke(arc(start, 92), with: .color(.white.opacity(0.22)), style: style)
                let filled = min(1, max(0, fraction * 3 - Double(n)))
                if filled > 0 { context.stroke(arc(start, 92 * filled), with: .color(color), style: style) }
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("\(Int((fraction * 100).rounded())) percent watched")
    }
}

/// What stands in for a poster or a still the server does not have: the title itself, over arcs of the mark.
struct NamePlate: View {
    let text: String
    var color: Color = MuseTheme.tvIndigo
    var size: CGFloat = 26

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [MuseTheme.highlight, MuseTheme.tileBg], startPoint: .top, endPoint: .bottom)
            Canvas { context, area in
                let radius = min(area.width, area.height) * 0.56
                for start in LensProgress.starts {
                    let arc = Path { $0.addArc(center: CGPoint(x: area.width * 0.82, y: area.height * 0.84), radius: radius, startAngle: .degrees(start), endAngle: .degrees(start + 92), clockwise: false) }
                    context.stroke(arc, with: .color(color.opacity(0.55)), style: StrokeStyle(lineWidth: radius * 0.2, lineCap: .round))
                }
            }
            Text(text)
                .font(.system(size: size, weight: .bold).width(.expanded))
                .foregroundStyle(MuseTheme.textPrimary)
                .lineLimit(4)
                .minimumScaleFactor(0.6)
                .padding(min(24, size * 0.7))
        }
        .clipped()
    }
}

extension TitleCard {
    /// The colour the design system gives films and shows.
    var color: Color { isShow ? MuseTheme.tvIndigo : MuseTheme.moviesCyan }
    var playItem: PlayItem { PlayItem(titleId: id, episodeId: episode?.id, positionMs: progress?.positionMs) }
}

extension EpisodeRef {
    var place: String { Wording.place(season: season, episode: episode) }
}

enum Wording {
    static func place(season: Int, episode: Int) -> String { season == 0 ? "Special \(episode)" : "Season \(season), episode \(episode)" }

    /// `1 hour 32 minutes`.
    static func length(minutes: Int?) -> String? {
        guard let minutes, minutes > 0 else { return nil }
        let (hours, rest) = minutes.quotientAndRemainder(dividingBy: 60)
        let parts = [hours > 0 ? "\(hours) hour\(hours == 1 ? "" : "s")" : nil, rest > 0 ? "\(rest) minute\(rest == 1 ? "" : "s")" : nil]
        return parts.compactMap { $0 }.joined(separator: " ")
    }

    static func left(_ progress: PlaybackProgress?) -> String? {
        guard let progress, progress.positionMs > 0, let length = progress.durationMs, length > progress.positionMs else { return nil }
        let minutes = max(1, (length - progress.positionMs) / 60_000)
        return self.length(minutes: minutes).map { "\($0) left" }
    }

    static func facts(year: Int?, rating: String?, minutes: Int?, seasons: Int = 0) -> String {
        [year.map(String.init), seasons > 0 ? "\(seasons) season\(seasons == 1 ? "" : "s")" : length(minutes: minutes), rating.map { $0 == "NR" ? "not rated" : "rated \($0)" }]
            .compactMap { $0 }.joined(separator: ", ")
    }
}
