import Foundation
import Security

/// Minimal keychain storage for the asmr.one bearer token.
enum Keychain {
    private static let service = "com.asmrer.app"
    /// Previous bundle identifier; only read once to migrate the saved login.
    private static let legacyService = "com.lisentme.app"
    private static let account = "asmr-one-token"

    @discardableResult
    static func save(_ token: String) -> Bool {
        save(token, service: service)
    }

    @discardableResult
    private static func save(_ token: String, service: String) -> Bool {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    static func load() -> String? {
        if let token = load(service: service) { return token }
        // Migrate a token stored under the previous app identity.
        guard let token = load(service: legacyService) else { return nil }
        if save(token) { delete(service: legacyService) }
        return token
    }

    private static func load(service: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete() {
        delete(service: service)
    }

    private static func delete(service: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
