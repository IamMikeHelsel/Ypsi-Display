"""Build and integrity checks with no network or release credentials."""

from pathlib import Path
import re
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from xml.etree import ElementTree

import build


class SiteTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.output = Path(temp.name) / "web"
        self.archive = self.output.parent / "Ypsi-v1.0.0.zip"
        self.archive.write_bytes(b"fixture")
        self.archive.with_suffix(".zip.sha256").write_text("fixture")

    def test_preview_files_links_and_symbols(self):
        build.build(self.output)
        html = (self.output / "index.html").read_text()
        self.assertNotIn("downloads/", html)
        self.assertNotRegex(html, r"github\.com/IamMikeHelsel/Ypsi(?!-Display)")
        self.assertIn('href="https://github.com/IamMikeHelsel/Ypsi-Display"', html)
        self.assertIn('href="https://github.com/IamMikeHelsel/homebrew-ypsi"', html)
        self.assertIn("Xcode 26", html)
        self.assertNotIn("Download for Mac", html)
        self.assertIn('rel="canonical" href="' + build.HOST, html)
        self.assertEqual(
            set(p.name for p in self.output.iterdir()),
            {
                *build.FILES,
                "index.html",
                "twilight.jpg",
                "robots.txt",
                "sitemap.xml",
                "_headers",
            },
        )
        self.assertEqual(
            ElementTree.parse(self.output / "sitemap.xml").findtext(".//{*}loc"),
            build.HOST,
        )
        symbols = {
            entry.get("id")
            for entry in ElementTree.parse(self.output / "icons.svg").getroot()
        }
        ids = re.findall(r' id="([^"]+)"', html)
        self.assertEqual(len(ids), len(set(ids)))
        for url in re.findall(r'(?:src|href)="([^"]+)"', html):
            if url.startswith("#"):
                self.assertIn(url[1:], ids)
            elif url.startswith("icons.svg#"):
                self.assertIn(url.split("#")[1], symbols)
            elif not url.startswith(("https://", "mailto:")):
                self.assertTrue((self.output / url).is_file(), url)
        with self.assertRaises(FileExistsError):
            build.build(self.output)

    def test_compatibility_is_readable_without_javascript(self):
        build.build(self.output)
        html = (self.output / "index.html").read_text()
        for label in (
            "Free · macOS 26+",
            "Supported Macs",
            "Intel on macOS 26",
            "MacBook Neo",
            "DDC/CI",
            "Dell U2720Q",
            "docs/compatibility.md",
        ):
            self.assertIn(label, html)
        self.assertNotIn('src="https://', html)

    def test_candidate_name_refused(self):
        with self.assertRaises(ValueError):
            build.build(self.output, self.archive.with_name("Ypsi-candidate.zip"))
        self.assertFalse(self.output.exists())

    @patch(
        "build.subprocess.run", side_effect=subprocess.CalledProcessError(1, "verify")
    )
    def test_verifier_failure_leaves_no_public_files(self, run):
        with self.assertRaises(subprocess.CalledProcessError):
            build.build(self.output, self.archive)
        run.assert_called_once()
        self.assertFalse(self.output.exists())

    @patch("build.subprocess.run")
    def test_release_links_use_the_verified_archive(self, run):
        build.build(self.output, self.archive)
        run.assert_called_once()
        self.assertTrue(run.call_args.kwargs["check"])
        command = run.call_args.args[0]
        self.assertEqual(command[1], build.HERE.parent / "scripts/package.py")
        self.assertEqual(command[2], "verify")
        self.assertEqual(command[3].name, self.archive.name)
        self.assertNotEqual(command[3], self.archive)
        html = (self.output / "index.html").read_text()
        self.assertNotIn("source preview builds", html)
        self.assertNotIn("Build with Homebrew", html)
        self.assertIn("docs/compatibility.md", html)
        self.assertEqual(html.count('href="downloads/Ypsi-v1.0.0.zip"'), 2)
        for path in [self.archive, self.archive.with_suffix(".zip.sha256")]:
            self.assertIn('href="downloads/' + path.name + '"', html)
            self.assertEqual(
                path.read_bytes(), (self.output / "downloads" / path.name).read_bytes()
            )


if __name__ == "__main__":
    unittest.main()
