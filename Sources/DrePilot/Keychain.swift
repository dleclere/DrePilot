import Foundation
import Security
import ThermalCore

protocol SessionStore {
    func read() throws -> Session?
    func save(_ session: Session) throws
    func clear() throws
}

extension SessionStore {
    func persist(_ session: Session) async throws {
        try await Task.detached(priority: .userInitiated) { try self.save(session) }.value
    }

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
    enum KeyError: Error {
        case temporarilyUnavailable, denied
        init(_ status: OSStatus) {
            self = [errSecInteractionNotAllowed, errSecNotAvailable].contains(status) ? .temporarilyUnavailable : .denied
        }
    }
    func read() throws -> Session? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let raw = String(data: data, encoding: .utf8) else { throw KeyError(status) }
        return try Session(raw)
    }
    func save(_ session: Session) throws {
        // Preserve the existing item's access control and its last good value
        // if the update fails. Never delete a token in order to replace it.
        let data = [kSecValueData as String: Data(session.raw.utf8)]
        let status = SecItemUpdate(query as CFDictionary, data as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeyError(status) }
        var item = query
        item[kSecValueData as String] = Data(session.raw.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { throw KeyError(added) }
    }
    func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeyError(status) }
    }
}
