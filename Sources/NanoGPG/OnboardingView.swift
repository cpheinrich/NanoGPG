import AppKit
import NanoGPGCore
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var model: AppModel
    let onFinish: () -> Void
    @AppStorage("cachePassphrasesInKeychain") private var cachePassphrases = false
    @State private var keys: [(fingerprint: String, label: String)] = []
    @State private var selectedKey = ""
    @State private var showCreateKey = false
    @State private var expanded = false
    @State private var folder = true
    @State private var path = ""
    @State private var loading = true
    @State private var failure: String?
    @State private var pending: (home: URL, binary: URL?)?
    @State private var candidate: URL?
    @State private var suggestion: (home: URL, binary: URL)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "lock.shield").font(.system(size: 36)).foregroundStyle(.tint)
                Text("Choose your key").font(.largeTitle.bold())
                if loading {
                    ProgressView("Looking for private keys…")
                } else if let failure {
                    Label("Couldn’t read this keyring", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(failure).textSelection(.enabled)
                    Button("Try Again", action: refreshKeys)
                } else if keys.isEmpty && suggestion == nil && candidate == nil {
                    Text("Use an existing GnuPG keyring, import a backup or create a key for new messages.")
                        .foregroundStyle(.secondary)
                } else if !keys.isEmpty {
                    Picker("Your identity", selection: Binding<String?>(
                        get: { selectedKey.isEmpty ? nil : selectedKey },
                        set: { selectedKey = $0 ?? "" }
                    )) {
                        ForEach(keys, id: \.fingerprint) { key in
                            Text("\(key.label) · \(key.fingerprint.suffix(12))").tag(Optional(key.fingerprint))
                        }
                    }
                    .labelsHidden().pickerStyle(.radioGroup)
                    Button("Continue") {
                        if model.selectOwnKey(selectedKey) { onFinish() }
                    }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(selectedKey.isEmpty)
                }
                if !loading {
                    alternatives
                }
            }
            .padding(40).frame(maxWidth: 600, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear(perform: refreshKeys)
        .sheet(isPresented: $showCreateKey) {
            CreateKeySheet(model: model, cachePassphrase: cachePassphrases, onCreate: onFinish)
        }
        .alert("Nano GPG", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private var alternatives: some View {
        VStack(alignment: .leading, spacing: 16) {
            #if !APP_STORE
            if let candidate, suggestion == nil {
                Button("Use existing keyring (~/.gnupg)") { use(candidate, asFolder: true) }
            }
            #endif
            if let suggestion {
                Text("Found a keyring at \(suggestion.home.path). Open it with \(suggestion.binary.path)?")
                Button("Use this keyring") { connect(suggestion.home, executable: suggestion.binary) }
                    .buttonStyle(.borderedProminent)
            }
            DisclosureGroup(keys.isEmpty && candidate == nil && suggestion == nil ? "Key options" : "Use another key", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Source", selection: $folder) {
                        Text("Keyring folder").tag(true)
                        Text("Private key backup").tag(false)
                    }.pickerStyle(.segmented).labelsHidden()
                        .onChange(of: folder) { _, _ in path = ""; suggestion = nil }
                    Text(folder ? "Choose a trusted GnuPG folder such as ~/.gnupg. Its configuration will apply." :
                            "Choose an exported private key file. Internal .key files belong to a keyring.")
                        .foregroundStyle(.secondary)
                    HStack {
                        #if !APP_STORE
                        TextField(folder ? "~/.gnupg" : "~/Downloads/backup.asc", text: $path)
                            .onChange(of: path) { _, newPath in if suggestion != nil && suggestion?.home.path != newPath { suggestion = nil } }
                            .onSubmit { usePath() }
                        #endif
                        Button("Browse…", action: browse)
                        #if !APP_STORE
                        Button(folder ? "Use Folder" : "Import", action: usePath).disabled(path.isEmpty)
                        #endif
                    }
                    Divider()
                    Button("Create a new key pair…") { showCreateKey = true }
                }.padding(.top, 10)
            }
        }
    }

    private func refreshKeys() {
        loading = true
        keys = []
        selectedKey = ""
        failure = nil
        candidate = nil
        suggestion = nil
        let requested = pending
        Task {
            do {
                keys = try await Task.detached {
                    if let requested {
                        return try GPGService.openHome(requested.home, executable: requested.binary)
                    }
                    return try GPGService().secretKeys()
                }.value
                pending = nil
                selectedKey = Keyring.selection(keys.map(\.fingerprint), preferred: model.vault.ownFingerprint)
            } catch { failure = error.localizedDescription }
            #if !APP_STORE
            let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gnupg")
            if failure == nil, model.gpg.usesBundledGPG, UserDefaults.standard.data(forKey: GPGService.homeBookmarkPreference) == nil,
               Keyring.looksLikeHome(home) {
                candidate = home
                if keys.isEmpty, failure == nil, Keyring.needsKeyboxd(home), let binary = Keyring.installedGPG() {
                    suggestion = (home, binary)
                }
            }
            #endif
            expanded = keys.isEmpty && failure == nil && candidate == nil
            loading = false
        }
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = !folder
        panel.canChooseDirectories = folder
        panel.showsHiddenFiles = true
        panel.prompt = folder ? "Use Keyring" : "Import Backup"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        path = url.path
        use(url, asFolder: folder)
    }

    private func usePath() {
        do { use(try Keyring.location(path, folder: folder), asFolder: folder) }
        catch { model.error = error.localizedDescription }
    }

    private func use(_ url: URL, asFolder folder: Bool) {
        suggestion = nil
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            _ = try Keyring.location(url.path, folder: folder)
            if !folder {
                if model.importSecretKey(from: url) { onFinish() }
                return
            }
            #if !APP_STORE
            if model.gpg.usesBundledGPG && Keyring.needsKeyboxd(url) {
                guard let binary = Keyring.installedGPG() else {
                    throw GPGError.failed("This folder needs GnuPG with keyboxd. Choose a compatible GPG in Settings or import an exported backup.")
                }
                suggestion = (url, binary)
                return
            }
            #endif
            connect(url)
        } catch { model.error = error.localizedDescription }
    }

    private func connect(_ home: URL, executable: URL? = nil) {
        pending = (home, executable)
        refreshKeys()
    }
}
