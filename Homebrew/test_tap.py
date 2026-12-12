"""Fixture tests for the tap staging boundary. No release credentials or network access."""

import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import prepare_tap


class TapTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        directory = Path(folder.name)
        self.output = directory / "tap"
        self.archive = directory / "Ypsi-v1.1.0.zip"
        self.archive.write_bytes(b"offline syntax fixture")
        self.digest = hashlib.sha256(self.archive.read_bytes()).hexdigest()
        self.checksum = self.archive.with_suffix(".zip.sha256")
        self.checksum.write_text(f"{self.digest}  {self.archive.name}\n")
        self.metadata = dict(tag_name="v1.1.0", draft=False, prerelease=False, published_at="2026-12-12")
        self.files = {f.name: f.read_bytes() for f in [self.archive, self.checksum]}

    def fetch_fixture(self, url, path, limit):
        if url == "https://api.github.com/repos/IamMikeHelsel/Ypsi-Display/releases/tags/v1.1.0":
            path.write_text(json.dumps(self.metadata))
        else:
            base = "https://github.com/IamMikeHelsel/Ypsi-Display/releases/download/v1.1.0/"
            self.assertTrue(url.startswith(base))
            path.write_bytes(self.files[url[len(base) :]])

    def test_fixture_stages_only_public_files_with_locked_version(self):
        with patch("prepare_tap.subprocess.run") as gate, patch("prepare_tap.fetch", self.fetch_fixture):
            prepare_tap.prepare(self.archive, self.output, verify_public=True)
        gate.assert_called_once()
        self.assertEqual(gate.call_args.args[0][1], prepare_tap.HERE.parent / "scripts/package.py")
        self.assertEqual(gate.call_args.args[0][2], "verify")
        self.assertTrue(gate.call_args.kwargs["check"])
        self.assertEqual(
            {str(p.relative_to(self.output)) for p in self.output.rglob("*") if p.is_file()},
            {"README.md", "LICENSE", "Casks/README.md", "Casks/ypsi.rb"},
        )
        text = (self.output / "Casks/ypsi.rb").read_text()
        self.assertIn('version "1.1.0"', text)
        self.assertIn(f'sha256 "{self.digest}"', text)
        self.assertIn(
            "github.com/IamMikeHelsel/Ypsi-Display/releases/download/v#{version}/Ypsi-v#{version}.zip", text
        )
        self.assertIn('app "Ypsi.app"', text)
        self.assertNotIn(":no_check", text)
        with self.assertRaises(FileExistsError):
            prepare_tap.prepare(self.archive, self.output)

    def test_invalid_archive_cannot_reach_network_or_create_a_tap(self):
        with patch("prepare_tap.fetch") as network, self.assertRaises(subprocess.CalledProcessError):
            prepare_tap.prepare(self.archive, self.output, verify_public=True)
        network.assert_not_called()
        self.assertFalse(self.output.exists())

    def test_candidates_and_prerelease_names_are_rejected(self):
        for name in ["Ypsi-candidate.zip", "Ypsi-v1.1.0-beta.zip", "Ypsi-v1.1.zip"]:
            with self.subTest(name=name), self.assertRaises(ValueError):
                prepare_tap.prepare(self.archive.with_name(name), self.output)
        self.assertFalse(self.output.exists())

    def test_release_identity_and_public_assets_must_match(self):
        with patch("prepare_tap.subprocess.run"), patch("prepare_tap.fetch", self.fetch_fixture):
            for field, value in [
                ("tag_name", "v1.1.1"),
                ("draft", True),
                ("prerelease", True),
                ("published_at", None),
            ]:
                with self.subTest(field=field), patch.dict(self.metadata, {field: value}), self.assertRaises(
                    ValueError
                ):
                    prepare_tap.prepare(self.archive, self.output, verify_public=True)
                self.assertFalse(self.output.exists())
            for file in self.files.copy():
                with self.subTest(file=file), patch.dict(self.files, {file: b"tampered"}), self.assertRaises(
                    ValueError
                ):
                    prepare_tap.prepare(self.archive, self.output, verify_public=True)
                self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()
