import Foundation
import Security

public struct KeyPassphraseStore {
    private let service = "com.cpheinrich.SimpleGPG.key-passphrase"
    private let accessGroup = "D495224G8R.com.cpheinrich.SimpleGPG"

    public init() {}

    private func query(_ fingerprint: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: fingerprint.uppercased(),
         kSecUseDataProtectionKeychain as String: true,
         kSecAttrAccessGroup as String: accessGroup]
    }

    public func read(_ fingerprint: String) throws -> String? {
        var request = query(fingerprint)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let text = String(data: data, encoding: .utf8) else {
            throw VaultStoreError.keychain(status == errSecSuccess ? errSecDecode : status)
        }
        return text
    }

    public func save(_ passphrase: String, for fingerprint: String) throws {
        guard !passphrase.isEmpty else { throw GPGError.failed("An empty passphrase cannot be cached.") }
        let data = Data(passphrase.utf8)
        let base = query(fingerprint)
        let status = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw VaultStoreError.keychain(status) }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw VaultStoreError.keychain(addStatus) }
    }

    public func remove(_ fingerprint: String) throws {
        let status = SecItemDelete(query(fingerprint) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw VaultStoreError.keychain(status)
        }
    }

    public func removeAll() throws {
        let request: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                      kSecAttrService as String: service,
                                      kSecUseDataProtectionKeychain as String: true,
                                      kSecAttrAccessGroup as String: accessGroup]
        let status = SecItemDelete(request as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw VaultStoreError.keychain(status)
        }
    }
}
