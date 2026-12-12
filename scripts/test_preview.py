"""Offline checks for source archive integrity and the public preview notice."""

import hashlib
import io
import json
import os
from pathlib import Path
import tempfile
import tarfile
import unittest
from unittest.mock import patch

import preview


TAG = "source-1.1.0-preview.3"
ROOT = f"Ypsi-Display-{TAG}"
START = "<!-- latest-preview -->"
END = "<!-- /latest-preview -->"


def blob_id(data):
    return hashlib.sha1(f"blob {len(data)}\0".encode("ascii") + data).hexdigest()


def archive(entries):
    """Preserve order, duplicate names and special entries without extracting anything."""
    data = io.BytesIO()
    with tarfile.open(fileobj=data, mode="w:gz") as tar:
        for name, content in entries:
            member = tarfile.TarInfo(name)
            if content not in (tarfile.DIRTYPE, tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.FIFOTYPE):
                member.size = len(content)
                tar.addfile(member, io.BytesIO(content))
            else:
                member.type = content
                if member.islnk() or member.issym():
                    member.linkname = f"{ROOT}/LICENSE"
                tar.addfile(member)
    return data.getvalue()


class CredentialGuardTests(unittest.TestCase):
    def test_private_paths_refused_even_when_empty(self):
        for name in (
            "docs/.env.local",
            "AuthKey.p8",
            "Release.P12",
            "private.key",
            "Secrets.xcconfig",
            "User/UnfinishedPreview.json",
            "nested/.netrc",
        ):
            with self.subTest(path=name), self.assertRaises(ValueError):
                list(preview.check_source(name, io.BytesIO()))
        self.assertEqual(list(preview.check_source(".env.example", io.BytesIO())), [])

    def test_secret_split_across_chunks_is_refused_without_echoing_it(self):
        for value in (
            b"-----BEGIN " + b"PRIVATE KEY-----",
            b"ghp" + b"_" + b"Q" * 36,
            b"https://" + b"name" + b":sample@invalid.example",
        ):
            stream = io.BytesIO(b" " * 65534 + value)
            with self.assertRaises(ValueError) as raised:
                list(preview.check_source("file.txt", stream))
            self.assertNotIn(value.decode(), str(raised.exception))

    def test_archive_rejects_signing_material_even_when_git_blob_matches(self):
        for name in ("Signing.pfx", "config/.env", "App.keychain-db"):
            contents = b"fixture"
            with self.assertRaises(ValueError):
                preview.validate_archive(
                    archive([(ROOT + "/" + name, contents)]), {name: blob_id(contents)}
                )

    @patch.dict(os.environ, {"GH_DEBUG": "api", "GIT_TRACE": "1", "GH_TOKEN": "fixture"})
    def test_only_github_cli_receives_explicit_auth_and_no_debug_trace(self):
        with patch("preview.subprocess.check_output", return_value=b"{}") as request:
            preview.github("releases")
            self.assertEqual(request.call_args.kwargs["env"]["GH_TOKEN"], "fixture")
            self.assertNotIn("GH_DEBUG", request.call_args.kwargs["env"])
            request.return_value = "text"
            preview.git(Path("."), "status")
            self.assertNotIn("GH_TOKEN", request.call_args.kwargs["env"])
            self.assertNotIn("GIT_TRACE", request.call_args.kwargs["env"])

    def test_curl_ignores_local_config_and_auth(self):
        data = archive([(ROOT + "/file", b"data")])
        tree = "100644 blob " + blob_id(b"data") + "\tfile\0"
        with (
            patch("preview.git", return_value=tree),
            patch.dict(os.environ, {"GH_TOKEN": "fixture"}),
            patch("preview.subprocess.check_output", return_value=data) as request,
        ):
            self.assertEqual(
                preview.source_digest(Path("."), TAG, "a" * 40), hashlib.sha256(data).hexdigest()
            )
            args = request.call_args.args[0]
            self.assertEqual(args[1], "--disable")
            self.assertEqual(args[args.index("--proto-redir") + 1], "=https")
            self.assertNotIn("GH_TOKEN", request.call_args.kwargs["env"])


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        self.files = {"LICENSE": blob_id(b"MIT\n"), "Assets/icon.png": blob_id(b"\x00\xff")}
        self.entries = [(f"{ROOT}/LICENSE", b"MIT\n"), (f"{ROOT}/Assets/icon.png", b"\x00\xff")]

    def test_matching_tree_accepts_binary_data_and_directory_headers(self):
        folders = [(ROOT, tarfile.DIRTYPE), (f"{ROOT}/Assets", tarfile.DIRTYPE)]
        self.assertIsNone(preview.validate_archive(archive(folders + self.entries), self.files))

    def test_changed_missing_extra_duplicate_or_renamed_files_are_rejected(self):
        first, second = self.entries
        for problem, entries in {
            "changed": [(first[0], b"mit\n"), second],
            "missing": [first],
            "extra": [first, second, (f"{ROOT}/extra", b"")],
            "duplicate": [first, second, first],
            "renamed": [first, (f"{ROOT}/icon.png", second[1])],
            "two roots": [first, ("other/Assets/icon.png", second[1])],
        }.items():
            with self.subTest(problem=problem), self.assertRaises(ValueError):
                preview.validate_archive(archive(entries), self.files)

    def test_unsafe_paths_and_files_without_a_top_folder_are_rejected(self):
        for name in ("LICENSE", "/LICENSE", "../LICENSE", f"{ROOT}/Assets/../LICENSE"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                preview.validate_archive(
                    archive([(name, b"MIT\n")]), {"LICENSE": self.files["LICENSE"]}
                )

    def test_links_and_special_files_cannot_substitute_for_regular_files(self):
        for kind in (tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.FIFOTYPE):
            data = archive(self.entries + [(f"{ROOT}/empty", kind)])
            with self.subTest(kind=kind), self.assertRaises(ValueError):
                preview.validate_archive(data, {**self.files, "empty": blob_id(b"")})


class PreviewNoticeTests(unittest.TestCase):
    def test_block_identifies_the_preview_build_and_links_to_public_releases(self):
        summary = "Settings now shows the installed build."
        text = preview.block(TAG, 4, summary)
        self.assertTrue(text.strip().startswith(START))
        self.assertTrue(text.strip().endswith(END))
        self.assertIn("Ypsi 1.1.0 preview 3", text)
        self.assertIn("**Build 4**", text)
        self.assertIn(summary, text)
        self.assertIn("https://github.com/IamMikeHelsel/Ypsi-Display/releases", text)

    def test_block_requires_a_source_preview_tag(self):
        for tag in (
            "v1.1.0",
            "source-1.1.0",
            "source-1.1.0-preview.",
            "source-1.1.0-preview.0",
            "source-1.x.0-preview.3",
            TAG + "-extra",
        ):
            with self.subTest(tag=tag), self.assertRaises(ValueError):
                preview.block(tag, 4, "Summary")

    def test_block_rejects_invalid_build_empty_summary_or_embedded_markers(self):
        for build, summary in (
            (0, "Summary"),
            (-1, "Summary"),
            (4, ""),
            (4, "  \n"),
            (4, "Summary " + START),
            (4, END + " Summary"),
        ):
            with self.subTest(build=build, summary=summary), self.assertRaises(ValueError):
                preview.block(TAG, build, summary)

    def test_replace_block_preserves_surrounding_text_and_is_idempotent(self):
        old = f"{START}\nPrevious release.\nMore notes.\n{END}"
        new = preview.block(TAG, 4, "New preview.")
        before, after = "# Ypsi\n\n", "\n\n## Install\n"
        updated = preview.replace_block(before + old + after, new)
        self.assertEqual(updated, before + new + after)
        self.assertEqual(preview.replace_block(updated, new), updated)

    def test_replace_block_requires_exactly_one_balanced_pair_of_markers(self):
        new = preview.block(TAG, 4, "New preview.")
        old = f"{START}\nPrevious preview.\n{END}"
        for text in ("No notice", START, END, END + START, old + old, START + old, old + END):
            with self.subTest(text=text), self.assertRaises(ValueError):
                preview.replace_block(text, new)


class PublicationTests(unittest.TestCase):
    commit = "a" * 40
    annotated = "b" * 40

    def setUp(self):
        workspace = tempfile.TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.repo = Path(workspace.name)
        self.receipt = self.repo / "ypsi-preview-verified"
        self.receipt.write_text(json.dumps(dict(commit=self.commit, tag=TAG)))
        self.target = self.commit
        self.head = self.commit
        self.remote_oid = self.annotated
        self.remote_ref = "refs/tags/" + TAG
        self.remote_head = self.commit
        self.existing = []
        self.writes = []
        self.kind = "tag"
        for name, callback in (("github", self.request), ("git", self.git)):
            mock = patch.object(preview, name, side_effect=callback)
            mock.start()
            self.addCleanup(mock.stop)

    def git(self, repo, command, *args):
        if command == "show":
            if args[0].endswith("project.pbxproj"):
                return "CURRENT_PROJECT_VERSION = 4;\nMARKETING_VERSION = 1.1.0;"
            return preview.block(TAG, 4, "Check Settings.")
        if command == "rev-parse":
            if args[0] == "HEAD":
                return self.head
            return self.target if args[0].endswith("^{}") else self.annotated
        return {"tag": TAG, "branch": "testing", "cat-file": self.kind}[command]

    def request(self, path, payload=None):
        if payload is not None:
            self.assertEqual(path, "releases")
            self.writes.append(payload)
            return dict(payload, html_url="https://example.org/release")
        return {
            f"git/matching-refs/tags/{TAG}": [
                {"ref": self.remote_ref, "object": dict(type="tag", sha=self.remote_oid)}
            ],
            f"git/tags/{self.annotated}": {"object": dict(type="commit", sha=self.commit)},
            "git/ref/heads/testing": {"object": dict(sha=self.remote_head)},
            "releases?per_page=100": self.existing,
        }[path]

    @patch("preview.source_digest", return_value="9" * 64)
    def test_one_source_prerelease_only(self, checksum):
        preview.publish(self.repo, self.receipt)
        preview.publish(self.repo, self.receipt)
        self.assertEqual(len(self.writes), 1)
        new = self.writes[0]
        self.assertEqual(new["tag_name"], TAG)
        self.assertTrue(new["prerelease"])
        self.assertFalse(new["draft"])
        self.assertEqual(new["make_latest"], "false")
        self.assertIn("Build 4", new["name"])
        self.assertIn("Check Settings.", new["body"])
        self.assertIn("9" * 64, new["body"])
        self.assertNotIn("assets", new)
        checksum.assert_called_once_with(self.repo, TAG, self.commit)

    def test_keep_receipt_while_waiting_for_the_exact_remote_tag(self):
        with patch.object(self, "remote_ref", self.remote_ref + "0"):
            preview.publish(self.repo, self.receipt)
        self.assertTrue(self.receipt.is_file())
        self.assertFalse(self.writes)
        with patch("preview.source_digest", return_value="9" * 64):
            preview.publish(self.repo, self.receipt)
        self.assertEqual(len(self.writes), 1)

    def test_tag_removed_during_archive_verification_stops_release(self):
        def delete_tag(*args):
            self.remote_ref = "refs/tags/unrelated"
            return "9" * 64

        with patch("preview.source_digest", side_effect=delete_tag), self.assertRaises(ValueError):
            preview.publish(self.repo, self.receipt)
        self.assertTrue(self.receipt.is_file())
        self.assertFalse(self.writes)

    def test_skip_if_checkout_moved(self):
        self.head = "e" * 40
        preview.publish(self.repo, self.receipt)
        preview.github.assert_not_called()
        self.assertTrue(self.receipt.is_file())

    def test_refuse_tag_or_branch_mismatch(self):
        for key, value in [
            ("target", "c" * 40),
            ("kind", "commit"),
            ("remote_oid", "c" * 40),
            ("remote_head", "c" * 40),
        ]:
            with (
                self.subTest(mismatch=key),
                patch.object(self, key, value),
                self.assertRaises(ValueError),
            ):
                preview.publish(self.repo, self.receipt)
        self.assertFalse(self.writes)

    def test_ignore_prior_prerelease_and_reject_drafts_or_stable(self):
        for draft, pre in [(True, True), (False, False)]:
            self.existing = [dict(tag_name=TAG, draft=draft, prerelease=pre)]
            with self.assertRaises(ValueError):
                preview.publish(self.repo, self.receipt)
        self.existing = [dict(tag_name=TAG, draft=False, prerelease=True)]
        preview.publish(self.repo, self.receipt)
        self.assertFalse(self.writes)
        self.assertFalse(self.receipt.exists())

    def test_failed_read_or_archive_cannot_publish(self):
        with patch("preview.github", side_effect=OSError("offline")), self.assertRaises(OSError):
            preview.publish(self.repo, self.receipt)
        with (
            patch("preview.source_digest", side_effect=ValueError("bad archive")),
            self.assertRaises(ValueError),
        ):
            preview.publish(self.repo, self.receipt)
        self.assertFalse(self.writes)
        self.assertTrue(self.receipt.is_file())


if __name__ == "__main__":
    unittest.main()
