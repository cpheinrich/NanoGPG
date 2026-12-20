import AppKit
import NanoGPGCore
import SwiftUI

final class TerminationDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        GPGService().stopBundledAgent()
    }
}

@main
struct NanoGPGApp: App {
    @NSApplicationDelegateAdaptor(TerminationDelegate.self) private var terminationDelegate
    @StateObject private var model = AppModel()
    @AppStorage("onboardingCompleted") private var onboardingCompleted = false

    var body: some Scene {
        WindowGroup("Nano GPG") {
            Group {
                if onboardingCompleted { ContentView(model: model) }
                else { OnboardingView(model: model) { onboardingCompleted = true } }
            }
                .frame(minWidth: 760, minHeight: 560)
        }
        .windowResizability(.contentSize)
        Settings {
            SettingsView(model: model)
                .frame(width: 580, height: 600)
        }
    }
}
