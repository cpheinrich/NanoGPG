import Foundation
import Testing

@testable import NanoGPGCore

#if APP_STORE
@Suite("App Store GnuPG selection")
struct AppStoreGPGTests {
    @Test("Store edition ignores an external executable preference")
    func ignoresExternalExecutable() {
        let oldPath = UserDefaults.standard.object(forKey: GPGService.executablePreference)
        defer { UserDefaults.standard.set(oldPath, forKey: GPGService.executablePreference) }
        UserDefaults.standard.set("/tmp/external-gpg", forKey: GPGService.executablePreference)

        let expected = Bundle.main.bundleURL.appendingPathComponent(GPGService.bundledGPGPath)
        #expect(GPGService().executable == expected)
    }
}
#endif
