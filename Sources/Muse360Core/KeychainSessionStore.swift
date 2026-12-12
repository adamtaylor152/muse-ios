import Foundation
#if canImport(Security)
import Security
#endif

public protocol SessionStoring: Sendable {
    func load() -> StoredServerSession?
    func save(_ session: StoredServerSession) throws
    func clear()
}

public final class InMemorySessionStore: SessionStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var session: StoredServerSession?

    public init(initial: StoredServerSession? = nil) {
        self.session = initial
    }

    public func load() -> StoredServerSession? {
        lock.lock()
        defer { lock.unlock() }
        return session
    }

    public func save(_ session: StoredServerSession) throws {
        lock.lock()
        defer { lock.unlock() }
        self.session = session
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        self.session = nil
    }
}

#if canImport(Security)
public final class KeychainSessionStore: SessionStoring, Sendable {
    private let service: String
    private let account: String

    public init(service: String = "com.muse360.app.session", account: String = "activeServer") {
        self.service = service
        self.account = account
    }

    public func load() -> StoredServerSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(StoredServerSession.self, from: data)
    }

    public func save(_ session: StoredServerSession) throws {
        let data = try JSONEncoder().encode(session)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: "Muse360Keychain", code: Int(status))
        }
    }

    public func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
#endif
