import AppKit
import NanoGPGCore
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var model: AppModel
    let onFinish: () -> Void
    @AppStorage("cachePassphrasesInKeychain") private var cachePassphrases = false
    @State private var step = 0
    @State private var keys: [(fingerprint: String, label: String)] = []
    @State private var selectedKey = ""
    @State private var showCreateKey = false

    private var hasConfiguredKey: Bool {
        keys.contains { $0.fingerprint == model.vault.ownFingerprint }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: "lock.shield").font(.system(size: 42)).foregroundStyle(.tint)
            Text(step == 0 ? "Set up your key" : "You're ready to use Nano GPG")
                .font(.largeTitle.bold())
            if step == 0 { configuration } else { instructions }
            Spacer()
            HStack {
                Text("\(step + 1) of 2").foregroundStyle(.secondary)
                Spacer()
                if step == 1 { Button("Back") { step = 0 } }
                Button(step == 0 ? "Continue" : "Start using Nano GPG") {
                    if step == 0 {
                        if hasConfiguredKey { step = 1 }
                        else if !selectedKey.isEmpty, model.selectOwnKey(selectedKey) { step = 1 }
                    } else { onFinish() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(step == 0 && selectedKey.isEmpty && !hasConfiguredKey)
            }
        }
        .padding(44)
        .frame(maxWidth: 660, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { refreshKeys() }
        .sheet(isPresented: $showCreateKey) {
            CreateKeySheet(model: model, cachePassphrase: cachePassphrases) {
                selectedKey = model.vault.ownFingerprint
                step = 1
            }
        }
        .alert("Nano GPG", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private var configuration: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Choose an existing private key or create a new key pair. You can change your key and GnuPG settings later in Settings.")
                .foregroundStyle(.secondary)
            HStack {
                Picker("Existing key", selection: $selectedKey) {
                    Text("Choose a private key").tag("")
                    ForEach(keys, id: \.fingerprint) { key in
                        Text("\(key.label) · \(key.fingerprint.suffix(12))").tag(key.fingerprint)
                    }
                }
                Button("Refresh") { refreshKeys() }
            }
            if keys.isEmpty {
                Text("No private keys found in the current GnuPG keyring.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                #if !APP_STORE
                Button("Choose your GPG…") { chooseGPG() }
                #endif
                Button("Choose existing keyring…") { chooseGPGHome() }
            }
            HStack {
                Button("Import private key file…") { importKeyFile() }
                Button("Create a new key pair…") { showCreateKey = true }
            }
            Toggle("Save my passphrase in this Mac's Keychain", isOn: $cachePassphrases)
                .onChange(of: cachePassphrases) { _, enabled in
                    if !enabled { try? model.passphrases.removeAll() }
                }
                .help("Optional. The passphrase is kept on this Mac and is available while you are signed in.")
        }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a recipient by pasting their public key. Confirm its fingerprint with them through another channel, then choose the recipient, type a message, and use Encrypt & Copy.")
            Text("To read a message sent to you, open Decrypt, paste the encrypted text, and use Decrypt & Copy. You can copy your public key from the main window to share it with others.")
            #if APP_STORE
            Text("Your keyring choice can always be changed in Settings.")
                .foregroundStyle(.secondary)
            #else
            Text("Your key and GnuPG choice can always be changed in Settings.")
                .foregroundStyle(.secondary)
            #endif
        }
        .frame(maxWidth: 560, alignment: .leading)
    }

    private func refreshKeys() {
        do { keys = try model.gpg.secretKeys() }
        catch { model.error = error.localizedDescription }
    }

    private func chooseGPG() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Use GPG"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard FileManager.default.isExecutableFile(atPath: url.path) else {
            model.error = "Choose an executable GPG binary."
            return
        }
        do {
            try GPGService.chooseExecutable(url)
            refreshKeys()
        } catch { model.error = error.localizedDescription }
    }

    private func chooseGPGHome() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use keyring"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try GPGService.chooseHome(url)
            refreshKeys()
        } catch { model.error = error.localizedDescription }
    }

    private func importKeyFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Import key"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if model.importSecretKey(from: url) {
            selectedKey = model.vault.ownFingerprint
            refreshKeys()
            step = 1
        }
    }
}
