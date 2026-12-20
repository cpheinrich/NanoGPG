#!/usr/bin/env python3
"""Package source archives and Homebrew recipes matching the bundled runtime."""

import json
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
from urllib.request import urlopen


def brew(*args: str) -> str:
    return subprocess.check_output(["brew", *args], text=True).strip()


def download_checked(url: str, expected: str) -> bytes:
    with urlopen(url, timeout=30) as response:
        source = response.read()
    if hashlib.sha256(source).hexdigest() != expected:
        raise SystemExit(f"Source checksum mismatch: {url}")
    return source


def formula_recipe(info: dict) -> bytes:
    if info["tap"] != "homebrew/core":
        raise SystemExit(f"Unsupported Homebrew tap for {info['name']}: {info['tap']}")
    url = ("https://raw.githubusercontent.com/Homebrew/homebrew-core/"
           f"{info['tap_git_head']}/{info['ruby_source_path']}")
    return download_checked(url, info["ruby_source_checksum"]["sha256"])


def main(runtime_manifest: Path, destination: Path) -> None:
    installed = json.loads(runtime_manifest.read_text())
    source_dir = destination / "source"
    formula_dir = destination / "homebrew-formula"
    patch_dir = destination / "patches"
    source_dir.mkdir(parents=True)
    formula_dir.mkdir(parents=True)
    patch_dir.mkdir(parents=True)
    for formula, installed_version in installed.items():
        info = json.loads(brew("info", "--json=v2", formula))["formulae"][0]
        current_version = info["versions"]["stable"]
        revision = info["revision"]
        formula_version = f"{current_version}_{revision}" if revision else current_version
        if installed_version != formula_version:
            raise SystemExit(f"{formula}: installed {installed_version}, formula source {formula_version}")
        brew("fetch", "--build-from-source", formula)
        cached = Path(brew("--cache", "--build-from-source", formula))
        if not cached.is_file():
            raise SystemExit(f"Source archive missing for {formula}")
        shutil.copy2(cached, source_dir / cached.name)
        (formula_dir / f"{formula}.rb").write_bytes(formula_recipe(info))
        for index, patch in enumerate(info["patches"], start=1):
            if not patch.get("url") or not patch.get("sha256"):
                raise SystemExit(f"Cannot package patch for {formula}")
            (patch_dir / f"{formula}-{index}.patch").write_bytes(
                download_checked(patch["url"], patch["sha256"]))
    (destination / "manifest.json").write_text(json.dumps(installed, sort_keys=True, indent=2) + "\n")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: collect-gnupg-sources.py runtime-manifest destination")
    main(*(Path(argument) for argument in sys.argv[1:]))
