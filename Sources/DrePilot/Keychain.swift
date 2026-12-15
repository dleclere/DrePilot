import Foundation
import Security
import ThermalCore

protocol SessionStore {
    func read() throws -> Session?
    func save(_ session: Session) throws
    func clear() throws
}

extension SessionStore {
    /// macOS can wait on a user confirmation for a previously saved session.
    /// Run the synchronous Keychain call off the main event loop.
    func restoreToken() async throws -> Session? {
        try await Task.detached(priority: .userInitiated) { try self.read() }.value
    }
}

struct Keychain: SessionStore {
    var account = "Dreo Open API"
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         // The service and app identifier remain stable so upgrades can restore saved sessions.
         kSecAttrService as String: "local.hearth.dreo.session",
         kSecAttrAccount as String: account]
    }
    private struct KeyError: Error {}
    func read() throws -> Session? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let raw = String(data: data, encoding: .utf8) else { throw KeyError() }
        return try Session(raw)
    }
    func save(_ session: Session) throws {
        var item = query
        item[kSecValueData as String] = Data(session.raw.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        try clear()
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw KeyError() }
    }
    func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeyError() }
    }
}
