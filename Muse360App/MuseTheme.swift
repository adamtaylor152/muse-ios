import SwiftUI

/// Tri-Media Lens Obsidian Design System (ADR-005).
enum MuseTheme {
    static let bgBase = Color(red: 5 / 255, green: 5 / 255, blue: 9 / 255)         // #050509
    static let surface = Color(red: 12 / 255, green: 12 / 255, blue: 20 / 255)     // #0C0C14
    static let elevated = Color(red: 19 / 255, green: 19 / 255, blue: 31 / 255)    // #13131F
    static let stroke = Color.white.opacity(0.08)

    static let moviesCyan = Color(red: 100 / 255, green: 210 / 255, blue: 255 / 255) // #64D2FF
    static let tvIndigo = Color(red: 125 / 255, green: 122 / 255, blue: 255 / 255)   // #7D7AFF
    static let musicViolet = Color(red: 191 / 255, green: 90 / 255, blue: 242 / 255) // #BF5AF2
    static let success = Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
    static let warning = Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255)
    static let danger = Color(red: 248 / 255, green: 113 / 255, blue: 113 / 255)

    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.66)

    static let spectrumGradient = LinearGradient(
        colors: [moviesCyan, tvIndigo, musicViolet],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static func formatBytes(_ bytes: Double?) -> String {
        guard let bytes, bytes > 0 else { return "—" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }
}

struct PosterImageView: View {
    let url: URL?
    let title: String
    var cornerRadius: CGFloat = 12

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(MuseTheme.elevated)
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
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(MuseTheme.stroke, lineWidth: 1)
        )
    }

    private var placeholder: some View {
        VStack(spacing: 6) {
            Image(systemName: "film")
                .font(.title3)
                .foregroundStyle(MuseTheme.textSecondary)
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(MuseTheme.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)
        }
    }
}
