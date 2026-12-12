"""Regression tests for ZIP staging and validation. No signing credentials required."""

import stat
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

import package


class PackageTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.directory = Path(folder.name)
        self.archive = self.directory / "Ypsi-v1.0.0.zip"
        app = self.directory / "Ypsi.app"
        app.mkdir()
        (app / "fixture").write_bytes(b"round-trip fixture")

    def test_release_checks_unpacked_fixture_and_versioned_checksum(self):
        def check_fixture(app, tag, *, release):
            self.assertEqual((app / "fixture").read_bytes(), b"round-trip fixture")
            self.assertTrue(release)
            self.assertEqual(tag, "v1.0.0")
            return tag

        with patch("package.verify_app", side_effect=check_fixture) as verify, patch("builtins.print"):
            package.package(self.directory, "v1.0.0", release=True)
            self.assertEqual(package.verify_zip(self.archive, release=True), "v1.0.0")
            self.assertEqual(verify.call_count, 2)
        self.archive.write_bytes(b"modified")
        with self.assertRaisesRegex(ValueError, "checksum"):
            package.verify_zip(self.archive, release=True)

    def test_failed_verification_leaves_no_public_files(self):
        with patch("package.verify_app", side_effect=subprocess.CalledProcessError(65, "stapler")):
            with self.assertRaises(subprocess.CalledProcessError):
                package.package(self.directory, "v1.0.0", release=True)
        self.assertEqual(list(self.directory.glob("Ypsi-v*")), [])

    def test_candidate_name_cannot_be_verified_as_release(self):
        with self.assertRaisesRegex(ValueError, "Expected Ypsi"):
            package.verify_zip(self.directory / "Ypsi-candidate.zip", release=True)

    def test_unexpected_zip_contents_are_rejected_before_extraction(self):
        for name, mode in [
            ("Ypsi.app/Contents/../../outside", stat.S_IFREG),
            ("extra.app/Contents/executable", stat.S_IFREG),
            ("Ypsi.app/Contents/link", stat.S_IFLNK),
            ("__MACOSX/extra.app", stat.S_IFREG),
        ]:
            with self.subTest(name=name):
                with zipfile.ZipFile(self.archive, "w") as fixture:
                    entry = zipfile.ZipInfo(name)
                    entry.external_attr = (mode | 0o644) << 16
                    fixture.writestr(entry, b"fixture")
                self.archive.with_suffix(".zip.sha256").write_text(package.checksum(self.archive))
                with patch("package.subprocess.run") as run, self.assertRaises(ValueError):
                    package.verify_zip(self.archive, release=True)
                run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
