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

    private var fallbackKey: String { "\(service).\(account)" }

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
        if status == errSecSuccess, let data = result as? Data {
            return try? JSONDecoder().decode(StoredServerSession.self, from: data)
        }
        #if targetEnvironment(simulator)
        if status == errSecMissingEntitlement || status == errSecItemNotFound,
           let data = UserDefaults.standard.data(forKey: fallbackKey) {
            return try? JSONDecoder().decode(StoredServerSession.self, from: data)
        }
        #endif
        return nil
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
        if status == errSecSuccess {
            return
        }
        #if targetEnvironment(simulator)
        if status == errSecMissingEntitlement {
            UserDefaults.standard.set(data, forKey: fallbackKey)
            return
        }
        #endif
        throw NSError(domain: "Muse360Keychain", code: Int(status))
    }

    public func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        #if targetEnvironment(simulator)
        UserDefaults.standard.removeObject(forKey: fallbackKey)
        #endif
    }
}
#endif
