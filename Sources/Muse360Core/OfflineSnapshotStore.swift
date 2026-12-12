import Foundation

public final class OfflineSnapshotStore: Sendable {
    private let fileURL: URL

    public init(directory: URL? = nil, filename: String = "muse360-snapshot.json") {
        if let directory {
            self.fileURL = directory.appendingPathComponent(filename)
        } else {
            let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.fileURL = base.appendingPathComponent(filename)
        }
    }

    public func load() -> AppOfflineSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(AppOfflineSnapshot.self, from: data)
    }

    public func save(_ snapshot: AppOfflineSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic])
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
