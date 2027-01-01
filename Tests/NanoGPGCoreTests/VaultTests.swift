import CryptoKit
import Foundation
import XCTest
@testable import NanoGPGCore

final class VaultTests: XCTestCase {
    func testVaultIsEncryptedAndRoundTrips() throws {
        let key = SymmetricKey(size: .bits256)
        var vault = Vault()
        vault.messages = [SavedMessage(title: "Reusable", body: "private example text")]
        vault.recipients = [Recipient(name: "Someone", fingerprint: String(repeating: "A", count: 40),
                                      publicKey: "public example text")]
        let sealed = try VaultCodec.seal(vault, using: key)
        XCTAssertFalse(String(decoding: sealed, as: UTF8.self).contains("private example text"))
        XCTAssertEqual(try VaultCodec.open(sealed, using: key), vault)
        XCTAssertThrowsError(try VaultCodec.open(sealed, using: SymmetricKey(size: .bits256)))
    }

    func testExistingDestinationVaultCannotBeOverwritten() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let old = root.appendingPathComponent("old")
        let target = root.appendingPathComponent("new")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let existing = Data("existing vault".utf8)
        try existing.write(to: target.appendingPathComponent("vault.enc"))
        XCTAssertThrowsError(try VaultStore.relocateVault(from: old, to: target))
        XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent("vault.enc")), existing)
    }

    func testSelectedFolderBookmarkRoundTrips() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let bookmark = try ResourceBookmark.make(for: folder)
        XCTAssertEqual(ResourceBookmark.resolve(bookmark)?.resolvingSymlinksInPath().path,
                       folder.resolvingSymlinksInPath().path)
    }

    func testRecipientIdentityMatchingRejectsSubstringCollisions() {
        XCTAssertTrue(GPGService.uid("Bob <bob@invalid.test>", matches: "Bob"))
        XCTAssertFalse(GPGService.uid("Bobby <bobby@invalid.test>", matches: "Bob"))
        XCTAssertTrue(GPGService.uid("Bob <bob@invalid.test>", matches: "bob@invalid.test"))
        XCTAssertFalse(GPGService.uid("Bobby <bob@invalid.test.evil>", matches: "bob@invalid.test"))
    }

    func testGPGEncryptDecryptRoundTripWithDisposableKey() throws {
        let gpg = GPGService()
        guard FileManager.default.isExecutableFile(atPath: gpg.executable.path) else {
            throw XCTSkip("GnuPG is not installed on this runner")
        }
        // GnuPG's agent uses a Unix socket; the system temporary directory can make its path too long.
        let home = URL(fileURLWithPath: "/private/tmp/sggpg-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: home) }
        let oldHome = getenv("GNUPGHOME").map { String(cString: $0) }
        setenv("GNUPGHOME", home.path, 1)
        defer {
            if let oldHome { setenv("GNUPGHOME", oldHome, 1) } else { unsetenv("GNUPGHOME") }
        }
        let process = Process()
        process.executableURL = gpg.executable
        process.arguments = ["--batch", "--pinentry-mode", "loopback", "--passphrase", "",
                             "--quick-generate-key", "Nano GPG Test",
                             "default", "default", "0"]
        process.standardOutput = FileHandle.nullDevice
        let stderr = Pipe()
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()
        let errorText = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(process.terminationStatus, 0, errorText)
        guard process.terminationStatus == 0 else { return }
        let fingerprint = try XCTUnwrap(gpg.secretKeys().first?.fingerprint)
        let key = try gpg.exportPublicKey(fingerprint: fingerprint)
        XCTAssertTrue(try gpg.key(key, matches: "Nano GPG Test"))
        XCTAssertFalse(try gpg.key(key, matches: "Unrelated"))
        let recipient = Recipient(name: "Test", fingerprint: fingerprint, publicKey: key)
        var vault = Vault()
        let original = Recipient(name: "Target", fingerprint: String(repeating: "0", count: 40), publicKey: "old")
        vault.recipients = [original]
        let updated = try vault.replacingKey(for: original, with: key, using: gpg)
        XCTAssertEqual(updated.recipients.map(\.id), [original.id])
        XCTAssertEqual(updated.recipients.first?.name, original.name)
        XCTAssertEqual(updated.recipients.first?.fingerprint, fingerprint)
        XCTAssertEqual(updated.recipients.first?.publicKey, key)
        XCTAssertThrowsError(try updated.replacingKey(for: original, with: key, using: gpg))
        XCTAssertThrowsError(try vault.replacingKey(for: original, with: "invalid", using: gpg))
        vault.recipients.append(recipient)
        XCTAssertThrowsError(try vault.replacingKey(for: original, with: key, using: gpg))
        XCTAssertEqual(vault.recipients, [original, recipient])
        let ciphertext = try gpg.encrypt("round trip message", for: updated.recipients[0])
        XCTAssertTrue(ciphertext.hasPrefix("-----BEGIN PGP MESSAGE-----"))
        XCTAssertEqual(try gpg.decrypt(ciphertext, using: fingerprint), "round trip message")
    }

    func testGPGKeyCreationAndEditingWithDisposableKeyring() throws {
        let gpg = GPGService()
        guard FileManager.default.isExecutableFile(atPath: gpg.executable.path) else {
            throw XCTSkip("GnuPG is not available on this runner")
        }
        let home = URL(fileURLWithPath: "/private/tmp/sggpg-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: home) }
        let oldHome = getenv("GNUPGHOME").map { String(cString: $0) }
        setenv("GNUPGHOME", home.path, 1)
        defer {
            if let oldHome { setenv("GNUPGHOME", oldHome, 1) } else { unsetenv("GNUPGHOME") }
        }
        let fingerprint = try gpg.generateKey(name: "First Name", email: "first@example.test",
                                              expiration: "1y", passphrase: "old-test-passphrase")
        XCTAssertEqual(try gpg.primaryUID(fingerprint: fingerprint), "First Name <first@example.test>")
        XCTAssertThrowsError(try gpg.verifyPassphrase(fingerprint: fingerprint, passphrase: "incorrect"))
        try gpg.verifyPassphrase(fingerprint: fingerprint, passphrase: "old-test-passphrase")
        try gpg.editIdentity(fingerprint: fingerprint, oldUID: "First Name <first@example.test>",
                             name: "Second Name", email: "second@example.test", passphrase: "old-test-passphrase")
        XCTAssertEqual(try gpg.primaryUID(fingerprint: fingerprint), "Second Name <second@example.test>")
        try gpg.setExpiration(fingerprint: fingerprint, expiration: "2y", passphrase: "old-test-passphrase")
        XCTAssertGreaterThan(try XCTUnwrap(gpg.expirationDate(fingerprint: fingerprint)).timeIntervalSinceNow,
                             600 * 24 * 60 * 60)
        try gpg.changePassphrase(fingerprint: fingerprint, old: "old-test-passphrase", new: "new-test-passphrase")
        let stopAgent = Process()
        stopAgent.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/gpgconf")
        stopAgent.arguments = ["--homedir", home.path, "--kill", "gpg-agent"]
        if FileManager.default.isExecutableFile(atPath: stopAgent.executableURL!.path) {
            try stopAgent.run()
            stopAgent.waitUntilExit()
        }
        try gpg.verifyPassphrase(fingerprint: fingerprint, passphrase: "new-test-passphrase")
        XCTAssertThrowsError(try gpg.verifyPassphrase(fingerprint: fingerprint, passphrase: "old-test-passphrase"))
        let backup = try gpg.exportSecretKey(fingerprint: fingerprint, passphrase: "new-test-passphrase")
        let importedHome = URL(fileURLWithPath: "/private/tmp/sggpg-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: importedHome, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: importedHome) }
        setenv("GNUPGHOME", importedHome.path, 1)
        XCTAssertThrowsError(try gpg.importSecretKey(backup + backup))
        XCTAssertEqual(try gpg.importSecretKey(backup), fingerprint)
        let publicKey = try gpg.exportPublicKey(fingerprint: fingerprint)
        let recipient = Recipient(name: "Imported", fingerprint: fingerprint, publicKey: publicKey)
        let ciphertext = try gpg.encrypt("after import", for: recipient)
        XCTAssertEqual(try gpg.decrypt(ciphertext, using: fingerprint, passphrase: "new-test-passphrase"),
                       "after import")
        _ = try? gpg.decrypt(ciphertext, using: fingerprint, passphrase: "wrong-test-passphrase")
        XCTAssertThrowsError(try gpg.verifyPassphrase(fingerprint: fingerprint,
                                                      passphrase: "wrong-test-passphrase"))
    }
}
