import AppKit
import Foundation
import NanoGPGCore

@MainActor
final class AppModel: ObservableObject {
    @Published var vault = Vault()
    @Published var status = ""
    @Published var error: String?
    @Published var busy = false
    @Published var ready = true

    let store = VaultStore()
    let gpg = GPGService()
    let passphrases = KeyPassphraseStore()

    init() {
        do {
            vault = try store.load()
            if !vault.ownFingerprint.isEmpty,
               UserDefaults.standard.object(forKey: "onboardingCompleted") == nil,
               (try? gpg.secretKeys().contains(where: { $0.fingerprint == vault.ownFingerprint })) == true {
                UserDefaults.standard.set(true, forKey: "onboardingCompleted")
            }
        } catch {
            ready = false
            self.error = "The encrypted vault could not be opened: \(error.localizedDescription) Restart after fixing Keychain or the vault file."
        }
    }

    @discardableResult
    private func commit(_ proposed: Vault) -> Bool {
        guard ready else { error = "The vault is locked; no changes were saved."; return false }
        do {
            try store.save(proposed)
            vault = proposed
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func addRecipient(name: String, publicKey: String) -> Bool {
        do {
            let fingerprint = try gpg.fingerprint(of: publicKey)
            let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty else { error = "Enter a recipient name."; return false }
            var next = vault
            if let index = next.recipients.firstIndex(where: { $0.fingerprint == fingerprint }) {
                next.recipients[index].name = cleanName
                next.recipients[index].publicKey = publicKey
            } else {
                next.recipients.append(Recipient(name: cleanName, fingerprint: fingerprint, publicKey: publicKey))
            }
            guard commit(next) else { return false }
            status = "Saved \(cleanName)."
            return true
        } catch { self.error = error.localizedDescription; return false }
    }

    func updateKey(for recipient: Recipient, key: String, confirmed: String) throws {
        guard ready, !busy else { throw GPGError.failed("The vault is unavailable. Try again.") }
        let next = try vault.replacingKey(for: recipient, with: key, using: gpg)
        guard next.recipients.first(where: { $0.id == recipient.id })?.fingerprint == confirmed else {
            throw GPGError.invalidPublicKey
        }
        try store.save(next)
        vault = next
        status = "Updated public key for \(recipient.name)."
    }

    func removeRecipient(_ id: UUID) {
        var next = vault
        next.recipients.removeAll { $0.id == id }
        commit(next)
    }

    @discardableResult
    func saveMessage(title: String, body: String) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !body.isEmpty else { error = "Enter a title and message."; return false }
        var next = vault
        next.messages.append(SavedMessage(title: title, body: body))
        guard commit(next) else { return false }
        status = "Message saved in the encrypted vault."
        return true
    }

    func removeMessage(_ id: UUID) {
        var next = vault
        next.messages.removeAll { $0.id == id }
        commit(next)
    }

    @discardableResult
    func selectOwnKey(_ fingerprint: String) -> Bool {
        do {
            var next = vault
            next.ownPublicKey = try gpg.exportPublicKey(fingerprint: fingerprint)
            next.ownFingerprint = fingerprint
            if commit(next) { status = "Your key is selected."; return true }
            return false
        } catch { self.error = error.localizedDescription; return false }
    }

    func createKey(name: String, email: String, expiration: String, passphrase: String,
                   cachePassphrase: Bool) -> Bool {
        do {
            let fingerprint = try gpg.generateKey(name: name, email: email, expiration: expiration,
                                                  passphrase: passphrase)
            guard selectOwnKey(fingerprint) else { return false }
            if cachePassphrase {
                do { try passphrases.save(passphrase, for: fingerprint) }
                catch { self.error = "Key created, but its passphrase was not cached: \(error.localizedDescription)" }
            }
            status = "New key pair created. Export a secure backup in Settings."
            return true
        } catch { self.error = error.localizedDescription; return false }
    }

    func importSecretKey(from url: URL) -> Bool {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            if (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 1_000_000 {
                throw GPGError.failed("The private key file must be smaller than 1 MB.")
            }
            let data = try Data(contentsOf: url)
            let fingerprint = try gpg.importSecretKey(data)
            guard selectOwnKey(fingerprint) else { return false }
            status = "Private key imported and selected."
            return true
        } catch { self.error = error.localizedDescription; return false }
    }

    func refreshOwnPublicKey() {
        guard !vault.ownFingerprint.isEmpty else { return }
        selectOwnKey(vault.ownFingerprint)
    }

    func copyPublicKey() {
        guard !vault.ownPublicKey.isEmpty else { error = "Choose your key in Settings first."; return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(vault.ownPublicKey, forType: .string)
        status = "Public key copied."
    }

    func moveVault(to folder: URL) {
        do {
            try store.setFolder(folder)
            if commit(vault) { status = "Vault moved to \(store.folder.path)." }
        } catch { self.error = error.localizedDescription }
    }
}
