# Direct distribution of Nano GPG

The direct-download build is a signed Apple silicon Mac app inside a notarized disk image.
The candidate requires macOS 15 or later because of the deployment targets of the bundled
GnuPG tools and libraries. A Homebrew installation is only needed when building the runtimes.
The signed app carries its own copies and a set of third-party notices.

## First public import

From the clean, reviewed private checkout run
`python3 .github/export-public-source.py /path/to/new-directory`. The destination must be
outside the checkout. This private tool stages an allowlisted snapshot without Git history,
old coordination records or signing credentials. It creates a read-only public release
preflight. Inspect all files, scan the export and its metadata, build it from scratch and
check public workflows before creating a new root commit with a public-safe author address.
Never expose the private repository. Use the ordinary public PR flow for subsequent changes.

## Update GnuPG

Use the arm64_sequoia bottles from the Homebrew formula API, even on newer build
hosts. Record each formula version including any nonzero revision and the SHA-256
of that bottle in scripts/gnupg-bottles.json. Review dependency changes, refresh
the lock when formulas change, and verify the corresponding sources before signing.
A missing dependency, mismatched digest or incompatible deployment target blocks release.

## Prepare a release

1. Use a reviewed PR to increment both versions in `Resources/Info.plist`. Run
   `swift test`, `python3 scripts/test-verify-runtime.py`, and
   `./scripts/check-no-sensitive-files.sh`. Inspect the code, tests, release assets,
   screenshots and Git history for personal data. Do not use real keys in checks.
2. Keep the public project checks and release preflight on
   [Morpheus Workflows](https://github.com/morpheus-enterprises/morpheus-workflows).
   Keep signing credentials in the isolated private release project. Confirm a reviewed
   public merge and successful main preflight. Compare the files in the two clean
   checkouts using `scripts/compare-release-inputs.sh /path/to/public/checkout`.
   Record both commit IDs. Resolve any differences before signing.
3. Run the private **Release** workflow on main with the exact version, without a v.
   It uses the SHA returned by Morpheus preflight. The private Apple silicon runner builds
   and tests a single arm64 runtime. It collects matching sources, recipes and patches. The signing job uses a temporary keychain and an existing
   Developer ID profile. The Keychain access group and bundle identity must stay
   compatible with existing installations.
4. Require a green run including the independent install job. The workflow stages a **draft**.
   Never promote a draft from a failed run. Verify the draft's exact four files against
   the known digests. Keep the matching sources ZIP and its checksum with the DMG and
   its checksum. The MIT license covers this project's code. Upstream components
   retain their licenses. Review the notices and source contents for every new version.
5. On a clean Mac use `./scripts/test-install.sh Nano-GPG-X.Y.Z.dmg` for a package
   check. It mounts the image read-only, copies the app, ejects the image, verifies
   its identity, checks notarization and tests its GnuPG helpers with disposable keys.
   It does not open a user's vault or replace an installed app.

## Acceptance and publication

Separately, install via Finder with quarantine intact on clean Apple silicon
accounts without GnuPG or development tools. Launch the copy from Applications. Test
offline key creation, backup export and reimport, recipient import, encryption and decryption,
wrong-passphrase rejection, relaunch, explicit executable selection and reset.
Use synthetic fixtures to test upgrades from the last signed build, including a custom
vault location, a conflicting destination and an unreadable vault. Do not proceed on a
data discrepancy or launch failure.

Verify the reviewed public main SHA again before publishing. Create a release targeting
that exact public SHA. Upload only the four verified files. Do not copy private history,
private workflow logs or generated private release notes. Resolve the public tag to the
reviewed commit, download all four files without credentials and compare them to the
original digests. Repeat the installation checks. Only then update the website version,
release and checksum links in a reviewed website PR. Recheck the deployed links as a
signed-out visitor. Keep the previous verified version available during this process.
