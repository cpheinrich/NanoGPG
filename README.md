# Nano GPG

A small native macOS utility for encrypting and decrypting short OpenPGP messages with GnuPG. The signed app includes GnuPG for Apple silicon. Homebrew is not required to use it.

## Install

On a Mac with Apple silicon and macOS 15 or later, open the disk image from [GitHub Releases](https://github.com/cpheinrich/NanoGPG/releases), drag Nano GPG into Applications, eject the image and open the installed app.

## Use

On first launch, confirm a detected identity or choose **Use another key**. Paste a full path or browse for a trusted keyring folder such as `~/.gnupg`, import an exported private key backup, or create a new key. Choose the entire folder for GnuPG-managed keys. The files inside `private-keys-v1.d` are internal components. For a keyring using keyboxd, Nano GPG can offer to use an installed GnuPG with your confirmation. Change your key, GPG executable or passphrase caching in Settings.

If GnuPG reports a lock, close other GPG apps and retry. Nano GPG checks the recorded owner after a database timeout and never removes locks. A different hostname may indicate a shared keyring. Leave the lock in place unless you can verify exclusive access.

Choose a recipient, write a message, and click **Encrypt & Copy**. The **Decrypt** tab accepts an armored message and copies the decrypted text after a successful decrypt. Settings lets you select or create a key pair, change its name/email, expiry and passphrase, choose another GPG executable or keyring, and move the encrypted vault. Saved messages are encrypted in the vault; unsaved editor contents and decrypted output are never written to disk by the app.

By default, new keys live in Nano GPG's own GnuPG keyring under Application Support. The app can also use an existing GnuPG keyring you select or import an armored private-key file. Use **Export private key backup** in Settings and store that file securely; the encrypted vault is not a private-key backup. GnuPG also creates a revocation certificate in its keyring's `openpgp-revocs.d` folder. Protected keys need a passphrase when decrypting with bundled GnuPG, either entered in the app or supplied by the optional passphrase cache. Unprotected keys can decrypt without one. The cache stores verified passphrases in this Mac's device-only Keychain and removes them when disabled. Passphrases are sent to GnuPG through a pipe, never a command argument.

Right-click a recipient and choose **Show Public Key**, or click **Show Public Key** beside their name in Encrypt, to view their fingerprint and select the saved public key. Choose **Edit** to change the key, then **Done** to validate and save or **Cancel** to discard. A different fingerprint requires confirmation. Confirm a recipient's fingerprint through another channel before trusting their public key. Nano GPG does not read shell profiles or search for recipients on your Mac.

The encrypted vault lives at `~/Library/Application Support/Nano GPG/vault.enc` or in a Nano GPG subfolder of the location you select. At upgrade, the app authenticates an existing Simple GPG vault with its original Keychain key and moves the encrypted file without changing its contents. The original signing and Keychain identifiers remain for compatibility. If both files exist, the app stops before writing. Back up both files and keep only the vault you intend to use in the active location. Do not delete your GnuPG keyring.

The app uses its bundled GnuPG unless you choose a different executable in Settings. An older automatic selection of Homebrew GPG is ignored. If your existing private key is missing, choose its keyring in Settings. Use **Use bundled GnuPG** to reset the executable. The app does not upload vault data.

The clipboard contains the last key, ciphertext, or decrypted message you copied until you replace it. macOS clipboard managers may retain copies. The app does not clear clipboard history.

## Build and test

```sh
swift test
swift build
```

`swift build` checks compilation but does not make a runnable app. The test suite uses disposable GnuPG keyrings for encryption and key-management checks. CI installs GnuPG and checks the relocatable bundled runtime. The bundle script downloads the Apple silicon macOS 15 Homebrew packages pinned in scripts/gnupg-bottles.json, checks their SHA-256 digests and rewrites library paths to stay inside the app.

See [direct distribution](docs/direct-distribution.md) for signing, notarization, runtime checks and matching third-party source archives. To build a runnable app locally, set `NANO_GPG_SIGNING_IDENTITY` and `NANO_GPG_PROVISIONING_PROFILE` to a compatible Developer ID identity and profile and run `./scripts/build-app.sh`. Other teams need their own bundle identifier, entitlements and Keychain access group. Use disposable keys when testing.

## License

The Nano GPG application code is [MIT licensed](LICENSE). Bundled GnuPG and its libraries retain their upstream licenses. Each release includes the matching sources, Homebrew recipes and patches.
