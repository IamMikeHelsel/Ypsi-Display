"""Regression tests for ZIP staging and validation. No signing credentials required."""

import stat
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

import package


class NoticeTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.app = self.root / "Ypsi.app"
        self.resources = self.app / "Contents/Resources"
        self.resources.mkdir(parents=True)
        self.notices = {name: (package.ROOT / name).read_bytes() for name in ("EULA.txt", "LICENSE")}
        for name, data in self.notices.items():
            (self.root / name).write_bytes(data)
            (self.resources / name).write_bytes(data)
        patcher = patch("package.ROOT", self.root)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_verbatim_regular_notices_are_accepted(self):
        package.verify_notices(self.app)

    def test_missing_or_linked_notice_on_either_side_is_rejected(self):
        for name, data in self.notices.items():
            for directory, other in ((self.root, self.resources), (self.resources, self.root)):
                with self.subTest(name=name, directory=directory):
                    path = directory / name
                    path.unlink()
                    with self.assertRaisesRegex(ValueError, "regular notice file"):
                        package.verify_notices(self.app)
                    path.symlink_to(other / name)
                    with self.assertRaisesRegex(ValueError, "regular notice file"):
                        package.verify_notices(self.app)
                    path.unlink()
                    path.write_bytes(data)

    def test_linked_resources_are_rejected(self):
        target = self.resources.rename(self.root / "Resources")
        self.resources.symlink_to(target, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "linked directory"):
            package.verify_notices(self.app)

    def test_identical_but_unreadable_notices_are_rejected(self):
        for data in (b" \n", b"notice\x00", b"\xff"):
            with self.subTest(data=data):
                for directory in (self.root, self.resources):
                    (directory / "EULA.txt").write_bytes(data)
                with self.assertRaises(ValueError):
                    package.verify_notices(self.app)

    def test_changed_notices_abort_candidate_and_release_after_extraction(self):
        for name, data in self.notices.items():
            (self.resources / name).write_bytes(data + b"\n")
            for release in (False, True):
                with self.subTest(name=name, release=release):
                    with self.assertRaisesRegex(ValueError, "differs from the project original"):
                        package.package(self.root, "v1.0.0", release=release)
                    self.assertEqual(list(self.root.glob("Ypsi-*.zip*")), [])
            (self.resources / name).write_bytes(data)


class PackageTests(unittest.TestCase):
    def test_reject_old_build_or_inconsistent_project_settings(self):
        project = "MARKETING_VERSION = 1.1.0;\nCURRENT_PROJECT_VERSION = 5;\n"
        info = dict(CFBundleShortVersionString="1.1.0", CFBundleVersion="5")
        package.verify_project_version(info, project)
        for other in ["4", "05", None]:
            with self.subTest(build=other), self.assertRaisesRegex(ValueError, "CFBundleVersion"):
                package.verify_project_version(dict(info, CFBundleVersion=other), project)
        with self.assertRaises(ValueError):
            package.verify_project_version(info, project + "CURRENT_PROJECT_VERSION = 4;")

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
