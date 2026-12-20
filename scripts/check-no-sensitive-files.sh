#!/bin/sh
set -eu
git ls-files -z | python3 -c '
import sys
bad = []
for raw in sys.stdin.buffer.read().split(b"\0"):
    if not raw:
        continue
    path = raw.decode("utf-8", "replace")
    lower = path.lower()
    if lower.startswith("local/") or lower.endswith((".asc", ".gpg", ".pgp", ".db", ".sqlite", ".enc", ".key", ".pem", ".p12", ".txt")):
        bad.append(path)
        continue
    try:
        with open(path, "rb") as stream:
            for line in stream:
                stripped = line.lstrip()
                if stripped.startswith((b"-----BEGIN PGP PRIVATE KEY BLOCK-----", b"-----BEGIN PGP MESSAGE-----")):
                    bad.append(path)
                    break
    except OSError:
        bad.append(path)
if bad:
    print("Sensitive material is tracked:", *bad, sep="\n", file=sys.stderr)
    sys.exit(1)
'
