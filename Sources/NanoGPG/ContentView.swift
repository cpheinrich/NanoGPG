import AppKit
import NanoGPGCore
import SwiftUI

private enum Mode: String, CaseIterable {
    case encrypt = "Encrypt"
    case decrypt = "Decrypt"
}

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var mode: Mode = .encrypt
    @State private var selectedRecipient: UUID?
    @State private var publicKeyRecipient: Recipient?
    @State private var message = ""
    @State private var encrypted = ""
    @State private var cipherInput = ""
    @State private var decrypted = ""
    @State private var keyPassphrase = ""
    @AppStorage("cachePassphrasesInKeychain") private var cachePassphrases = false
    @State private var showRecipientSheet = false
    @State private var showMessageSheet = false
    @State private var messageTitle = ""

    private var recipient: Recipient? {
        model.vault.recipients.first { $0.id == selectedRecipient }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 225)
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                header
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
                if mode == .encrypt { encryptPanel } else { decryptPanel }
                if !model.status.isEmpty {
                    Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .disabled(!model.ready || model.busy)
        .onChange(of: recipient) { _, _ in encrypted = "" }
        .onChange(of: message) { _, _ in encrypted = "" }
        .onChange(of: cipherInput) { _, _ in decrypted = "" }
        .onChange(of: model.vault.ownFingerprint) { _, _ in decrypted = "" }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(item: $publicKeyRecipient) { person in
            PublicKeySheet(model: model, recipient: person)
        }
        .sheet(isPresented: $showRecipientSheet) {
            RecipientSheet { name, key in model.addRecipient(name: name, publicKey: key) }
        }
        .sheet(isPresented: $showMessageSheet) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Save message").font(.title2.bold())
                TextField("Name", text: $messageTitle)
                HStack {
                    Spacer()
                    Button("Cancel") { showMessageSheet = false }
                    Button("Save") {
                        if model.saveMessage(title: messageTitle, body: message) {
                            messageTitle = ""
                            showMessageSheet = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(messageTitle.isEmpty || message.isEmpty)
                }
            }
            .padding(24)
            .frame(width: 380)
        }
        .alert("Nano GPG", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("RECIPIENTS").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if model.vault.recipients.isEmpty {
                        Text("Add your first recipient to encrypt a message.")
                            .font(.caption).foregroundStyle(.secondary).padding(.vertical, 8)
                    }
                    ForEach(model.vault.recipients.sorted { $0.name < $1.name }) { person in
                        HStack {
                            Button {
                                selectedRecipient = person.id
                                mode = .encrypt
                            } label: {
                                Label(person.name, systemImage: "person.crop.circle")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .help("Fingerprint: \(person.fingerprint). Verify it with the recipient.")
                            if selectedRecipient == person.id {
                                Button(role: .destructive) {
                                    model.removeRecipient(person.id)
                                    selectedRecipient = nil
                                } label: { Image(systemName: "minus.circle").foregroundStyle(.red) }
                                .buttonStyle(.plain)
                                .help("Remove recipient")
                            }
                        }
                        .padding(8)
                        .background(selectedRecipient == person.id ? Color.accentColor.opacity(0.16) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button("Show Public Key") { publicKeyRecipient = person }
                        }
                    }
                }
            }
            Button { showRecipientSheet = true } label: { Label("Add recipient", systemImage: "plus") }
            Divider()
            Text("SAVED MESSAGES").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if model.vault.messages.isEmpty {
                        Text("Saved messages will appear here.")
                            .font(.caption).foregroundStyle(.secondary).padding(.vertical, 8)
                    }
                    ForEach(model.vault.messages) { saved in
                        HStack {
                            Button(saved.title) { message = saved.body; mode = .encrypt }
                                .buttonStyle(.plain)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button(role: .destructive) { model.removeMessage(saved.id) } label: {
                                Image(systemName: "minus.circle").foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                            .help("Remove saved message")
                        }
                        .padding(7)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Nano GPG").font(.system(size: 28, weight: .semibold, design: .rounded))
                Text("Private messages, without the busywork.").foregroundStyle(.secondary)
            }
            Spacer()
            Button { model.copyPublicKey() } label: {
                Label("Copy my public key", systemImage: "doc.on.doc")
            }
            .help("Copy your selected public key")
        }
    }

    private var encryptPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let recipient {
                HStack {
                    Text("To \(recipient.name)").font(.headline).lineLimit(1)
                    Spacer()
                    Button("Show Public Key") { publicKeyRecipient = recipient }
                        .fixedSize()
                }
            } else {
                Text("Choose a recipient on the left").font(.headline)
            }
            Text("Message").font(.subheadline.weight(.medium))
            TextEditor(text: $message)
                .font(.body)
                .frame(minHeight: 145)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
            HStack {
                Button { showMessageSheet = true } label: { Label("Save message", systemImage: "bookmark") }
                    .disabled(message.isEmpty)
                Spacer()
                Button {
                    guard let recipient else { return }
                    model.busy = true
                    let content = message, recipientID = recipient.id
                    DispatchQueue.global(qos: .userInitiated).async {
                        let result = Result { try GPGService().encrypt(content, for: recipient) }
                        DispatchQueue.main.async {
                            model.busy = false
                            guard selectedRecipient == recipientID, message == content else { return }
                            switch result {
                            case .success(let text):
                                encrypted = text
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(text, forType: .string)
                                model.status = "Encrypted message copied."
                            case .failure(let error): model.error = error.localizedDescription
                            }
                        }
                    }
                } label: { Label(model.busy ? "Encrypting…" : "Encrypt & Copy", systemImage: "lock.fill") }
                    .buttonStyle(.borderedProminent)
                    .disabled(recipient == nil || message.isEmpty || model.busy)
                    .keyboardShortcut("e", modifiers: .command)
            }
            if !encrypted.isEmpty {
                Text("Encrypted output").font(.subheadline.weight(.medium))
                TextEditor(text: $encrypted)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 115)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
            }
        }
    }

    private var decryptPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Encrypted message").font(.headline)
                Spacer()
                Button("Paste") { cipherInput = NSPasteboard.general.string(forType: .string) ?? "" }
            }
            TextEditor(text: $cipherInput)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 150)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
            SecureField("Key passphrase (if needed)", text: $keyPassphrase)
                .help("For a protected key, enter its passphrase or use one saved in Keychain.")
            HStack {
                Text(model.vault.ownFingerprint.isEmpty ? "Choose your private key in Settings." :
                     "Using key \(model.vault.ownFingerprint.suffix(12))")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(action: decryptMessage) {
                    Label(model.busy ? "Decrypting…" : "Decrypt & Copy", systemImage: "lock.open.fill")
                }
                    .buttonStyle(.borderedProminent)
                    .disabled(cipherInput.isEmpty || model.vault.ownFingerprint.isEmpty || model.busy)
                    .keyboardShortcut("d", modifiers: .command)
            }
            if !decrypted.isEmpty {
                Text("Decrypted message").font(.subheadline.weight(.medium))
                TextEditor(text: $decrypted)
                    .font(.body)
                    .frame(minHeight: 130)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
            }
        }
    }

    private func decryptMessage() {
        model.busy = true
        let input = cipherInput, fingerprint = model.vault.ownFingerprint
        let enteredPassphrase = keyPassphrase
        let shouldCache = cachePassphrases
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () throws -> (String, String?) in
                let saved = shouldCache && enteredPassphrase.isEmpty
                    ? try KeyPassphraseStore().read(fingerprint) : nil
                let passphrase = enteredPassphrase.isEmpty ? saved : enteredPassphrase
                let text = try GPGService().decrypt(input, using: fingerprint, passphrase: passphrase)
                var cacheError: String?
                if shouldCache, !enteredPassphrase.isEmpty {
                    do {
                        try GPGService().verifyPassphrase(fingerprint: fingerprint, passphrase: enteredPassphrase)
                        try KeyPassphraseStore().save(enteredPassphrase, for: fingerprint)
                    }
                    catch { cacheError = error.localizedDescription }
                }
                return (text, cacheError)
            }
            DispatchQueue.main.async {
                model.busy = false
                guard cipherInput == input, model.vault.ownFingerprint == fingerprint else { return }
                switch result {
                case .success(let (text, cacheError)):
                    decrypted = text
                    keyPassphrase = ""
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    model.status = cacheError.map { "Decrypted message copied. Passphrase was not saved: \($0)" }
                        ?? "Decrypted message copied."
                case .failure(let error): model.error = error.localizedDescription
                }
            }
        }
    }
}

private struct PublicKeySheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    let recipient: Recipient
    @State private var editing = false
    @State private var draft = ""
    @State private var failure: String?
    @State private var replacement = ""
    @State private var confirming = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Public key for \(recipient.name)").font(.title2.bold()).lineLimit(2)
                Spacer()
                if !editing {
                    Button("Edit") {
                        draft = recipient.publicKey
                        editing = true
                        focused = true
                    }
                }
            }
            Text(editing ? "Current fingerprint" : "Fingerprint").font(.headline)
            Text(verbatim: recipient.fingerprint)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
            Group {
                if editing {
                    TextEditor(text: $draft)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .onChange(of: draft) { failure = nil }
                        .padding(8)
                } else {
                    ScrollView {
                        Text(verbatim: recipient.publicKey)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                }
            }
            .font(.system(.body, design: .monospaced))
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            if let failure {
                Text(verbatim: failure).foregroundStyle(.red).lineLimit(3)
            }
            HStack {
                Spacer()
                if editing {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                }
                Button("Done") { finish() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 620, height: 460)
        .interactiveDismissDisabled(editing && draft != recipient.publicKey)
        .alert("Replace public key for \(recipient.name)?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Replace Key", role: .destructive) { save(confirmed: replacement) }
        } message: {
            Text("Verify the new fingerprint with the recipient before replacing their key.\n\n\(replacement)")
        }
    }

    private func finish() {
        guard editing, draft != recipient.publicKey else { dismiss(); return }
        do {
            let fingerprint = try model.gpg.fingerprint(of: draft)
            if fingerprint == recipient.fingerprint {
                save(confirmed: fingerprint)
            } else {
                replacement = fingerprint
                confirming = true
            }
        } catch { failure = error.localizedDescription }
    }

    private func save(confirmed: String) {
        do {
            try model.updateKey(for: recipient, key: draft, confirmed: confirmed)
            dismiss()
        } catch { failure = error.localizedDescription }
    }
}

private struct RecipientSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var publicKey = ""
    var onSave: (String, String) -> Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add recipient").font(.title2.bold())
            TextField("Key User Id", text: $name)
            Text("OpenPGP public key").font(.subheadline.weight(.medium))
            Text("Confirm this key's fingerprint with the recipient before using it.")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $publicKey)
                .font(.system(.caption, design: .monospaced))
                .frame(height: 180)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
            HStack {
                Button("Paste key") { publicKey = NSPasteboard.general.string(forType: .string) ?? "" }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") { if onSave(name, publicKey) { dismiss() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.isEmpty || publicKey.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 500)
    }
}
