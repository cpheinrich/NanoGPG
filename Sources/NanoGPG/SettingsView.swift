import AppKit
import NanoGPGCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @AppStorage("cachePassphrasesInKeychain") private var cachePassphrases = false
    @State private var secretKeys: [(fingerprint: String, label: String)] = []
    @State private var selectedKey = ""
    @State private var currentUID = ""
    @State private var name = ""
    @State private var email = ""
    @State private var currentPassphrase = ""
    @State private var newPassphrase = ""
    @State private var confirmPassphrase = ""
    @State private var expiration = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var neverExpires = false
    @State private var showCreateKey = false

    var body: some View {
        Form {
            Section("Your key") {
                HStack {
                    Picker("Private key", selection: $selectedKey) {
                        Text("Choose a key").tag("")
                        ForEach(secretKeys, id: \.fingerprint) { key in
                            Text("\(key.label) · \(key.fingerprint.suffix(12))").tag(key.fingerprint)
                        }
                    }
                    Button("Refresh") { refreshKeys() }
                }
                HStack {
                    Text("Private keys stay in the selected GnuPG keyring. Only your public key and fingerprint are saved in the vault.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Use this key") { model.selectOwnKey(selectedKey) }
                        .disabled(selectedKey.isEmpty)
                }
                Button("Create key pair…") { showCreateKey = true }
                Button("Import private key file…") { importKeyFile() }
            }
            keyEditor
            Section("Local vault") {
                LabeledContent("Location") { Text(model.store.folder.path).textSelection(.enabled).lineLimit(2) }
                Button("Choose folder…") { chooseFolder() }
                Text("Recipient keys, saved messages and your public key are encrypted with a key held in this Mac's Keychain. The default location is outside your code repositories.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("GnuPG runtime") {
                Text(model.gpg.usesBundledGPG ? "Using the GnuPG included with Nano GPG." :
                     "Using \(model.gpg.executable.path)").textSelection(.enabled)
                #if !APP_STORE
                HStack {
                    Button("Choose another GPG…") { chooseGPG() }
                    Button("Use bundled GnuPG") {
                        UserDefaults.standard.removeObject(forKey: GPGService.executablePreference)
                        UserDefaults.standard.removeObject(forKey: GPGService.executableBookmarkPreference)
                        selectedKey = ""
                        refreshKeys()
                    }
                }
                #endif
                Button("Choose existing GnuPG keyring…") { chooseGPGHome() }
                Text("Changing the keyring may change which keys are available. Select your key again after switching.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("About") {
                Link("Privacy policy", destination: URL(string: "https://mor.llc/apps/nano-gpg/privacy")!)
                Link("Support", destination: URL(string: "https://mor.llc/apps/nano-gpg/support")!)
            }
        }
        .formStyle(.grouped)
        .disabled(!model.ready)
        .onAppear {
            selectedKey = model.vault.ownFingerprint
            refreshKeys()
            loadIdentity()
        }
        .onChange(of: selectedKey) { _, _ in loadIdentity() }
        .sheet(isPresented: $showCreateKey) {
            CreateKeySheet(model: model, cachePassphrase: cachePassphrases) {
                refreshKeys()
                selectedKey = model.vault.ownFingerprint
            }
        }
    }

    @ViewBuilder
    private var keyEditor: some View {
        if !selectedKey.isEmpty {
            if selectedKey == model.vault.ownFingerprint {
                activeKeyEditor
            } else {
                Text("Use this key before editing it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var activeKeyEditor: some View {
        Section("Edit selected key") {
                Text("Identity changes add a new user ID and revoke the old one. Share your updated public key afterward.")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("Name", text: $name)
                TextField("Email", text: $email)
                Button("Update name and email") { editIdentity() }
                    .disabled(name.isEmpty || email.isEmpty || currentUID.isEmpty)
                Toggle("Never expires", isOn: $neverExpires)
                if !neverExpires {
                    DatePicker("Expires", selection: $expiration, in: Date()..., displayedComponents: .date)
                }
                Button("Set expiry") { editExpiry() }
                SecureField("Current passphrase (leave blank to use a cached one)", text: $currentPassphrase)
                SecureField("New passphrase", text: $newPassphrase)
                SecureField("Confirm new passphrase", text: $confirmPassphrase)
                Button("Change passphrase") { editPassphrase() }
                    .disabled(newPassphrase.isEmpty || newPassphrase != confirmPassphrase)
                Button("Export private key backup…") { exportBackup() }
                Toggle("Save passphrase in this Mac's Keychain", isOn: $cachePassphrases)
                    .onChange(of: cachePassphrases) { _, enabled in
                        if !enabled {
                            do { try model.passphrases.removeAll() }
                            catch { model.error = error.localizedDescription }
                        }
                    }
                Button("Save current passphrase") {
                    do {
                        try model.gpg.verifyPassphrase(fingerprint: selectedKey, passphrase: currentPassphrase)
                        try model.passphrases.save(currentPassphrase, for: selectedKey)
                        currentPassphrase = ""
                        model.status = "Passphrase saved in this Mac's Keychain."
                    } catch { model.error = error.localizedDescription }
                }
                .disabled(!cachePassphrases || currentPassphrase.isEmpty)
                Text("A saved passphrase is available to Nano GPG while you are signed in to this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func refreshKeys() {
        do { secretKeys = try model.gpg.secretKeys() }
        catch {
            secretKeys = []
            selectedKey = ""
            model.error = error.localizedDescription
        }
    }

    private func loadIdentity() {
        guard !selectedKey.isEmpty else { currentUID = ""; name = ""; email = ""; return }
        do {
            currentUID = try model.gpg.primaryUID(fingerprint: selectedKey)
            if let separator = currentUID.range(of: " <", options: .backwards), currentUID.hasSuffix(">") {
                name = String(currentUID[..<separator.lowerBound])
                email = String(currentUID[separator.upperBound..<currentUID.index(before: currentUID.endIndex)])
            } else { name = currentUID; email = "" }
            let existingExpiration = try model.gpg.expirationDate(fingerprint: selectedKey)
            neverExpires = existingExpiration == nil
            if let existingExpiration, existingExpiration > Date() { expiration = existingExpiration }
        } catch { model.error = error.localizedDescription }
    }

    private func availablePassphrase() throws -> String {
        let passphrase = currentPassphrase.isEmpty ? try model.passphrases.read(selectedKey) ?? "" : currentPassphrase
        guard !passphrase.isEmpty else { throw GPGError.failed("Enter the current key passphrase.") }
        return passphrase
    }

    private func editIdentity() {
        do {
            let passphrase = try availablePassphrase()
            if cachePassphrases { try model.gpg.verifyPassphrase(fingerprint: selectedKey, passphrase: passphrase) }
            try model.gpg.editIdentity(fingerprint: selectedKey, oldUID: currentUID, name: name,
                                       email: email, passphrase: passphrase)
            model.refreshOwnPublicKey()
            refreshKeys()
            loadIdentity()
            if cachePassphrases {
                try model.passphrases.save(passphrase, for: selectedKey)
            }
            model.status = "Key identity updated. Share your updated public key."
        } catch {
            model.refreshOwnPublicKey()
            refreshKeys()
            loadIdentity()
            model.error = error.localizedDescription
        }
    }

    private func editExpiry() {
        do {
            let passphrase = try availablePassphrase()
            if cachePassphrases { try model.gpg.verifyPassphrase(fingerprint: selectedKey, passphrase: passphrase) }
            try model.gpg.setExpiration(fingerprint: selectedKey, expiration: expiryValue, passphrase: passphrase)
            model.refreshOwnPublicKey()
            if cachePassphrases {
                try model.passphrases.save(passphrase, for: selectedKey)
            }
            model.status = "Key expiry updated. Share your updated public key."
        } catch {
            model.refreshOwnPublicKey()
            model.error = error.localizedDescription
        }
    }

    private var expiryValue: String {
        if neverExpires { return "0" }
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd"
        return format.string(from: expiration)
    }

    private func editPassphrase() {
        do {
            guard newPassphrase == confirmPassphrase else { throw GPGError.failed("Passphrases do not match.") }
            let old = try availablePassphrase()
            if cachePassphrases { try model.gpg.verifyPassphrase(fingerprint: selectedKey, passphrase: old) }
            let replacement = newPassphrase
            try model.gpg.changePassphrase(fingerprint: selectedKey, old: old, new: replacement)
            currentPassphrase = ""
            newPassphrase = ""
            confirmPassphrase = ""
            model.status = "Key passphrase changed."
            do {
                if cachePassphrases {
                    try model.gpg.verifyPassphrase(fingerprint: selectedKey, passphrase: replacement)
                    try model.passphrases.save(replacement, for: selectedKey)
                } else { try model.passphrases.remove(selectedKey) }
            } catch {
                try? model.passphrases.remove(selectedKey)
                model.error = "Passphrase changed, but the Keychain cache was not updated: \(error.localizedDescription)"
            }
        } catch { model.error = error.localizedDescription }
    }

    private func exportBackup() {
        do {
            let backup = try model.gpg.exportSecretKey(fingerprint: selectedKey,
                                                        passphrase: try availablePassphrase())
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "Nano-GPG-private-key-\(selectedKey.suffix(12)).asc"
            panel.prompt = "Save backup"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            try backup.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            model.status = "Private key backup saved. Store it somewhere secure."
        } catch { model.error = error.localizedDescription }
    }

    private func chooseGPG() {
        let panel = NSOpenPanel()
        panel.showsHiddenFiles = true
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
            selectedKey = ""
            refreshKeys()
        } catch { model.error = error.localizedDescription }
    }

    private func chooseGPGHome() {
        let panel = NSOpenPanel()
        panel.showsHiddenFiles = true
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use keyring"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try GPGService.chooseHome(url)
            selectedKey = ""
            refreshKeys()
        } catch { model.error = error.localizedDescription }
    }

    private func importKeyFile() {
        let panel = NSOpenPanel()
        panel.showsHiddenFiles = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Import key"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if model.importSecretKey(from: url) {
            refreshKeys()
            selectedKey = model.vault.ownFingerprint
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use this folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.moveVault(to: url)
    }
}

struct CreateKeySheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: AppModel
    let cachePassphrase: Bool
    let onCreate: () -> Void
    @State private var name = ""
    @State private var email = ""
    @State private var passphrase = ""
    @State private var confirmation = ""
    @State private var expiration = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var neverExpires = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Create key pair").font(.title2.bold())
            TextField("Name", text: $name)
            TextField("Email", text: $email)
            Toggle("Never expires", isOn: $neverExpires)
            if !neverExpires { DatePicker("Expires", selection: $expiration, in: Date()..., displayedComponents: .date) }
            SecureField("Passphrase", text: $passphrase)
            SecureField("Confirm passphrase", text: $confirmation)
            Text(cachePassphrase ? "The passphrase will be saved in this Mac's Keychain." :
                 "The passphrase will not be saved by Nano GPG.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Create and use") {
                    let format = DateFormatter()
                    format.dateFormat = "yyyy-MM-dd"
                    let expiry = neverExpires ? "0" : format.string(from: expiration)
                    if model.createKey(name: name, email: email, expiration: expiry,
                                       passphrase: passphrase, cachePassphrase: cachePassphrase) {
                        onCreate()
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.isEmpty || email.isEmpty || passphrase.isEmpty || passphrase != confirmation)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}
