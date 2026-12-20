import runpy
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch, MagicMock

verify = runpy.run_path(str(Path(__file__).with_name("verify-runtime.py")))


class RuntimeTests(unittest.TestCase):
    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.directory = Path(root.name)
        (self.directory / "lib").mkdir()
        (self.directory / "lib/libtest.dylib").touch()

    def check(self, path, minimum="15.0"):
        commands = f"""Load command 1
          cmd LC_BUILD_VERSION
          minos 15.0
        Load command 2
          cmd LC_LOAD_DYLIB
          name {path} (offset 24)
        """
        verify["check_load_commands"](self.directory / "bin/gpg", self.directory, minimum, commands)

    def test_relocated_and_system(self):
        self.check("@loader_path/../lib/libtest.dylib")
        self.check("/usr/lib/libz.1.dylib", "15")

    def test_unsupported_os(self):
        with self.assertRaisesRegex(ValueError, "minimum OS"):
            self.check("/usr/lib/libz.1.dylib", "14.9")

    def test_missing_and_external(self):
        for name in ("@loader_path/../lib/missing", "/opt/homebrew/lib/libtest.dylib",
                     "@loader_path/../../outside", "@rpath/libtest.dylib"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                self.check(name)

    def test_only_arm64_app_helpers_and_sources(self):
        contents = self.directory / "Contents"
        runtime = contents / "Helpers/GnuPG"
        sources = self.directory / "sources"
        for root in (runtime, sources):
            (root / "arm64").mkdir(parents=True)
        check = verify["verify_architecture"]
        with patch.dict(check.__globals__, output=lambda *args: "arm64 x86_64"):
            with self.assertRaisesRegex(ValueError, "arm64-only app"):
                check(contents, sources)
        with patch.dict(check.__globals__, output=lambda *args: "arm64"):
            check(contents, sources)
            for root in (runtime, sources):
                (root / "extra").mkdir()
                with self.assertRaisesRegex(ValueError, "only the arm64"):
                    check(contents, sources)
                (root / "extra").rmdir()

    def test_bottle_must_match_locked_digest_before_unpack(self):
        fetch = runpy.run_path(str(Path(__file__).with_name("bundle-gnupg.py")))["bottle"]
        response = MagicMock()
        response.return_value.__enter__.return_value.read.return_value = b"bad archive"
        with patch.dict(fetch.__globals__, urlopen=response):
            with self.assertRaisesRegex(ValueError, "checksum"):
                fetch("gnupg", "0" * 64)

    def test_manifest_mismatch(self):
        resources = self.directory / "Contents/Resources"
        resources.mkdir(parents=True)
        (resources / "GnuPG-arm64-manifest.json").write_text('{"gnupg":"2.5.24"}')
        (self.directory / "arm64").mkdir()
        (self.directory / "arm64/manifest.json").write_text('{"gnupg":"2.5.21"}')
        with self.assertRaisesRegex(ValueError, "manifests differ"):
            verify["check_sources"](self.directory, self.directory, "arm64")


if __name__ == "__main__":
    unittest.main()
