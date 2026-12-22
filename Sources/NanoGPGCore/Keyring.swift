import Foundation
import Darwin

public enum Keyring {
    public static func location(_ input: String, folder: Bool) throws -> URL {
        let path = (input.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard path.hasPrefix("/") else { throw GPGError.failed("Enter a full path or start with ~/.") }
        let url = URL(fileURLWithPath: path)
        let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
        if folder {
            guard info.isDirectory == true, looksLikeHome(url) else {
                throw GPGError.failed("Choose the GnuPG folder that contains private-keys-v1.d, usually ~/.gnupg.")
            }
        } else {
            guard info.isRegularFile == true, !url.pathComponents.contains("private-keys-v1.d") else {
                throw GPGError.failed("Choose an exported private key backup. For internal .key files, select the enclosing GnuPG keyring instead.")
            }
        }
        return url
    }

    public static func looksLikeHome(_ url: URL) -> Bool {
        ["private-keys-v1.d", "pubring.kbx", "pubring.gpg", "public-keys.d/pubring.db"].contains {
            FileManager.default.fileExists(atPath: url.appendingPathComponent($0).path)
        }
    }

    public static func needsKeyboxd(_ url: URL) -> Bool {
        let config = url.appendingPathComponent("common.conf")
        guard let contents = try? String(contentsOf: config, encoding: .utf8) else { return false }
        return contents.split(whereSeparator: \.isNewline).contains {
            $0.split(whereSeparator: \.isWhitespace).first == "use-keyboxd"
        }
    }

    #if !APP_STORE
    public static func installedGPG(paths: [String] = ["/opt/homebrew/bin/gpg", "/usr/local/bin/gpg"]) -> URL? {
        for path in paths {
            let binary = URL(fileURLWithPath: path)
            let prefix = binary.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
            let helper = prefix.appendingPathComponent("libexec/keyboxd")
            if [binary, helper].allSatisfy({ FileManager.default.isExecutableFile(atPath: $0.path) &&
                (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }) {
                return binary
            }
        }
        return nil
    }
    #endif

    public static func selection(_ fingerprints: [String], preferred: String) -> String {
        if fingerprints.contains(preferred) { return preferred }
        return fingerprints.count == 1 ? fingerprints[0] : ""
    }

    // A running keyboxd normally holds this lock. Only interpret it after GPG reports contention.
    static func lockHelp(_ diagnostic: String, home: URL) -> String? {
        guard diagnostic.contains("waiting for lock") || diagnostic.contains("database is locked") ||
                (diagnostic.contains("database_open") && diagnostic.contains("lock")) else { return nil }
        let busy = "The GnuPG keyring is busy. Close other GPG apps, wait, then retry. Leave active locks in place."
        let file = home.appendingPathComponent("public-keys.d/pubring.db.lock")
        guard diagnostic.contains("database_open"),
              let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, (info.fileSize ?? Int.max) < 1024,
              let contents = try? String(contentsOf: file, encoding: .utf8) else { return busy }
        let fields = contents.split(whereSeparator: \.isWhitespace)
        guard fields.count == 2, let pid = pid_t(fields[0]), pid > 1,
              diagnostic.contains("held by \(pid))") else { return busy }
        let local = fields[1] == ProcessInfo.processInfo.hostName
        if local && (kill(pid, 0) == 0 || errno != ESRCH) { return busy }
        let reason = local ? "Process \(pid) has stopped." :
            "The lock names another host (PID \(pid)). This can happen after a Mac is renamed."
        return """
        The keyring lock may be stale. \(reason)

        Quit GPG apps and restart your Mac. If this persists, verify the keyring is local and unused on every host. If unsure, leave it in place and contact support.

        Only after confirming it is unused, rename pubring.db.lock to pubring.db.lock.backup in this Finder folder (⇧⌘G), then retry:
        \(file.deletingLastPathComponent().path)
        """
    }
}
