#!/usr/bin/env python3
"""Check the actual shipped helpers, including transitive libraries, before signing."""
import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def version(number):
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", number):
        raise ValueError(f"Invalid macOS version: {number}")
    return tuple(map(int, (number + ".0.0").split(".")[:3]))


def check_load_commands(binary, runtime, minimum, commands):
    targets = re.findall(r"^\s*minos\s+([\d.]+)", commands, re.M)
    if len(targets) != 1 or version(targets[0]) > version(minimum):
        raise ValueError(f"{binary.name}: minimum OS {targets} incompatible with macOS {minimum}")
    for command in commands.split("Load command "):
        if not re.search(r"\bcmd LC_(?:LOAD|LOAD_WEAK|REEXPORT|LOAD_UPWARD)_DYLIB\b", command):
            continue
        match = re.search(r"^\s*name (.+) \(offset \d+\)", command, re.M)
        dep = match.group(1) if match else ""
        if dep.startswith(("/usr/lib/", "/System/Library/")) and ".." not in Path(dep).parts:
            continue
        if not dep.startswith("@loader_path/"):
            raise ValueError(f"{binary.name}: non-relocatable library {dep}")
        destination = (binary.parent / dep[len("@loader_path/"):]).resolve()
        if destination.parent != runtime.resolve() / "lib" or not destination.is_file():
            raise ValueError(f"{binary.name}: missing or external library {dep}")


def check_runtime(root, arch, minimum):
    directory = root / arch
    for name in ("gpg", "gpgconf", "gpg-agent"):
        helper = directory / "bin" / name
        if not helper.is_file() or not helper.stat().st_mode & 0o111:
            raise ValueError(f"Missing executable {arch}/{name}")
    for binary in directory.rglob("*"):
        if binary.is_symlink():
            raise ValueError(f"Unexpected symlink {binary.name}")
        if binary.is_dir() or binary == directory / "manifest.json":
            continue
        if output("lipo", "-archs", binary) != arch:
            raise ValueError(f"{binary.name}: expected {arch}")
        check_load_commands(binary, directory, minimum, output("otool", "-l", binary))


def check_sources(app, sources, arch):
    manifest = app / "Contents/Resources" / f"GnuPG-{arch}-manifest.json"
    installed = json.loads(manifest.read_bytes())
    packaged = json.loads((sources / arch / "manifest.json").read_bytes())
    if "gnupg" not in installed or installed != packaged:
        raise ValueError(f"{arch}: bundled and source manifests differ")
    for formula in installed:
        recipe = sources / arch / "homebrew-formula" / f"{formula}.rb"
        if not recipe.is_file() or not recipe.stat().st_size:
            raise ValueError(f"{arch}: missing source recipe for {formula}")
    archives = [p for p in (sources / arch / "source").iterdir() if p.is_file() and p.stat().st_size]
    if len(archives) != len(installed):
        raise ValueError(f"{arch}: wrong number of source archives")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("sources", type=Path)
    args = parser.parse_args()
    contents = args.app / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    verify_architecture(contents, args.sources)
    check_runtime(contents / "Helpers/GnuPG", "arm64", info["LSMinimumSystemVersion"])
    check_sources(args.app, args.sources, "arm64")
    print("arm64: runtime, deployment target and source inventory verified")


def verify_architecture(contents, sources):
    if output("lipo", "-archs", contents / "MacOS/NanoGPG") != "arm64":
        raise ValueError("Expected an arm64-only app")
    for root in (contents / "Helpers/GnuPG", sources):
        if {child.name for child in root.iterdir()} != {"arm64"}:
            raise ValueError("Expected only the arm64 directory")


if __name__ == "__main__":
    main()
