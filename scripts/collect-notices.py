#!/usr/bin/env python3
"""Copy upstream legal texts from the same source archives distributed with the app."""
from pathlib import Path
import sys
import tarfile


def collect(archive, destination):
    found = False
    with tarfile.open(archive) as source:
        for member in source:
            path = Path(member.name)
            if not member.isfile() or len(path.parts) != 2 or path.is_absolute():
                continue
            if not path.name.startswith(("COPYING", "LICENSE", "NOTICE", "AUTHORS")):
                continue
            if member.size > 2_000_000:
                raise ValueError("Unexpected notice size")
            destination.mkdir(parents=True, exist_ok=True)
            with source.extractfile(member) as handle:
                (destination / path.name).write_bytes(handle.read())
            found |= path.name.startswith(("COPYING", "LICENSE")) and member.size > 0
    if not found:
        raise ValueError(f"No license text for {archive.name}")


def main(root, output):
    output.mkdir()
    for arch in ("arm64", "x86_64"):
        archives = sorted((root / arch / "source").iterdir())
        if not archives:
            raise ValueError(f"No source archives for {arch}")
        for archive in archives:
            collect(archive, output / arch / archive.name.split("--")[-1])
    (output / "README.md").write_text(
        "# Bundled GnuPG and libraries\n\n"
        "The MIT license covers Nano GPG's own code. These components retain their upstream "
        "licenses. Their library paths were changed so they can run from the app bundle. "
        "The matching source archives, Homebrew formulas and patches for each architecture "
        "are in the sources ZIP beside this disk image on GitHub Releases.\n"
    )


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
