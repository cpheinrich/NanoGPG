import CryptoKit
import Foundation
import Security

public struct Recipient: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var fingerprint: String
    public var publicKey: String

    public init(id: UUID = UUID(), name: String, fingerprint: String, publicKey: String) {
        self.id = id
        self.name = name
        self.fingerprint = fingerprint
        self.publicKey = publicKey
    }
}

public struct SavedMessage: Codable, Identifiable, Equatable {
    public var id: UUID
    public var title: String
    public var body: String

    public init(id: UUID = UUID(), title: String, body: String) {
        self.id = id
        self.title = title
        self.body = body
    }
}

public struct Vault: Codable, Equatable {
    public var recipients: [Recipient] = []
    public var messages: [SavedMessage] = []
    public var ownFingerprint: String = ""
    public var ownPublicKey: String = ""

    public init() {}

    public func replacingKey(for original: Recipient, with key: String, using gpg: GPGService) throws -> Vault {
        guard let index = recipients.firstIndex(of: original) else {
            throw GPGError.failed("This recipient changed. Reopen the public key and try again.")
        }
        let fingerprint = try gpg.fingerprint(of: key)
        guard !recipients.contains(where: { $0.id != original.id && $0.fingerprint == fingerprint }) else {
            throw GPGError.failed("This key already belongs to another recipient.")
        }
        var updated = self
        updated.recipients[index].publicKey = key
        updated.recipients[index].fingerprint = fingerprint
        return updated
    }
}

public enum VaultCodec {
    public static func seal(_ vault: Vault, using key: SymmetricKey) throws -> Data {
        let plain = try JSONEncoder().encode(vault)
        return try AES.GCM.seal(plain, using: key).combined!
    }

    public static func open(_ data: Data, using key: SymmetricKey) throws -> Vault {
        let sealed = try AES.GCM.SealedBox(combined: data)
        return try JSONDecoder().decode(Vault.self, from: AES.GCM.open(sealed, using: key))
    }
}

public enum VaultStoreError: LocalizedError {
    case keychain(OSStatus)
    case unsafeLocation
    case conflictingVaults
    case unavailableFolder

    public var errorDescription: String? {
        switch self {
        case .keychain(let status): return "Keychain access failed (\(status))."
        case .conflictingVaults: return "Two vaults exist in the selected location. Back up both vaults and move one out of the way before reopening Nano GPG."
        case .unavailableFolder: return "The selected vault folder is unavailable. Reconnect it and reopen Nano GPG."
        case .unsafeLocation: return "Choose a folder outside source repositories and temporary directories."
        }
    }
}

public final class VaultStore {
    public static let folderPreference = "vaultFolder"
    public static let folderBookmarkPreference = "vaultFolderBookmark"
    private let service = "com.cpheinrich.SimpleGPG.vault-key"
    private let account = "vault-v3"
    private let accessGroup = "D495224G8R.com.cpheinrich.SimpleGPG"

    public init() {}

    private var bookmarkedRoot: URL? {
        if let data = UserDefaults.standard.data(forKey: Self.folderBookmarkPreference) {
            return ResourceBookmark.resolve(data)
        }
        return nil
    }

    private static let legacyName = "Simple GPG"
    private static let currentName = "Nano GPG"

    static func location(root: URL?, saved: String?) -> URL {
        if let root { return root.appendingPathComponent(currentName, isDirectory: true) }
        if let saved {
            let old = URL(fileURLWithPath: saved, isDirectory: true)
            if old.lastPathComponent != legacyName { return old }
            return old.deletingLastPathComponent().appendingPathComponent(currentName, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(currentName, isDirectory: true)
    }

    public var folder: URL {
        Self.location(root: bookmarkedRoot, saved: UserDefaults.standard.string(forKey: Self.folderPreference))
    }

    private func checkedRoot() throws -> URL? {
        let root = bookmarkedRoot
        if root == nil && UserDefaults.standard.data(forKey: Self.folderBookmarkPreference) != nil {
            throw VaultStoreError.unavailableFolder
        }
        return root
    }

    public func setFolder(_ url: URL) throws {
        let bookmark = try ResourceBookmark.make(for: url)
        let oldFolder = folder
        let oldRoot = try checkedRoot() ?? oldFolder
        let oldAccess = oldRoot.startAccessingSecurityScopedResource()
        let newAccess = url.startAccessingSecurityScopedResource()
        defer {
            if oldAccess { oldRoot.stopAccessingSecurityScopedResource() }
            if newAccess { url.stopAccessingSecurityScopedResource() }
        }
        let target = url.standardizedFileURL.resolvingSymlinksInPath()
            .appendingPathComponent(Self.currentName, isDirectory: true)
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let path = target.path
        guard path != home, !path.hasPrefix(home + "/code/"),
              !path.hasPrefix("/private/tmp/"),
              !path.hasPrefix("/tmp/") else { throw VaultStoreError.unsafeLocation }
        var cursor = target
        while cursor.path != "/" {
            if FileManager.default.fileExists(atPath: cursor.appendingPathComponent(".git").path) {
                throw VaultStoreError.unsafeLocation
            }
            cursor.deleteLastPathComponent()
        }
        if try Self.present(Self.legacyFile(for: target)) {
            throw VaultStoreError.conflictingVaults
        }
        try Self.relocateVault(from: oldFolder, to: target)
        UserDefaults.standard.set(target.path, forKey: Self.folderPreference)
        UserDefaults.standard.set(bookmark, forKey: Self.folderBookmarkPreference)
    }

    private static func legacyFile(for directory: URL) -> URL {
        directory.deletingLastPathComponent().appendingPathComponent(legacyName, isDirectory: true)
            .appendingPathComponent("vault.enc")
    }

    private static func present(_ url: URL) throws -> Bool {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { throw VaultStoreError.unsafeLocation }
            return true
        } catch CocoaError.fileReadNoSuchFile { return false }
    }

    static func relocateVault(from oldFolder: URL, to target: URL) throws {
        let old = oldFolder.appendingPathComponent("vault.enc")
        let new = target.appendingPathComponent("vault.enc")
        guard old != new else { return }
        guard try !present(new) else {
            throw CocoaError(.fileWriteFileExists)
        }
        try createDirectory(target)
        if try present(old) {
            try FileManager.default.moveItem(at: old, to: new)
        }
    }

    static func load(from directory: URL, key: () throws -> SymmetricKey) throws -> Vault {
        let current = directory.appendingPathComponent("vault.enc")
        let legacy = legacyFile(for: directory)
        let hasCurrent = try present(current)
        let hasLegacy = try directory.lastPathComponent == currentName && present(legacy)
        if hasCurrent && hasLegacy { throw VaultStoreError.conflictingVaults }
        guard hasCurrent || hasLegacy else { return Vault() }
        let source = hasCurrent ? current : legacy
        let encryptionKey = try key()
        let bytes = try Data(contentsOf: source)
        let vault = try VaultCodec.open(bytes, using: encryptionKey)
        if hasLegacy {
            // Authenticate first. A same-volume, exclusive rename preserves the encrypted bytes
            // and cannot replace a vault that appeared while the Keychain was being unlocked.
            try createDirectory(directory)
            guard renamex_np(legacy.path, current.path, UInt32(RENAME_EXCL)) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            // An older app may have saved a replacement between authentication and rename.
            // Never hand stale contents back to the editor.
            let moved = try Data(contentsOf: current)
            if moved != bytes { return try VaultCodec.open(moved, using: encryptionKey) }
        }
        return vault
    }

    public func load() throws -> Vault {
        let root = try checkedRoot()
        let access = root?.startAccessingSecurityScopedResource() ?? false
        defer { if access { root?.stopAccessingSecurityScopedResource() } }
        let saved = UserDefaults.standard.string(forKey: Self.folderPreference)
        let directory = Self.location(root: root, saved: saved)
        if root != nil || saved != nil {
            guard try directory.deletingLastPathComponent().checkResourceIsReachable() else {
                throw VaultStoreError.unavailableFolder
            }
        }
        let vault = try Self.load(from: directory) { try self.key(createIfMissing: false) }
        if saved != nil && directory.path != saved {
            UserDefaults.standard.set(directory.path, forKey: Self.folderPreference)
        }
        return vault
    }

    public func save(_ vault: Vault) throws {
        let scopedFolder = try checkedRoot() ?? folder
        let access = scopedFolder.startAccessingSecurityScopedResource()
        defer { if access { scopedFolder.stopAccessingSecurityScopedResource() } }
        let directory = folder
        try Self.createDirectory(directory)
        let file = directory.appendingPathComponent("vault.enc")
        try VaultCodec.seal(vault, using: key(createIfMissing: true)).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    private static func createDirectory(_ url: URL) throws {
        if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            throw VaultStoreError.unsafeLocation
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    private func key(createIfMissing: Bool) throws -> SymmetricKey {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account,
                                    kSecUseDataProtectionKeychain as String: true,
                                    kSecAttrAccessGroup as String: accessGroup]
        var readQuery = query
        readQuery[kSecReturnData as String] = true
        readQuery[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(readQuery as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data { return SymmetricKey(data: data) }
        if status == errSecSuccess { throw VaultStoreError.keychain(errSecDecode) }
        guard status == errSecItemNotFound else { throw VaultStoreError.keychain(status) }
        guard createIfMissing else { throw VaultStoreError.keychain(errSecItemNotFound) }

        let data = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw VaultStoreError.keychain(addStatus) }
        return SymmetricKey(data: data)
    }
}
