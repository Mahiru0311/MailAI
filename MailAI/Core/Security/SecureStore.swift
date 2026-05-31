import Foundation
import Security

enum SecureStoreKey: String {
    case emailPassword = "email_password"
    case gmailRefreshToken = "gmail_refresh_token"
    case gmailAccessToken = "gmail_access_token"
    case openAIAPIKey = "openai_api_key"
    case anthropicAPIKey = "anthropic_api_key"
}

final class SecureStore {
    static let shared = SecureStore()

    private init() {}

    private var service: String {
        if let overrideService = ProcessInfo.processInfo.environment["MAILAI_SECURESTORE_SERVICE"],
           !overrideService.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return overrideService
        }
        return Bundle.main.bundleIdentifier ?? "com.mailai.app"
    }

    func set(_ value: String, for key: SecureStoreKey) throws {
        let data = Data(value.utf8)
        let query = baseQuery(for: key)

        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecSuccess {
            let attributes: [String: Any] = [
                kSecValueData as String: data
            ]
            let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            guard updateStatus == errSecSuccess else {
                throw SecureStoreError.unexpectedStatus(updateStatus)
            }
            return
        }

        guard status == errSecItemNotFound else {
            throw SecureStoreError.unexpectedStatus(status)
        }

        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let addStatus = SecItemAdd(item as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw SecureStoreError.unexpectedStatus(addStatus)
        }
    }

    func string(for key: SecureStoreKey) -> String? {
        var query = baseQuery(for: key)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }

        return value
    }

    func removeValue(for key: SecureStoreKey) {
        let status = SecItemDelete(baseQuery(for: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            return
        }
    }

    func migrateLegacyValues() {
        migrateLegacyValue(from: ["email_password"], to: .emailPassword)
        migrateLegacyValue(from: ["gmail_refresh_token", "google_refresh_token"], to: .gmailRefreshToken)
        migrateLegacyValue(from: ["gmail_access_token", "google_access_token"], to: .gmailAccessToken)
        migrateLegacyValue(from: ["openaiApiKey"], to: .openAIAPIKey)
        migrateLegacyValue(from: ["anthropicApiKey"], to: .anthropicAPIKey)
    }

    private func migrateLegacyValue(from legacyKeys: [String], to secureKey: SecureStoreKey) {
        if string(for: secureKey) != nil {
            legacyKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            return
        }

        guard let legacyKey = legacyKeys.first(where: {
            guard let value = UserDefaults.standard.string(forKey: $0) else { return false }
            return !value.isEmpty
        }),
        let legacyValue = UserDefaults.standard.string(forKey: legacyKey) else {
            return
        }

        do {
            try set(legacyValue, for: secureKey)
            legacyKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        } catch {
            return
        }
    }

    private func baseQuery(for key: SecureStoreKey) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
    }
}

enum SecureStoreError: Error {
    case unexpectedStatus(OSStatus)
}
