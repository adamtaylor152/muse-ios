import SwiftUI

/// Tri-Media Lens Obsidian Design System (ADR-005).
enum MuseTheme {
    static let bgBase = Color(red: 5 / 255, green: 5 / 255, blue: 9 / 255)             // #050509
    static let surface = Color(red: 12 / 255, green: 12 / 255, blue: 20 / 255)         // #0C0C14
    static let elevated = Color(red: 19 / 255, green: 19 / 255, blue: 31 / 255)        // #13131F
    static let highlight = Color(red: 27 / 255, green: 27 / 255, blue: 43 / 255)       // #1B1B2B
    static let tileBg = Color(red: 8 / 255, green: 8 / 255, blue: 14 / 255)            // #08080E
    static let stroke = Color.white.opacity(0.10)
    static let strokeStrong = Color.white.opacity(0.18)

    static let moviesCyan = Color(red: 100 / 255, green: 210 / 255, blue: 255 / 255)   // #64D2FF
    static let tvIndigo = Color(red: 125 / 255, green: 122 / 255, blue: 255 / 255)     // #7D7AFF
    static let musicViolet = Color(red: 191 / 255, green: 90 / 255, blue: 242 / 255)   // #BF5AF2
    static let success = Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
    static let warning = Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255)
    static let danger = Color(red: 248 / 255, green: 113 / 255, blue: 113 / 255)

    static let textPrimary = Color(red: 245 / 255, green: 245 / 255, blue: 247 / 255)  // #F5F5F7
    static let textSecondary = Color(red: 156 / 255, green: 156 / 255, blue: 168 / 255) // #9C9CA8

    static let spectrumGradient = LinearGradient(
        colors: [moviesCyan, tvIndigo, musicViolet],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let cardSurfaceGradient = LinearGradient(
        colors: [
            Color(red: 17 / 255, green: 17 / 255, blue: 28 / 255),
            Color(red: 11 / 255, green: 11 / 255, blue: 19 / 255),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    static let specularRim = LinearGradient(
        colors: [Color.white.opacity(0.20), Color.white.opacity(0.06), Color.white.opacity(0.03)],
        startPoint: .top,
        endPoint: .bottom
    )

    static func formatBytes(_ bytes: Double?) -> String {
        guard let bytes, bytes > 0 else { return "—" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }
}

/// Official Muse 360 Tri-Media Lens brand mark rendered with native vector paths.
struct MuseLogoMark: View {
    var size: CGFloat = 44
    var showTile: Bool = true

    var body: some View {
        ZStack {
            if showTile {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 18 / 255, green: 18 / 255, blue: 30 / 255), MuseTheme.tileBg],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                            .stroke(MuseTheme.specularRim, lineWidth: max(1, size * 0.018))
                    )
                    .shadow(color: MuseTheme.tvIndigo.opacity(0.28), radius: size * 0.22, y: size * 0.08)
            }

            Canvas { ctx, canvasSize in
                let side = min(canvasSize.width, canvasSize.height)
                let scale = side / 96.0
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)

                // Subtle inner lens ring
                let innerR = 22.0 * scale
                let innerRect = CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2)
                ctx.stroke(Path(ellipseIn: innerRect), with: .color(.white.opacity(0.16)), lineWidth: 2.4 * scale)

                // Three Tri-Media Lens arcs (Movies Cyan, TV Indigo, Music Violet)
                let arcR = 33.0 * scale
                let arcStyle = StrokeStyle(lineWidth: 6.4 * scale, lineCap: .round)

                func arcPath(startDeg: Double, endDeg: Double) -> Path {
                    var path = Path()
                    path.addArc(
                        center: center,
                        radius: arcR,
                        startAngle: .degrees(startDeg),
                        endAngle: .degrees(endDeg),
                        clockwise: false
                    )
                    return path
                }

                // Top arc: Movies Cyan (-136° to -44°)
                ctx.stroke(arcPath(startDeg: -136, endDeg: -44), with: .color(MuseTheme.moviesCyan), style: arcStyle)
                // Right-bottom arc: TV Indigo (-16° to 76°)
                ctx.stroke(arcPath(startDeg: -16, endDeg: 76), with: .color(MuseTheme.tvIndigo), style: arcStyle)
                // Left-bottom arc: Music Violet (104° to 196°)
                ctx.stroke(arcPath(startDeg: 104, endDeg: 196), with: .color(MuseTheme.musicViolet), style: arcStyle)

                // Rounded Play core
                var tri = Path()
                let ox = center.x - 48.0 * scale
                let oy = center.y - 48.0 * scale
                tri.move(to: CGPoint(x: ox + 41.5 * scale, y: oy + 36.8 * scale))
                tri.addCurve(
                    to: CGPoint(x: ox + 45.4 * scale, y: oy + 34.7 * scale),
                    control1: CGPoint(x: ox + 41.5 * scale, y: oy + 34.8 * scale),
                    control2: CGPoint(x: ox + 43.7 * scale, y: oy + 33.6 * scale)
                )
                tri.addLine(to: CGPoint(x: ox + 62.6 * scale, y: oy + 45.9 * scale))
                tri.addCurve(
                    to: CGPoint(x: ox + 62.6 * scale, y: oy + 50.1 * scale),
                    control1: CGPoint(x: ox + 64.1 * scale, y: oy + 46.9 * scale),
                    control2: CGPoint(x: ox + 64.1 * scale, y: oy + 49.1 * scale)
                )
                tri.addLine(to: CGPoint(x: ox + 45.4 * scale, y: oy + 61.3 * scale))
                tri.addCurve(
                    to: CGPoint(x: ox + 41.5 * scale, y: oy + 59.2 * scale),
                    control1: CGPoint(x: ox + 43.7 * scale, y: oy + 62.4 * scale),
                    control2: CGPoint(x: ox + 41.5 * scale, y: oy + 61.2 * scale)
                )
                tri.closeSubpath()
                ctx.fill(tri, with: .color(MuseTheme.textPrimary))
            }
            .padding(showTile ? size * 0.08 : 0)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Brand wordmark lockup combining the Tri-Media Lens mark with "muse 360".
struct Muse360Lockup: View {
    var markSize: CGFloat = 28
    var fontSize: CGFloat = 20
    var showTile: Bool = true

    var body: some View {
        HStack(spacing: markSize * 0.34) {
            MuseLogoMark(size: markSize, showTile: showTile)
            HStack(spacing: 3) {
                Text("muse")
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .foregroundStyle(MuseTheme.textPrimary)
                Text("360")
                    .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                    .foregroundStyle(MuseTheme.spectrumGradient)
            }
        }
    }
}

/// Layered cool obsidian ambient canvas with subtle Tri-Media radial glow washes.
struct MuseAmbientBackdrop: View {
    var intensity: Double = 1.0

    var body: some View {
        ZStack {
            MuseTheme.bgBase
            RadialGradient(
                colors: [MuseTheme.moviesCyan.opacity(0.14 * intensity), .clear],
                center: .topLeading,
                startRadius: 20,
                endRadius: 380
            )
            RadialGradient(
                colors: [MuseTheme.tvIndigo.opacity(0.13 * intensity), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 420
            )
            RadialGradient(
                colors: [MuseTheme.musicViolet.opacity(0.08 * intensity), .clear],
                center: .bottomTrailing,
                startRadius: 30,
                endRadius: 360
            )
        }
        .ignoresSafeArea()
    }
}

struct MuseCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 16
    var accent: Color? = nil

    func body(content: Content) -> some View {
        content
            .background(
                MuseTheme.cardSurfaceGradient,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        accent.map { LinearGradient(colors: [$0.opacity(0.45), $0.opacity(0.16)], startPoint: .top, endPoint: .bottom) }
                            ?? MuseTheme.specularRim,
                        lineWidth: 1
                    )
            )
    }
}

extension View {
    func museCard(cornerRadius: CGFloat = 16, accent: Color? = nil) -> some View {
        modifier(MuseCardModifier(cornerRadius: cornerRadius, accent: accent))
    }
}

struct PosterImageView: View {
    let url: URL?
    let title: String
    var cornerRadius: CGFloat = 12

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [MuseTheme.highlight, MuseTheme.surface],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(MuseTheme.specularRim, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.38), radius: 8, y: 4)
    }

    private var placeholder: some View {
        VStack(spacing: 6) {
            Image(systemName: "film")
                .font(.title3)
                .foregroundStyle(MuseTheme.moviesCyan.opacity(0.65))
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(MuseTheme.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)
        }
    }
}
