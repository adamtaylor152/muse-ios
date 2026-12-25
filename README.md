# Muse 360 for iOS & iPadOS

Native Swift 6 / SwiftUI media management companion app for [Muse 360](https://github.com/adamtaylor152/muse) — covering **Movies, TV Shows, Discover & Household Requests, Live Download Queue, Upcoming Calendar, Dropping Today Alerts, and System Health**.

> Looking for the dedicated lossless music streaming, CarPlay, and Apple Watch app? See [`adamtaylor152/muse-music-ios`](https://github.com/adamtaylor152/muse-music-ios) — kept cleanly separate from media management per ADR-009.

## Architecture

- **Pure Native Swift 6 + SwiftUI** (`iOS 17+` / `iPadOS 17+`, strict concurrency enabled).
- **`Muse360Core` SwiftPM Library:** Typed `Sendable` `Codable` contracts matching Muse 360's REST API, Keychain session storage, dual LAN/WAN server routing with silent rotating Bearer/Refresh token renewal, and Cloudflare R2 Edge 2.0 WebP poster URL rewriting.
- **Tri-Media Lens Design System:** Cool obsidian surfaces (`#050509` / `#0C0C14` / `#13131F`) with spectrum accents (`#64D2FF` Cyan for Movies, `#7D7AFF` Indigo for TV, `#BF5AF2` Violet for Music).
- **Golden Fixture Contract Tests:** Verified in `swift test` against live Muse 360 server response schemas (`Fixtures/*.json`).

## Milestone 1 Capabilities

1. **Dual LAN/WAN Discovery & Pairing:** Auto-discovers your Muse 360 server (`GET /api/v1/music/discovery`), supports single-use QR pairing codes (`muse360://pair?...`) or local username/password sign-in, and prefers LAN when home with seamless WAN failover.
2. **Home Cinema Dashboard:** Live server route badge, library/queue/request KPIs, **Dropping Today** household release alerts, active download progress cards, and recently added poster rails.
3. **Movies & TV Library + Title Detail:** Adaptive poster grid with search and status filters (`Available`, `Wanted`), plus full Title Detail with synopsis, monitoring toggle, one-tap indexer search, files on disk, and episode checklists.
4. **Discover & Household Requests:** Live TMDB multi-search and trending shelves with one-tap **Add to Library** or **Request**, plus household requests with `+1` upvote and Admin **Approve / Decline**.
5. **Live Activity Queue, Calendar & System Health:** Real-time download progress with Retry/Cancel, upcoming episode/movie calendar, disk storage runway meters, indexer/client status, and manual background task triggers.

## Apple TV

`MuseTV` is the Apple TV app (`tvOS 18+`, Apple TV HD and later). It plays what is in your libraries and does nothing else.

- **Sign in** by approving a short code from your phone or a browser, then choose who is watching, with a PIN where one is set.
- **Home, Library and Search**, with pages for films, shows and episodes.
- **The system player** with sound, subtitle and quality choices, chapters, preview pictures while scrubbing, skip intro, resume and the next episode. The app tells the server what this Apple TV can play, and the server converts the rest.

How it plays: `StreamGateway` in `Muse360Core` is a small web server inside the app, open to this device only, behind a random key. The player reads from it and it reads from Muse, so sign-in tokens stay out of the player, subtitles and preview pictures become ordinary tracks, and only the certificate learned at pairing has to be trusted in one place.

## Building & Testing Locally

```bash
# Run SwiftPM unit & golden contract tests
swift test

# Generate Muse360.xcodeproj with XcodeGen and build for iOS Simulator
brew install xcodegen
xcodegen generate
xcodebuild -project Muse360.xcodeproj -scheme Muse360 \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build

# The Apple TV app
xcodebuild -project Muse360.xcodeproj -scheme MuseTV \
  -destination 'generic/platform=tvOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build

# Optional: play from a real server you run yourself
MUSE_TEST_SERVER=http://127.0.0.1:4000 MUSE_TEST_USER=... MUSE_TEST_PASSWORD=... swift test --filter Live
```

## License

[PolyForm Noncommercial License 1.0.0](./LICENSE)
