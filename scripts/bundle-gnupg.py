#!/usr/bin/env python3
"""Bundle checksum-pinned Apple silicon macOS 15 bottles, even on a newer build host."""
import hashlib
import io
import json
from pathlib import Path
import platform
import re
import subprocess
import sys
import tarfile
from urllib.request import Request, urlopen

HELPERS = {"bin/gpg", "bin/gpg-agent", "bin/gpgconf"}
LOCK = Path(__file__).with_name("gnupg-bottles.json")


def bottle(name, digest):
    url = f"https://ghcr.io/v2/homebrew/core/{name}/blobs/sha256:{digest}"
    # Homebrew's anonymous access token for public bottles.
    with urlopen(Request(url, headers={"Authorization": "Bearer QQ=="}), timeout=90) as response:
        data = response.read()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"Unexpected bottle checksum for {name}")
    return tarfile.open(fileobj=io.BytesIO(data), mode="r:gz")


def copy_member(archive, name, destination):
    member = archive.getmember(name)
    if member.issym() and Path(member.linkname).name == member.linkname:
        member = archive.getmember(str(Path(name).with_name(member.linkname)))
    if not member.isfile():
        raise ValueError(f"Expected a regular file for {name}")
    with archive.extractfile(member) as source:
        destination.write_bytes(source.read())
    destination.chmod(0o755)


def bundle(root):
    lock = json.loads(LOCK.read_text())
    (root / "bin").mkdir(parents=True)
    (root / "lib").mkdir()
    pending = [("gnupg", path) for path in sorted(HELPERS)]
    copied = {}
    archives = {}
    while pending:
        formula, relative = pending.pop()
        target = root / relative
        if target in copied:
            if copied[target] != formula:
                raise ValueError(f"Ambiguous dependency {relative}")
            continue
        if formula not in archives:
            archives[formula] = bottle(formula, lock[formula]["sha256"])
        copy_member(archives[formula], f"{formula}/{lock[formula]['version']}/{relative}", target)
        copied[target] = formula
        deps = subprocess.check_output(["otool", "-L", target], text=True).splitlines()[1:]
        if target.parent == root / "lib":
            subprocess.run(["install_name_tool", "-id", f"@rpath/{target.name}", target], check=True)
            deps = deps[1:]  # A dylib's first entry is its own install name.
        for line in deps:
            dep = line.strip().split(" (", 1)[0]
            if dep.startswith(("/usr/lib/", "/System/Library/")):
                continue
            match = re.fullmatch(r"(?:@@HOMEBREW_PREFIX@@|/opt/homebrew)/opt/([\w.-]+)/lib/([\w.+-]+\.dylib)", dep)
            if not match:
                raise ValueError(f"Unexpected dependency {dep}")
            package, filename = match.groups()
            pending.append((package, "lib/" + filename))
            local = "../lib/" if target.parent == root / "bin" else ""
            subprocess.run(["install_name_tool", "-change", dep, f"@loader_path/{local}{filename}", target], check=True)
        subprocess.run(["codesign", "--force", "--sign", "-", target], check=True)
    if set(archives) != set(lock):
        raise ValueError("Runtime dependency inventory differs from the bottle lock")
    versions = {name: data["version"] for name, data in lock.items()}
    (root / "manifest.json").write_text(json.dumps(versions, sort_keys=True, indent=2) + "\n")


if __name__ == "__main__":
    if platform.machine() != "arm64" or len(sys.argv) != 2:
        raise SystemExit("Run on Apple silicon with one output directory")
    bundle(Path(sys.argv[1]) / "arm64")
