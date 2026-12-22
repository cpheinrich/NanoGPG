import Foundation

public enum GPGError: LocalizedError {
    case unavailable
    case failed(String)
    case invalidPublicKey
    case invalidOutput

    public var errorDescription: String? {
        switch self {
        case .unavailable:
            #if APP_STORE
            return "GnuPG is unavailable. Reinstall Nano GPG."
            #else
            return "GnuPG is unavailable. Reinstall Nano GPG or choose a GPG executable in Settings."
            #endif
        case .failed(let reason): return reason
        case .invalidPublicKey: return "The selected text is not one valid OpenPGP public key."
        case .invalidOutput: return "GnuPG returned unexpected output."
        }
    }
}

public final class GPGService {
    public static let executablePreference = "gpgExecutable"
    public static let executableBookmarkPreference = "gpgExecutableBookmark"
    public static let homeBookmarkPreference = "gpgHomeBookmark"
    public static let bundledGPGPath = "Contents/Helpers/GnuPG/arm64/bin/gpg"

    private var trialHome: URL?
    private var trialExecutable: URL?

    public init() {}

    public var executable: URL {
        #if !APP_STORE
        if let trialExecutable { return trialExecutable }
        if let bookmarked = Self.bookmarkedURL(for: Self.executableBookmarkPreference) { return bookmarked }
        // Older versions silently saved a Homebrew path without a user-selected bookmark.
        if UserDefaults.standard.data(forKey: Self.executableBookmarkPreference) != nil,
           let saved = UserDefaults.standard.string(forKey: Self.executablePreference), !saved.isEmpty {
            return URL(fileURLWithPath: saved)
        }
        #endif
        let bundled = Bundle.main.bundleURL.appendingPathComponent(Self.bundledGPGPath)
        #if !APP_STORE
        if FileManager.default.isExecutableFile(atPath: bundled.path) { return bundled }
        if Bundle.main.bundleURL.pathExtension == "app" { return bundled }
        for path in ["/opt/homebrew/bin/gpg", "/usr/local/bin/gpg", "/usr/bin/gpg"] {
            if FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        #endif
        return bundled
    }

    public static func chooseExecutable(_ url: URL) throws {
        let bookmark = try ResourceBookmark.make(for: url)
        UserDefaults.standard.set(bookmark, forKey: executableBookmarkPreference)
        UserDefaults.standard.set(url.path, forKey: executablePreference)
    }

    // Probe the requested pair before changing either saved preference.
    public static func openHome(_ url: URL, executable: URL? = nil) throws -> [(fingerprint: String, label: String)] {
        let probe = GPGService()
        probe.trialHome = url
        #if !APP_STORE
        probe.trialExecutable = executable
        if let executable, Keyring.installedGPG(paths: [executable.path]) == nil {
            throw GPGError.failed("Choose an installation of GnuPG that includes keyboxd.")
        }
        #endif
        let keys = try probe.secretKeys()
        try chooseHome(url, executable: executable)
        return keys
    }

    public static func chooseHome(_ url: URL, executable: URL? = nil) throws {
        let bookmark = try ResourceBookmark.make(for: url)
        #if !APP_STORE
        if let executable { try chooseExecutable(executable) }
        #endif
        UserDefaults.standard.set(bookmark, forKey: homeBookmarkPreference)
    }

    public static func bookmarkedURL(for preference: String) -> URL? {
        guard let data = UserDefaults.standard.data(forKey: preference) else { return nil }
        return ResourceBookmark.resolve(data)
    }

    public var usesBundledGPG: Bool { executable.path == Bundle.main.bundleURL.appendingPathComponent(Self.bundledGPGPath).path }

    private var bundledHome: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Nano GPG/GnuPG", isDirectory: true)
    }

    public func stopBundledAgent() {
        guard usesBundledGPG,
              Self.bookmarkedURL(for: Self.homeBookmarkPreference) == nil else { return }
        let gpgconf = executable.deletingLastPathComponent().appendingPathComponent("gpgconf")
        guard FileManager.default.isExecutableFile(atPath: gpgconf.path) else { return }
        let process = Process()
        process.executableURL = gpgconf
        process.arguments = ["--homedir", bundledHome.path, "--kill", "gpg-agent"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return }
        process.waitUntilExit()
    }

    public func generateKey(name: String, email: String, expiration: String, passphrase: String) throws -> String {
        let uid = try Self.userID(name: name, email: email)
        try Self.validatePassphrase(passphrase)
        let before = Set(try secretKeys().map(\.fingerprint))
        try run(["--batch", "--pinentry-mode", "loopback", "--passphrase-fd", "0",
                 "--quick-generate-key", uid, "default", "default", expiration],
                input: Data((passphrase + "\n").utf8))
        guard let created = try secretKeys().first(where: { !before.contains($0.fingerprint) }) else {
            throw GPGError.invalidOutput
        }
        return created.fingerprint
    }

    public func importSecretKey(_ armored: Data) throws -> String {
        let text = String(decoding: armored, as: UTF8.self)
        guard armored.count <= 1_000_000,
              text.components(separatedBy: "-----BEGIN PGP PRIVATE KEY BLOCK-----").count == 2,
              text.components(separatedBy: "-----END PGP PRIVATE KEY BLOCK-----").count == 2
        else { throw GPGError.failed("Choose an armored OpenPGP private key file smaller than 1 MB.") }
        let before = Set(try secretKeys().map(\.fingerprint))
        try run(["--batch", "--import"], input: armored)
        let imported = try secretKeys().filter { !before.contains($0.fingerprint) }
        guard imported.count == 1, let fingerprint = imported.first?.fingerprint else {
            throw GPGError.failed("The file must contain one new private key. An existing key can be selected above.")
        }
        return fingerprint
    }

    public func editIdentity(fingerprint: String, oldUID: String, name: String, email: String,
                             passphrase: String) throws {
        let newUID = try Self.userID(name: name, email: email)
        guard newUID != oldUID else { return }
        try authenticated(["--quick-add-uid", fingerprint, newUID], passphrase: passphrase)
        try authenticated(["--quick-set-primary-uid", fingerprint, newUID], passphrase: passphrase)
        try authenticated(["--quick-revoke-uid", fingerprint, oldUID], passphrase: passphrase)
    }

    public func setExpiration(fingerprint: String, expiration: String, passphrase: String) throws {
        try authenticated(["--quick-set-expire", fingerprint, expiration], passphrase: passphrase)
        try authenticated(["--quick-set-expire", fingerprint, expiration, "*"], passphrase: passphrase)
    }

    public func changePassphrase(fingerprint: String, old: String, new: String) throws {
        try Self.validatePassphrase(old)
        try Self.validatePassphrase(new)
        let answers = old + "\n" + new + "\n"
        try run(["--batch", "--pinentry-mode", "loopback", "--status-fd", "2",
                 "--command-fd", "0", "--passwd", fingerprint], input: Data(answers.utf8),
                requiredStatus: "[GNUPG:] SUCCESS keyedit.passwd")
    }

    public func verifyPassphrase(fingerprint: String, passphrase: String) throws {
        try Self.validatePassphrase(passphrase)
        try run(["--dry-run", "--batch", "--pinentry-mode", "loopback", "--passphrase-fd", "0",
                 "--change-passphrase", fingerprint], input: Data((passphrase + "\n").utf8))
    }

    private func authenticated(_ command: [String], passphrase: String) throws {
        try Self.validatePassphrase(passphrase)
        try run(["--batch", "--pinentry-mode", "loopback", "--passphrase-fd", "0"] + command,
                input: Data((passphrase + "\n").utf8))
    }

    private static func userID(name: String, email: String) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !email.isEmpty, email.contains("@"),
              !name.contains("<"), !name.contains(">"), !name.contains(where: \.isNewline),
              !email.contains("<"), !email.contains(">"), !email.contains(where: \.isNewline) else {
            throw GPGError.failed("Enter a name and a valid email address.")
        }
        return "\(name) <\(email)>"
    }

    private static func validatePassphrase(_ passphrase: String) throws {
        guard !passphrase.isEmpty, passphrase.utf8.count <= 1024,
              !passphrase.contains(where: \.isNewline) else {
            throw GPGError.failed("Enter a passphrase of at most 1024 characters without line breaks.")
        }
    }

    public func primaryUID(fingerprint: String) throws -> String {
        let output = try run(["--batch", "--with-colons", "--list-keys", fingerprint])
        let lines = String(decoding: output, as: UTF8.self).split(separator: "\n")
        for line in lines {
            let fields = line.split(separator: ":", omittingEmptySubsequences: false)
            if fields.count > 9, fields[0] == "uid", fields[1] != "r" { return String(fields[9]) }
        }
        throw GPGError.invalidOutput
    }

    public func expirationDate(fingerprint: String) throws -> Date? {
        let output = try run(["--batch", "--with-colons", "--list-keys", fingerprint])
        guard let pub = String(decoding: output, as: UTF8.self).split(separator: "\n").first(where: { $0.hasPrefix("pub:") }) else {
            throw GPGError.invalidOutput
        }
        let fields = pub.split(separator: ":", omittingEmptySubsequences: false)
        guard fields.count > 6 else { throw GPGError.invalidOutput }
        guard !fields[6].isEmpty else { return nil }
        guard let seconds = TimeInterval(fields[6]) else { throw GPGError.invalidOutput }
        return Date(timeIntervalSince1970: seconds)
    }

    public func fingerprint(of publicKey: String) throws -> String {
        let armor = publicKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard armor.hasPrefix("-----BEGIN PGP PUBLIC KEY BLOCK-----"),
              armor.hasSuffix("-----END PGP PUBLIC KEY BLOCK-----"),
              !armor.contains("BEGIN PGP PRIVATE KEY BLOCK") else { throw GPGError.invalidPublicKey }
        let output = try run(["--batch", "--with-colons", "--show-keys"], input: Data(publicKey.utf8))
        let rows = String(decoding: output, as: UTF8.self).split(separator: "\n")
            .map { $0.split(separator: ":", omittingEmptySubsequences: false).map(String.init) }
        guard rows.filter({ $0.first == "pub" }).count == 1,
              let fpr = rows.first(where: { $0.first == "fpr" && $0.count > 9 })?[9],
              fpr.count == 40 || fpr.count == 64 else { throw GPGError.invalidPublicKey }
        return fpr
    }

    public func key(_ publicKey: String, matches recipientID: String) throws -> Bool {
        let fpr = try fingerprint(of: publicKey)
        let expected = recipientID.lowercased()
        if fpr.lowercased() == expected { return true }
        let output = try run(["--batch", "--with-colons", "--show-keys"], input: Data(publicKey.utf8))
        return String(decoding: output, as: UTF8.self).split(separator: "\n").contains { line in
            let fields = line.split(separator: ":", omittingEmptySubsequences: false)
            guard fields.count > 9 && fields[0] == "uid" else { return false }
            return Self.uid(String(fields[9]), matches: expected)
        }
    }

    static func uid(_ rawUID: String, matches recipientID: String) -> Bool {
        let uid = rawUID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let expected = recipientID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !expected.isEmpty else { return false }
        if expected.contains("@") { return uid == expected || uid.contains("<\(expected)>") }
        return uid.components(separatedBy: "<")[0].trimmingCharacters(in: .whitespacesAndNewlines) == expected
    }

    public func secretKeys() throws -> [(fingerprint: String, label: String)] {
        let output = try run(["--batch", "--with-colons", "--fingerprint", "--list-secret-keys"])
        var keys: [(fingerprint: String, label: String)] = []
        var pending = false
        for line in String(decoding: output, as: UTF8.self).split(separator: "\n") {
            let fields = line.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard fields.count > 9 else { continue }
            if fields[0] == "sec" { pending = true }
            else if fields[0] == "fpr" && pending {
                keys.append((fields[9], fields[9]))
                pending = false
            } else if fields[0] == "uid", !keys.isEmpty, keys[keys.count - 1].label == keys[keys.count - 1].fingerprint {
                keys[keys.count - 1].label = fields[9]
            }
        }
        return keys
    }

    public func exportPublicKey(fingerprint: String) throws -> String {
        let output = try run(["--batch", "--armor", "--export", fingerprint])
        let key = String(decoding: output, as: UTF8.self)
        guard key.hasPrefix("-----BEGIN PGP PUBLIC KEY BLOCK-----") else { throw GPGError.invalidOutput }
        return key
    }

    public func exportSecretKey(fingerprint: String, passphrase: String) throws -> Data {
        try Self.validatePassphrase(passphrase)
        let output = try run(["--batch", "--pinentry-mode", "loopback", "--passphrase-fd", "0",
                              "--armor", "--export-secret-keys", fingerprint],
                             input: Data((passphrase + "\n").utf8))
        guard String(decoding: output.prefix(80), as: UTF8.self).contains("-----BEGIN PGP PRIVATE KEY BLOCK-----")
        else { throw GPGError.invalidOutput }
        return output
    }

    public func encrypt(_ message: String, for recipient: Recipient) throws -> String {
        guard try fingerprint(of: recipient.publicKey) == recipient.fingerprint else { throw GPGError.invalidPublicKey }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nano-gpg-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let keyFile = folder.appendingPathComponent("recipient.asc")
        try Data(recipient.publicKey.utf8).write(to: keyFile, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyFile.path)
        let output = try run(["--batch", "--yes", "--trust-model", "always", "--armor",
                              "--recipient-file", keyFile.path, "--encrypt"], input: Data(message.utf8))
        let armored = String(decoding: output, as: UTF8.self)
        guard armored.hasPrefix("-----BEGIN PGP MESSAGE-----") else { throw GPGError.invalidOutput }
        return armored
    }

    public func decrypt(_ armored: String, using fingerprint: String, passphrase: String? = nil) throws -> String {
        guard !fingerprint.isEmpty else { throw GPGError.failed("Select your private key in Settings.") }
        let output: Data
        if let passphrase, !passphrase.isEmpty {
            try Self.validatePassphrase(passphrase)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nano-gpg-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = folder.appendingPathComponent("message.asc")
            try Data(armored.utf8).write(to: file, options: .atomic)
            output = try run(["--batch", "--yes", "--pinentry-mode", "loopback", "--passphrase-fd", "0",
                              "--try-secret-key", fingerprint, "--decrypt", file.path],
                             input: Data((passphrase + "\n").utf8))
        } else {
            let noPrompt = usesBundledGPG ? ["--pinentry-mode", "loopback"] : []
            output = try run(["--batch", "--yes"] + noPrompt +
                             ["--try-secret-key", fingerprint, "--decrypt"],
                             input: Data(armored.utf8))
        }
        return String(decoding: output, as: UTF8.self)
    }

    @discardableResult
    private func run(_ arguments: [String], input: Data? = nil, requiredStatus: String? = nil) throws -> Data {
        guard (input?.count ?? 0) <= 1_000_000 else {
            throw GPGError.failed("Messages larger than 1 MB are not supported.")
        }
        let scopedExecutable = trialExecutable ?? Self.bookmarkedURL(for: Self.executableBookmarkPreference)
        let scopedHome = trialHome ?? Self.bookmarkedURL(for: Self.homeBookmarkPreference)
        if scopedHome == nil && UserDefaults.standard.data(forKey: Self.homeBookmarkPreference) != nil {
            throw GPGError.failed("The saved keyring is unavailable. Choose its folder again.")
        }
        let executableAccess = scopedExecutable?.startAccessingSecurityScopedResource() ?? false
        let homeAccess = scopedHome?.startAccessingSecurityScopedResource() ?? false
        defer {
            if executableAccess { scopedExecutable?.stopAccessingSecurityScopedResource() }
            if homeAccess { scopedHome?.stopAccessingSecurityScopedResource() }
        }
        let gpgExecutable = executable
        guard FileManager.default.isExecutableFile(atPath: gpgExecutable.path) else { throw GPGError.unavailable }
        let process = Process()
        process.executableURL = gpgExecutable
        var command = arguments
        if usesBundledGPG {
            let home = scopedHome ?? bundledHome
            if scopedHome == nil {
                try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
            }
            process.environment = ProcessInfo.processInfo.environment.merging(["GNUPGHOME": home.path]) { _, new in new }
            command = ["--agent-program", gpgExecutable.deletingLastPathComponent().appendingPathComponent("gpg-agent").path] + command
        } else if let scopedHome {
            process.environment = ProcessInfo.processInfo.environment.merging(["GNUPGHOME": scopedHome.path]) { _, new in new }
        }
        // Stable diagnostics across system languages, including keyboxd lock timeouts.
        var environment = process.environment ?? ProcessInfo.processInfo.environment
        environment["LC_MESSAGES"] = "C"
        process.environment = environment
        process.arguments = command
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        let group = DispatchGroup()
        var output = Data(), errors = Data()
        group.enter()
        DispatchQueue.global().async { output = stdout.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter()
        DispatchQueue.global().async { errors = stderr.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        if let input { stdin.fileHandleForWriting.write(input) }
        try? stdin.fileHandleForWriting.close()
        let finished = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { process.waitUntilExit(); finished.signal() }
        if finished.wait(timeout: .now() + 120) == .timedOut {
            process.terminate()
            finished.wait()
            group.wait()
            throw GPGError.failed("GnuPG did not finish. Check the pinentry prompt or GnuPG agent.")
        }
        group.wait()
        guard process.terminationStatus == 0 else {
            let reason = String(decoding: errors, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let home = environment["GNUPGHOME"].map { URL(fileURLWithPath: $0) }
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gnupg")
            if let help = Keyring.lockHelp(reason, home: home) { throw GPGError.failed(help) }
            throw GPGError.failed(reason.isEmpty ? "GnuPG exited with status \(process.terminationStatus)." : String(reason.prefix(600)))
        }
        if let requiredStatus,
           !String(decoding: errors, as: UTF8.self).contains(requiredStatus) {
            throw GPGError.invalidOutput
        }
        return output
    }
}
