import CryptoKit
import Foundation
import XCTest
@testable import NanoGPGCore

final class MigrationTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let key = SymmetricKey(size: .bits256)
    private var old: URL { root.appendingPathComponent("Simple GPG/vault.enc") }
    private var folder: URL { VaultStore.location(root: root, saved: nil) }
    private var current: URL { folder.appendingPathComponent("vault.enc") }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    private func write(_ bytes: Data, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file)
    }

    func testFreshInstallAndSavedLocations() throws {
        XCTAssertEqual(VaultStore.location(root: nil, saved: nil).lastPathComponent, "Nano GPG")
        XCTAssertEqual(folder.path, root.appendingPathComponent("Nano GPG").path)
        XCTAssertEqual(VaultStore.location(root: nil, saved: old.deletingLastPathComponent().path).path, folder.path)
        XCTAssertEqual(try VaultStore.load(from: folder) { XCTFail("Unexpected Keychain lookup"); return key }, Vault())
    }

    func testMigrationPreservesCiphertextAndKeyringOnRelaunch() throws {
        var vault = Vault()
        vault.messages = [SavedMessage(title: "Test", body: "Saved before migration")]
        let bytes = try VaultCodec.seal(vault, using: key)
        let marker = folder.appendingPathComponent("GnuPG/fixture")
        try write(Data([7]), to: marker)
        try write(bytes, to: old)
        for _ in 0..<2 {
            XCTAssertEqual(try VaultStore.load(from: folder) { key }, vault)
            XCTAssertEqual(try Data(contentsOf: current), bytes)
            XCTAssertEqual(try Data(contentsOf: marker), Data([7]))
            XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        }
    }

    func testUnreadableLegacyAndConflictsPreserveOriginals() throws {
        let bytes = try VaultCodec.seal(Vault(), using: key)
        try write(bytes, to: old)
        XCTAssertThrowsError(try VaultStore.load(from: folder) { SymmetricKey(size: .bits256) })
        XCTAssertFalse(FileManager.default.fileExists(atPath: current.path))
        try write(Data([8]), to: current)
        XCTAssertThrowsError(try VaultStore.load(from: folder) { key })
        XCTAssertEqual(try Data(contentsOf: current), Data([8]))
        XCTAssertEqual(try Data(contentsOf: old), bytes)
    }

    func testSourceReplacementDuringUnlockReturnsLatestContents() throws {
        try write(VaultCodec.seal(Vault(), using: key), to: old)
        var newer = Vault()
        newer.messages = [SavedMessage(title: "Later", body: "Another window saved this")]
        let replacement = try VaultCodec.seal(newer, using: key)
        let opened = try VaultStore.load(from: folder) {
            try replacement.write(to: old, options: .atomic)
            return key
        }
        XCTAssertEqual(opened, newer)
        XCTAssertEqual(try Data(contentsOf: current), replacement)
    }

    func testConcurrentDestinationCannotBeReplaced() throws {
        let bytes = try VaultCodec.seal(Vault(), using: key)
        try write(bytes, to: old)
        XCTAssertThrowsError(try VaultStore.load(from: folder) {
            try write(Data([9]), to: current)
            return key
        })
        XCTAssertEqual(try Data(contentsOf: current), Data([9]))
        XCTAssertEqual(try Data(contentsOf: old), bytes)
    }

    #if !APP_STORE
    func testExecutableRequiresAUserSelection() throws {
        let defaults = UserDefaults.standard
        let keys = [GPGService.executablePreference, GPGService.executableBookmarkPreference]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (name, value) in zip(keys, saved) { defaults.set(value, forKey: name) } }
        defaults.removeObject(forKey: keys[1])
        defaults.set("/tmp/automatic", forKey: keys[0])
        let service = GPGService()
        XCTAssertNotEqual(service.executable.path, "/tmp/automatic")
        let chosen = URL(fileURLWithPath: "/usr/bin/true")
        try GPGService.chooseExecutable(chosen)
        XCTAssertEqual(service.executable.path, chosen.path)
        for name in keys { defaults.removeObject(forKey: name) }
        XCTAssertNotEqual(service.executable.path, chosen.path)
    }
    #endif
}
