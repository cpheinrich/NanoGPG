#!/usr/bin/env python3
"""Copy GnuPG and its non-system Mach-O dependencies into one architecture directory."""

import argparse
import json
from pathlib import Path
import platform
import shutil
import subprocess


def dependencies(binary: Path) -> list[str]:
    output = subprocess.check_output(["otool", "-L", str(binary)], text=True)
    return [line.strip().split(" (", 1)[0] for line in output.splitlines()[1:]]


def formula_version(source: Path) -> tuple[str, str]:
    parts = source.resolve().parts
    if "Cellar" not in parts:
        raise SystemExit(f"Cannot identify Homebrew source for {source}")
    index = parts.index("Cellar")
    return parts[index + 1], parts[index + 2]


def copy_binaries(source_bin: Path, bin_dir: Path) -> list[Path]:
    copied = []
    for name in ("gpg", "gpg-agent", "gpgconf"):
        source = source_bin / name
        if not source.is_file():
            raise SystemExit(f"Missing GnuPG helper: {source}")
        target = bin_dir / name
        shutil.copy2(source, target)
        copied.append(target)
    return copied


def relocate_dependencies(binary: Path, bin_dir: Path, lib_dir: Path,
                          formulas: dict[str, str]) -> list[Path]:
    discovered = []
    for dependency in dependencies(binary):
        if dependency.startswith(("/usr/lib/", "/System/Library/")):
            continue
        if not dependency.startswith("/"):
            raise SystemExit(f"Unresolved dependency in {binary}: {dependency}")
        source = Path(dependency).resolve()
        if not source.is_file():
            raise SystemExit(f"Missing dependency: {dependency}")
        formula, version = formula_version(source)
        formulas[formula] = version
        target = lib_dir / source.name
        if not target.exists():
            shutil.copy2(source, target)
            discovered.append(target)
        relative = "../lib/" if binary.parent == bin_dir else ""
        subprocess.check_call(["install_name_tool", "-change", dependency,
                               f"@loader_path/{relative}{target.name}", str(binary)])
    if binary.parent == lib_dir:
        subprocess.check_call(["install_name_tool", "-id",
                               f"@rpath/{binary.name}", str(binary)])
    return discovered


def copy_runtime(destination: Path, source_bin: Path) -> None:
    bin_dir = destination / "bin"
    lib_dir = destination / "lib"
    bin_dir.mkdir(parents=True, exist_ok=True)
    lib_dir.mkdir(parents=True, exist_ok=True)
    pending = copy_binaries(source_bin, bin_dir)
    formulas = dict(formula_version(source_bin / name) for name in ("gpg", "gpg-agent", "gpgconf"))

    seen = set()
    while pending:
        binary = pending.pop()
        if binary in seen:
            continue
        seen.add(binary)
        pending.extend(relocate_dependencies(binary, bin_dir, lib_dir, formulas))

    for binary in seen:
        subprocess.check_call(["codesign", "--force", "--sign", "-", str(binary)],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    (destination / "manifest.json").write_text(json.dumps(formulas, sort_keys=True, indent=2) + "\n")
    print(f"Bundled {len(seen)} GnuPG binaries and libraries in {destination}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("destination", type=Path)
    parser.add_argument("--gpg-bin", type=Path,
                        default=Path(shutil.which("gpg") or "/opt/homebrew/bin/gpg").parent)
    args = parser.parse_args()
    architecture = platform.machine()
    if architecture not in ("arm64", "x86_64"):
        raise SystemExit(f"Unsupported architecture: {architecture}")
    copy_runtime(args.destination / architecture, args.gpg_bin)
