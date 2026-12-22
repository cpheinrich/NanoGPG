import XCTest
@testable import NanoGPGCore

final class KeyringTests: XCTestCase {
    func testSelection() {
        XCTAssertEqual(Keyring.selection([], preferred: "old"), "")
        XCTAssertEqual(Keyring.selection(["a"], preferred: "old"), "a")
        XCTAssertEqual(Keyring.selection(["a", "b"], preferred: ""), "")
        XCTAssertEqual(Keyring.selection(["a", "b"], preferred: "b"), "b")
    }

    func testHiddenPathsAndKeyboxd() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(".fixture \(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let keys = home.appendingPathComponent("private-keys-v1.d")
        try FileManager.default.createDirectory(at: keys, withIntermediateDirectories: true)
        XCTAssertEqual(try Keyring.location(home.path, folder: true).path, home.path)
        XCTAssertThrowsError(try Keyring.location(keys.path, folder: true))
        XCTAssertThrowsError(try Keyring.location("relative", folder: false))
        let raw = keys.appendingPathComponent("internal.key")
        try Data().write(to: raw)
        XCTAssertThrowsError(try Keyring.location(raw.path, folder: false))
        let backup = home.appendingPathComponent("backup.asc")
        try Data().write(to: backup)
        XCTAssertEqual(try Keyring.location(backup.path, folder: false), backup)
        XCTAssertThrowsError(try Keyring.location(backup.path, folder: true))
        let config = home.appendingPathComponent("common.conf")
        try Data("# use-keyboxd\n".utf8).write(to: config)
        XCTAssertFalse(Keyring.needsKeyboxd(home))
        try Data(" use-keyboxd  \n".utf8).write(to: config)
        XCTAssertTrue(Keyring.needsKeyboxd(home))
    }

    func testLockOwnershipAndContention() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appendingPathComponent("public-keys.d/pubring.db.lock")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let host = ProcessInfo.processInfo.hostName
        func diagnosis(_ pid: pid_t, _ owner: String, reported: pid_t? = nil) throws -> String {
            let contents = Data("    \(pid)\n\(owner)\n".utf8)
            try contents.write(to: file)
            let text = "gpg: Note: database_open 134217901 waiting for lock (held by \(reported ?? pid)) ..."
            let result = try XCTUnwrap(Keyring.lockHelp(text, home: home))
            XCTAssertEqual(try Data(contentsOf: file), contents)
            return result
        }
        XCTAssertTrue(try diagnosis(getpid(), host).contains("busy"))
        XCTAssertTrue(try diagnosis(999999, host).contains("has stopped"))
        XCTAssertTrue(try diagnosis(999999, "other.invalid").contains("another host"))
        XCTAssertTrue(try diagnosis(999999, host, reported: 99).contains("busy"))
        XCTAssertTrue(try diagnosis(0, host).contains("busy"))
        XCTAssertNil(Keyring.lockHelp("gpg: No secret key", home: home))
    }

    #if !APP_STORE
    func testCompatibleRuntimeAndFailedProbe() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        func fixture(_ path: String) throws -> URL {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("#!/bin/sh\nexit 1\n".utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            return file
        }
        let old = try fixture("old/bin/gpg")
        let current = try fixture("current/bin/gpg")
        let paths = [old.path, current.path]
        XCTAssertNil(Keyring.installedGPG(paths: paths))
        _ = try fixture("current/libexec/keyboxd")
        XCTAssertEqual(Keyring.installedGPG(paths: paths), current)
        let preferences = [GPGService.homeBookmarkPreference, GPGService.executablePreference,
                           GPGService.executableBookmarkPreference]
        let before = preferences.map { UserDefaults.standard.object(forKey: $0) as? NSObject }
        XCTAssertThrowsError(try GPGService.openHome(root, executable: current))
        XCTAssertEqual(before, preferences.map { UserDefaults.standard.object(forKey: $0) as? NSObject })
    }
    #endif
}
