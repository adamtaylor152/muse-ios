import Foundation
#if canImport(ActivityKit)
import ActivityKit

public struct DownloadActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var progress: Double
        public var statusText: String
        public var activeCount: Int
        public var etaSeconds: Int?

        public init(progress: Double, statusText: String, activeCount: Int, etaSeconds: Int? = nil) {
            self.progress = progress
            self.statusText = statusText
            self.activeCount = activeCount
            self.etaSeconds = etaSeconds
        }
    }

    public var title: String
    public var clientName: String

    public init(title: String, clientName: String) {
        self.title = title
        self.clientName = clientName
    }
}
#endif

public struct Muse360WidgetSummary: Codable, Sendable {
    public let serverName: String
    public let activeDownloads: Int
    public let topDownloadTitle: String?
    public let topDownloadProgress: Double
    public let droppingTodayCount: Int
    public let pendingRequests: Int
    public let updatedAt: Date

    public static let placeholder = Muse360WidgetSummary(
        serverName: "Home Muse 360",
        activeDownloads: 1,
        topDownloadTitle: "Severance · S02E01",
        topDownloadProgress: 0.64,
        droppingTodayCount: 2,
        pendingRequests: 1,
        updatedAt: Date()
    )
}

public enum Muse360WidgetBridge {
    private static let key = "muse360.widget.summary.v1"

    public static func save(_ summary: Muse360WidgetSummary) {
        guard let data = try? JSONEncoder().encode(summary) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    public static func load() -> Muse360WidgetSummary {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(Muse360WidgetSummary.self, from: data)
        else { return .placeholder }
        return decoded
    }
}
