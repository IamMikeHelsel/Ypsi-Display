"""Build and integrity checks with no network or release credentials."""

import hashlib
from html.parser import HTMLParser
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
        self.assertIn('property="og:image" content="' + build.HOST + 'share.jpg"', html)
        self.assertEqual(
            (self.output / "share.jpg").read_bytes(),
            (build.HERE / "share.jpg").read_bytes(),
        )
        self.assertFalse((self.output / "ShareCard.swift").exists())
        self.assertNotIn("Download for Mac", html)
        self.assertIn('rel="canonical" href="' + build.HOST, html)
        self.assertEqual(
            set(p.name for p in self.output.iterdir()),
            {
                *build.FILES,
                "EULA.txt",
                "LICENSE.txt",
                "index.html",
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
                self.assertTrue((self.output / url.partition("?")[0]).is_file(), url)
        with self.assertRaises(FileExistsError):
            build.build(self.output)

    def test_preview_explains_and_exposes_both_install_methods_without_scripts(self):
        build.build(self.output)
        html = (self.output / "index.html").read_text()
        self.assertIn(
            'href="#availability">Install with Homebrew',
            html[: html.index('id="demo"')],
        )
        panel = html[html.index('id="availability"') : html.index('id="faq"')]
        first, alternate = panel.split("<summary>Prefer brew install Ypsi?</summary>")
        self.assertIn("<details>", first)
        for text in (
            "source preview",
            "macOS 26+",
            'href="https://brew.sh/"',
            "full Xcode 26",
            "Command Line Tools alone",
            "homebrew-ypsi/blob/main/Formula/ypsi.rb",
            "https://docs.brew.sh/Tap-Trust",
            "run its code with your permissions",
        ):
            self.assertIn(text, first[: first.index("<code>")])
        self.assertIn("<code>brew install IamMikeHelsel/ypsi/ypsi\nypsi</code>", first)
        self.assertIn(
            "<code>brew tap IamMikeHelsel/ypsi\n"
            "brew trust --formula IamMikeHelsel/ypsi/ypsi\n"
            "brew install Ypsi\nypsi</code>",
            alternate[: alternate.index("</details>")],
        )
        for method in (first, alternate):
            self.assertIn("hidden>Copy commands</button>", method)
            self.assertIn('role="status"', method)
        self.assertIn("display icon in your menu bar", panel)
        self.assertIn("mailto:mike@lab44.dev?subject=Ypsi%20feedback", panel)
        self.assertIn("/Ypsi-Display/issues/new?template=bug_report.yml", panel)

    def test_returning_visitors_get_the_current_install_controls(self):
        build.build(self.output, github_pages=True)
        html = (self.output / "index.html").read_text()
        for asset in ("style.css", "demo.js"):
            digest = hashlib.sha256((self.output / asset).read_bytes()).hexdigest()
            self.assertIn(f'"{asset}?v={digest[:16]}"', html)
            self.assertNotIn(f'"{asset}"', html)

    def test_github_pages_uses_project_path_and_relative_assets(self):
        build.build(self.output, github_pages=True)
        html = (self.output / "index.html").read_text()
        self.assertTrue((self.output / ".nojekyll").is_file())
        self.assertNotIn(build.HOST, html)
        self.assertNotRegex(html, r'(?:src|href)="/')
        self.assertIn('rel="canonical" href="' + build.PAGES_HOST + '"', html)
        self.assertIn('property="og:url" content="' + build.PAGES_HOST + '"', html)
        self.assertIn(
            'property="og:image" content="' + build.PAGES_HOST + 'share.jpg"', html
        )
        self.assertIn(
            "Sitemap: " + build.PAGES_HOST + "sitemap.xml",
            (self.output / "robots.txt").read_text(),
        )
        self.assertEqual(
            ElementTree.parse(self.output / "sitemap.xml").findtext(".//{*}loc"),
            build.PAGES_HOST,
        )
        self.assertIn("brew install IamMikeHelsel/ypsi/ypsi", html)
        self.assertFalse((self.output / "downloads").exists())

    @patch("build.subprocess.run")
    def test_terms_precede_install_and_sponsorship_is_optional(self, run):
        for archive in (None, self.archive):
            with self.subTest(archive=archive):
                folder = self.output.parent / (
                    "preview" if archive is None else "release"
                )
                build.build(folder, archive)
                html = (folder / "index.html").read_text()
                install = (
                    "brew install IamMikeHelsel/ypsi/ypsi"
                    if archive is None
                    else f'href="downloads/{archive.name}"'
                )
                before_install = html[
                    html.index("Before you install") : html.index(install)
                ]
                self.assertIn("hardware changes can persist", before_install)
                self.assertIn("switching inputs", before_install)
                footer = html[html.index("<footer") :]
                self.assertIn(
                    'href="https://github.com/IamMikeHelsel/Ypsi-Display/blob/testing/SPONSORS.md">Sponsor Ypsi',
                    footer,
                )
                for source, name in (
                    ("EULA.txt", "EULA.txt"),
                    ("LICENSE", "LICENSE.txt"),
                ):
                    self.assertIn(f'href="{name}"', before_install)
                    self.assertIn(f'href="{name}"', footer)
                    original = (build.HERE.parent / source).read_bytes()
                    self.assertEqual(original, (folder / name).read_bytes())
                    self.assertIn(
                        f"/{name}\n  Content-Type: text/plain; charset=utf-8\n",
                        (folder / "_headers").read_text(),
                    )
        run.assert_called_once()

    @patch("build.subprocess.run")
    def test_missing_or_unreadable_notices_stop_staging(self, run):
        for name in ("EULA.txt", "LICENSE.txt"):
            for data in (None, b"   ", b"\xff", b"\x00"):
                with self.subTest(name=name, data=data):
                    invalid = self.output.parent / f"{name}-{data!r}"
                    if data is not None:
                        invalid.write_bytes(data)
                    with patch.dict(build.NOTICES, {name: invalid}):
                        for archive in (None, self.archive):
                            with self.assertRaises((FileNotFoundError, ValueError)):
                                build.build(self.output, archive)
                            self.assertFalse(self.output.exists())
        run.assert_not_called()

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
        for preview_only in (
            "source preview",
            "Xcode 26",
            "Homebrew",
            "brew install",
            "brew trust",
            "homebrew-ypsi",
            "Copy commands",
        ):
            self.assertNotIn(preview_only, html)
        self.assertIn("docs/compatibility.md", html)
        self.assertIn('href="#availability">Get Ypsi for Mac', html)
        self.assertEqual(html.count('href="downloads/Ypsi-v1.0.0.zip"'), 1)
        for path in [self.archive, self.archive.with_suffix(".zip.sha256")]:
            self.assertIn('href="downloads/' + path.name + '"', html)
            self.assertEqual(
                path.read_bytes(), (self.output / "downloads" / path.name).read_bytes()
            )

    @patch("build.subprocess.run")
    def test_support_report_and_issue_templates(self, run):
        for archive in (None, self.archive):
            with self.subTest(archive=archive):
                folder = self.output.parent / (
                    "support-preview" if archive is None else "support-release"
                )
                build.build(folder, archive)
                html = (folder / "index.html").read_text()
                for text in (
                    "Copy support report",
                    "serial numbers",
                    "display IDs",
                    "issues/new?template=hardware_report.yml",
                    "issues/new?template=bug_report.yml",
                ):
                    self.assertIn(text, html)
        run.assert_called_once()

    @patch("build.subprocess.run")
    def test_strict_csp_hygiene(self, run):
        class CSPInspector(HTMLParser):
            def __init__(self):
                super().__init__()
                self.in_script = False
                self.inline_styles = []
                self.event_handlers = []
                self.bad_scripts = []
                self.script_bodies = []

            def handle_starttag(self, tag, attrs):
                attr_map = {name.lower(): value for name, value in attrs}
                for name in attr_map:
                    if name == "style":
                        self.inline_styles.append(tag)
                    elif name.startswith("on"):
                        self.event_handlers.append((tag, name))
                if tag.lower() == "script":
                    self.in_script = True
                    if not attr_map.get("src"):
                        self.bad_scripts.append(attrs)

            def handle_data(self, data):
                if self.in_script and data.strip():
                    self.script_bodies.append(data.strip())

            def handle_endtag(self, tag):
                if tag.lower() == "script":
                    self.in_script = False

        for archive in (None, self.archive):
            with self.subTest(archive=archive):
                folder = self.output.parent / (
                    "csp-preview" if archive is None else "csp-release"
                )
                build.build(folder, archive)
                html = (folder / "index.html").read_text()
                inspector = CSPInspector()
                inspector.feed(html)
                self.assertEqual(inspector.inline_styles, [])
                self.assertEqual(inspector.event_handlers, [])
                self.assertEqual(inspector.bad_scripts, [])
                self.assertEqual(inspector.script_bodies, [])
                headers = (folder / "_headers").read_text()
                self.assertRegex(headers, r"default-src\s+'self'")
                self.assertRegex(headers, r"form-action\s+'none'")
        run.assert_called_once()


if __name__ == "__main__":
    unittest.main()
