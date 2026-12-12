#!/usr/bin/env python3
"""Prepare, verify and publish a reviewed source preview. Python 3.9+ on Mac."""

import argparse
import hashlib
import io
import json
import os
import plistlib
from pathlib import Path
import re
import sys
import subprocess
import tarfile
import tempfile

REPO = "IamMikeHelsel/Ypsi-Display"
URL = "https://github.com/" + REPO
TAG = r"source-((?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2})-preview\.([1-9][0-9]*)"
START, END = "<!-- latest-preview -->", "<!-- /latest-preview -->"
DOCS = ("README.md", ".github/README.md")
PROJECT = "Ypsi/Ypsi.xcodeproj/project.pbxproj"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def block(tag, build, summary):
    match = re.fullmatch(TAG, tag)
    require(match and build > 0, "Expected a source preview tag and positive build")
    require(summary.strip() and "<!--" not in summary, "Invalid release description")
    return (
        f"{START}\n\n**[Ypsi {match[1]} preview {match[2]}]({URL}/releases/tag/{tag})**"
        f" · **Build {build}** · [Source code]({URL}/tree/{tag})\n\n"
        f"{summary.strip()}\n\n{END}"
    )


def replace_block(text, value):
    require(
        text.count(START) == text.count(END) == 1 and text.index(START) < text.index(END),
        "Expected exactly one preview section",
    )
    return text[: text.index(START)] + value + text[text.index(END) + len(END) :]


PRIVATE_NAMES = {
    ".env",
    ".netrc",
    ".npmrc",
    ".pypirc",
    "credentials.json",
    "secrets.json",
    "secrets.xcconfig",
    "id_rsa",
    "id_ed25519",
    "unfinishedpreview.json",
}
PRIVATE_SUFFIXES = (
    ".p8",
    ".p12",
    ".pfx",
    ".pem",
    ".key",
    ".keychain",
    ".keychain-db",
    ".mobileprovision",
    ".provisionprofile",
)
PRIVATE_CONTENT = re.compile(
    rb"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----"
    rb"|\b(?:github_pat_[A-Za-z0-9_]{40,}|gh[pousr]_[A-Za-z0-9]{36,})"
    rb"|https?://[^/\s:@]+:[^/\s@]+@"
)


def check_source(path, stream):
    # Refuse even an empty signing file. Keep names and matched bytes out of logs.
    for part in Path(path).parts:
        name = part.casefold()
        if (
            name in PRIVATE_NAMES
            or name.endswith(PRIVATE_SUFFIXES)
            or (name.startswith(".env.") and name != ".env.example")
        ):
            raise ValueError("Private file in source. Check credentials and recovery records.")
    tail = b""
    for chunk in iter(lambda: stream.read(65536), b""):
        block = tail + chunk
        require(not PRIVATE_CONTENT.search(block), "Possible credential in source. Review locally.")
        tail = block[-1024:]
        yield chunk


def check_checkout(repo):
    for path in git(repo, "ls-files", "-z").split("\0"):
        if path:
            source = repo / path
            require(not source.is_symlink() and source.is_file(), "Expected regular tracked files")
            with source.open("rb") as stream:
                for _ in check_source(path, stream):
                    pass


def command_environment(*extra):
    names = ("HOME", "PATH", "LANG", "LC_ALL", "TMPDIR", *extra)
    return {name: os.environ[name] for name in names if name in os.environ}


def validate_archive(data, files):
    """Compare GitHub's compressed archive against local Git blobs without extracting."""
    seen = set()
    top = None
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        for item in archive:
            parts = item.name.split("/")
            top = top or parts[0]
            require(
                parts[0] == top and not {"", ".", ".."}.intersection(parts), "Unsafe archive path"
            )
            if item.isdir():
                continue
            name = "/".join(parts[1:])
            require(
                item.isfile() and name in files and name not in seen, f"Unexpected entry {name}"
            )
            digest = hashlib.sha1(f"blob {item.size}\0".encode())
            with archive.extractfile(item) as handle:
                for chunk in check_source(name, handle):
                    digest.update(chunk)
            require(digest.hexdigest() == files[name], f"Archive mismatch for {name}")
            seen.add(name)
    require(seen and seen == set(files), "Incomplete source archive")


def git(repo, *args):
    return subprocess.check_output(
        ["git", "-C", str(repo), "-c", "core.fsmonitor=false", *args],
        text=True,
        timeout=30,
        env=command_environment(),
        stderr=subprocess.PIPE,
    ).rstrip("\n")


def project_numbers(project):
    def setting(name):
        values = set(re.findall(rf"^\s*{name} = ([0-9.]+);$", project, re.MULTILINE))
        require(len(values) == 1, f"Expected matching {name} across configurations")
        return values.pop()

    return setting("MARKETING_VERSION"), int(setting("CURRENT_PROJECT_VERSION"))


def prepare(repo, number, summary):
    version, build = project_numbers((repo / PROJECT).read_text())
    tag = f"source-{version}-preview.{number}"
    note = block(tag, build, summary)
    docs = {repo / name: replace_block((repo / name).read_text(), note) for name in DOCS}
    for path, text in docs.items():
        path.write_text(text)
    print(f"Prepared {tag} (build {build}). Review, commit and push both READMEs on testing.")


def metadata(repo, commit):
    version, build = project_numbers(git(repo, "show", f"{commit}:{PROJECT}"))
    sections = []
    for path in DOCS:
        text = git(repo, "show", f"{commit}:{path}")
        replace_block(text, "")
        sections.append(text.split(START)[1].split(END)[0].strip())
    require(sections[0] == sections[1], "Preview sections disagree")
    header, _, summary = sections[0].partition("\n\n")
    match = re.search(r"/releases/tag/(" + TAG + r")\)", header)
    require(match and version == match[2], "Preview version differs from Xcode")
    tag = match[1]
    require(
        block(tag, build, summary) == f"{START}\n\n{sections[0]}\n\n{END}",
        "Incorrect build or preview links",
    )
    return tag, build, summary


def reviewed_commit(repo):
    require(
        git(repo, "remote", "get-url", "origin") in (URL, URL + ".git"),
        "Expected the public Ypsi repository",
    )
    require(
        git(repo, "branch", "--show-current") == "testing"
        and not git(repo, "status", "--porcelain"),
        "Verify a clean testing branch",
    )
    return git(repo, "rev-parse", "HEAD")


def verify(repo, receipt):
    commit = reviewed_commit(repo)
    tag, build, _ = metadata(repo, commit)
    require(git(repo, "rev-parse", "origin/testing") == commit, "Push testing before verification")
    with tempfile.TemporaryDirectory(prefix="Ypsi-preview-") as tmp:
        # Only this explicit maintainer command executes the reviewed source.
        for script, dest in [("verify.sh", "checks"), ("build-local.sh", "local")]:
            subprocess.run(
                ["/bin/bash", "scripts/" + script, str(Path(tmp) / dest)], cwd=repo, check=True
            )
        info = Path(tmp) / "local/Build/Products/Release/Ypsi.app/Contents/Info.plist"

        app = plistlib.loads(info.read_bytes())
        require(
            app["CFBundleVersion"] == str(build)
            and app["CFBundleShortVersionString"] == re.fullmatch(TAG, tag)[1],
            "Built app version mismatch",
        )
    require(reviewed_commit(repo) == commit, "Checkout changed during verification")
    with tempfile.NamedTemporaryFile("w", dir=receipt.parent, delete=False) as out:
        json.dump({"commit": commit, "tag": tag}, out)
    Path(out.name).replace(receipt)
    print(f"Verified {commit}. Approve by pushing the annotated tag {tag}.")


def github(path, payload=None):
    args = ["gh", "api", "--hostname", "github.com", f"repos/{REPO}/{path}"]
    if payload is not None:
        args += ["--method", "POST", "--input", "-"]
    return json.loads(
        subprocess.check_output(
            args,
            input=json.dumps(payload).encode() if payload else None,
            timeout=60,
            env=command_environment("GH_CONFIG_DIR", "GH_TOKEN", "GITHUB_TOKEN"),
            stderr=subprocess.PIPE,
        )
    )


def remote_matches(tag, tag_object, commit):
    # WatchPaths fires when the tag is created locally, often before the push.
    # The matching-refs API returns [] for a missing tag and can also return
    # longer tags with the same prefix. Only accept an exact match.
    refs = github("git/matching-refs/tags/" + tag)
    remote = next((r["object"] for r in refs if r["ref"] == "refs/tags/" + tag), None)
    if remote is None:
        return False
    require(
        remote["type"] == "tag" and remote["sha"] == tag_object,
        "Remote tag differs or is lightweight",
    )
    target = github("git/tags/" + tag_object)["object"]
    require(
        target["type"] == "commit" and target["sha"] == commit, "Tag is not on the verified commit"
    )
    require(github("git/ref/heads/testing")["object"]["sha"] == commit, "Public testing moved")
    return True


def source_digest(repo, tag, commit):
    files = {}
    for row in git(repo, "ls-tree", "-rz", commit).split("\0"):
        if not row:
            continue
        meta, path = row.split("\t", 1)
        mode, kind, oid = meta.split()
        require(kind == "blob" and mode in ("100644", "100755"), "Expected regular source files")
        files[path] = oid
    data = subprocess.check_output(
        [
            "/usr/bin/curl",
            "--disable",
            "--fail",
            "--silent",
            "--show-error",
            "--location",
            "--proto",
            "=https",
            "--proto-redir",
            "=https",
            "--max-time",
            "90",
            f"{URL}/archive/refs/tags/{tag}.tar.gz",
        ],
        timeout=100,
        env=command_environment(),
        stderr=subprocess.PIPE,
    )
    validate_archive(data, files)
    return hashlib.sha256(data).hexdigest()


def publish(repo, receipt):
    if not receipt.is_file():
        return
    snapshot = receipt.read_text()
    request = json.loads(snapshot)
    commit, tag = request["commit"], request["tag"]
    require(
        re.fullmatch("[a-f0-9]{40}", commit) and re.fullmatch(TAG, tag),
        "Bad preview verification receipt",
    )
    if (
        git(repo, "rev-parse", "HEAD") != commit
        or git(repo, "branch", "--show-current") != "testing"
    ):
        return
    tag_ref = f"refs/tags/{tag}"
    if not git(repo, "tag", "--list", tag):
        return
    require(
        git(repo, "cat-file", "-t", tag_ref) == "tag"
        and git(repo, "rev-parse", tag_ref + "^{}") == commit,
        "Expected an annotated preview tag on the verified commit",
    )
    object_id = git(repo, "rev-parse", tag_ref)
    planned, build, summary = metadata(repo, commit)
    require(planned == tag, "Tag does not match the reviewed preview")
    if not remote_matches(tag, object_id, commit):
        return
    releases = github("releases?per_page=100")
    existing = next((r for r in releases if r["tag_name"] == tag), None)
    if existing:
        require(
            existing["prerelease"] and not existing["draft"], "Existing release needs manual review"
        )
        if receipt.read_text() == snapshot:
            receipt.replace(receipt.with_name("ypsi-preview-published"))
        print(f"Already published {tag}. Existing release unchanged.")
        return
    digest = source_digest(repo, tag, commit)
    version, number = re.fullmatch(TAG, tag).groups()
    body = (
        f"**Build {build} · Source only** · macOS 26+ and full Xcode 26+\n\n{summary}\n\n"
        "This preview builds locally. No prebuilt or notarized app is attached.\n\n"
        "Physical settings can persist after quitting. Operating hardware at its limits or outside "
        f"manufacturer recommendations can cause damage or data loss. Read the [EULA]({URL}/blob/{tag}/EULA.txt) "
        f"and [MIT license]({URL}/blob/{tag}/LICENSE) before installing.\n\n"
        f"[Compatibility]({URL}/blob/{tag}/docs/compatibility.md) · [Installation](https://ypsi.lab44.dev/#availability) · "
        f"[Report a problem]({URL}/issues)\n\n"
        f"Verified [source archive]({URL}/archive/refs/tags/{tag}.tar.gz) at `{commit}`\n\nSHA-256 `{digest}`"
    )
    require(remote_matches(tag, object_id, commit), "Remote tag disappeared during verification")
    release = github(
        "releases",
        {
            "tag_name": tag,
            "target_commitish": commit,
            "name": f"Ypsi {version} source preview {number} · Build {build}",
            "body": body,
            "draft": False,
            "prerelease": True,
            "make_latest": "false",
        },
    )
    require(
        release["tag_name"] == tag and release["prerelease"] and not release["draft"],
        "Check the release status",
    )
    if receipt.read_text() == snapshot:
        receipt.replace(receipt.with_name("ypsi-preview-published"))
    print(release["html_url"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("prepare", "check", "verify", "publish"))
    parser.add_argument("--repo", type=Path, default=Path.cwd())
    parser.add_argument("--number", type=int)
    parser.add_argument("--summary")
    args = parser.parse_args()
    repo = args.repo.resolve()
    receipt = repo / ".git/ypsi-preview-verified"
    if args.command == "check":
        check_checkout(repo)
        print("Tracked-file credential checks passed.")
    elif args.command == "prepare":
        if not args.number or not args.summary:
            parser.error("prepare needs --number N --summary TEXT")
        prepare(repo, args.number, args.summary)
    elif args.command == "verify":
        verify(repo, receipt)
    elif receipt.is_file():
        publish(repo, receipt)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.SubprocessError, tarfile.TarError) as error:
        if "publish" not in sys.argv[1:]:
            raise
        # Untrusted archive paths and CLI diagnostics must not enter the agent log.
        sys.exit(
            f"Preview publication stopped ({type(error).__name__}). Check the tag and receipt."
        )
