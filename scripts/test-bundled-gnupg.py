#!/usr/bin/env python3
"""Exercise the copied GnuPG binary and agent with an isolated keyring."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def run(executable: Path, agent: Path, home: Path, arguments: list[str],
        input_data: bytes = b"") -> bytes:
    environment = dict(os.environ, GNUPGHOME=str(home), PATH="/usr/bin:/bin")
    result = subprocess.run([str(executable), "--agent-program", str(agent), *arguments],
                            input=input_data, capture_output=True, env=environment, timeout=60)
    if result.returncode:
        raise SystemExit(f"Bundled GnuPG failed: {result.stderr.decode(errors='replace')[:600]}")
    return result.stdout


def test_unprotected_key(executable: Path, agent: Path, home: Path,
                         previous_fingerprints: set[str]) -> None:
    run(executable, agent, home,
        ["--batch", "--pinentry-mode", "loopback", "--passphrase-fd", "0",
         "--quick-generate-key", "Unprotected <unprotected@example.test>",
         "default", "default", "1d"], b"\n")
    listing = run(executable, agent, home,
                  ["--batch", "--with-colons", "--list-secret-keys"]).decode()
    fingerprints = [line.split(":")[9] for line in listing.splitlines() if line.startswith("fpr:")]
    added_fingerprints = [value for value in fingerprints if value not in previous_fingerprints]
    if not added_fingerprints:
        raise SystemExit("Bundled GnuPG did not create an unprotected key")
    ciphertext = run(executable, agent, home,
                     ["--batch", "--yes", "--trust-model", "always", "--armor",
                      "--recipient", added_fingerprints[0], "--encrypt"], b"without passphrase")
    plaintext = run(executable, agent, home,
                    ["--batch", "--yes", "--pinentry-mode", "loopback", "--decrypt"], ciphertext)
    if plaintext != b"without passphrase":
        raise SystemExit("Bundled GnuPG unprotected-key decrypt failed")


def main(runtime: Path) -> None:
    executable = runtime / "bin/gpg"
    agent = runtime / "bin/gpg-agent"
    gpgconf = runtime / "bin/gpgconf"
    for binary in (executable, agent, gpgconf):
        if not binary.is_file() or not os.access(binary, os.X_OK):
            raise SystemExit(f"Missing bundled executable: {binary}")
    with tempfile.TemporaryDirectory(prefix="nanogpg-", dir="/private/tmp") as temporary:
        home = Path(temporary)
        home.chmod(0o700)
        try:
            run(executable, agent, home,
                ["--batch", "--pinentry-mode", "loopback", "--passphrase-fd", "0",
                 "--quick-generate-key", "Bundle Test <bundle@example.test>", "default", "default", "1d"],
                b"bundle-test-passphrase\n")
            listing = run(executable, agent, home,
                          ["--batch", "--with-colons", "--list-secret-keys"]).decode()
            fingerprints = [line.split(":")[9] for line in listing.splitlines() if line.startswith("fpr:")]
            if len(fingerprints) < 1:
                raise SystemExit("Bundled GnuPG did not create a secret key")
            fingerprint = fingerprints[0]
            ciphertext = run(executable, agent, home,
                             ["--batch", "--yes", "--trust-model", "always", "--armor",
                              "--recipient", fingerprint, "--encrypt"], b"standalone round trip")
            if not ciphertext.startswith(b"-----BEGIN PGP MESSAGE-----"):
                raise SystemExit("Bundled GnuPG did not encrypt")
            message = home / "message.asc"
            message.write_bytes(ciphertext)
            plaintext = run(executable, agent, home,
                            ["--batch", "--yes", "--pinentry-mode", "loopback", "--passphrase-fd", "0",
                             "--decrypt", str(message)], b"bundle-test-passphrase\n")
            if plaintext != b"standalone round trip":
                raise SystemExit("Bundled GnuPG round trip failed")
            test_unprotected_key(executable, agent, home, set(fingerprints))
            print("Bundled GnuPG protected and unprotected key round trips passed")
        finally:
            subprocess.run([str(gpgconf), "--homedir", str(home), "--kill", "gpg-agent"],
                           capture_output=True, timeout=15)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: test-bundled-gnupg.py runtime-directory")
    main(Path(sys.argv[1]))
