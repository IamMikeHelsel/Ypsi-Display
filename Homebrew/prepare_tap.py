#!/usr/bin/env python3
"""Stage a signed release's cask in a new directory. No Git changes or publication."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
REPOSITORY = "IamMikeHelsel/Ypsi-Display"


def fetch(url, destination, limit):
    # No curlrc, credentials or non-HTTPS redirects. Never evaluate the response as code.
    subprocess.run(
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
            "120",
            "--max-filesize",
            str(limit),
            "--output",
            destination,
            url,
        ],
        check=True,
    )


def check_public(tag, archive, checksum):
    metadata = archive.parent / "release.json"
    fetch(f"https://api.github.com/repos/{REPOSITORY}/releases/tags/{tag}", metadata, 1_048_576)
    release = json.loads(metadata.read_bytes())
    if not (
        isinstance(release, dict)
        and release.get("tag_name") == tag
        and release.get("draft") is False
        and release.get("prerelease") is False
        and release.get("published_at")
    ):
        raise ValueError(f"Expected published stable release {tag}")
    for file in (checksum, archive):
        remote = file.with_name("public-" + file.name)
        fetch(
            f"https://github.com/{REPOSITORY}/releases/download/{tag}/{file.name}",
            remote,
            file.stat().st_size,
        )
        if remote.read_bytes() != file.read_bytes():
            raise ValueError(f"Public {file.name} differs from verified local file")


def prepare(archive, output, *, verify_public=False):
    match = re.fullmatch(r"Ypsi-v([0-9]+\.[0-9]+\.[0-9]+)\.zip", archive.name)
    if not match:
        raise ValueError("Expected a finalized Ypsi-vX.Y.Z.zip")
    version = match[1]
    if output.exists() or output.is_symlink():
        raise FileExistsError(f"Choose a new staging directory. {output} exists")

    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        # Work from the same private snapshot for validation, digest generation and comparison.
        local = Path(temp) / archive.name
        checksum = local.with_suffix(".zip.sha256")
        shutil.copyfile(archive, local)
        shutil.copyfile(archive.with_suffix(".zip.sha256"), checksum)
        subprocess.run(
            [sys.executable, HERE.parent / "scripts/package.py", "verify", local],
            check=True,
            stderr=subprocess.PIPE,
            text=True,
        )
        digest = hashlib.sha256(local.read_bytes()).hexdigest()
        if verify_public:
            check_public("v" + version, local, checksum)

        template = (HERE / "ypsi.rb.in").read_text()
        cask = template.replace("@VERSION@", version).replace("@SHA256@", digest)
        staged = Path(temp) / "homebrew-ypsi"
        staged.mkdir()
        shutil.copyfile(HERE / "tap-readme.md", staged / "README.md")
        shutil.copyfile(HERE.parent / "LICENSE", staged / "LICENSE")
        casks = staged / "Casks"
        casks.mkdir()
        (casks / "README.md").write_text(
            "# Casks\n\n| File | Purpose |\n|---|---|\n"
            "| `README.md` | Tap contents. |\n"
            "| `ypsi.rb` | Install Ypsi.app from the verified stable release. |\n"
        )
        (casks / "ypsi.rb").write_text(cask)
        staged.rename(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path, help="Finalized release ZIP with adjacent .zip.sha256")
    parser.add_argument("output", type=Path, help="New staging directory outside the tap checkout")
    parser.add_argument(
        "--verify-public", action="store_true", help="Compare the stable GitHub release and assets"
    )
    args = parser.parse_args()
    try:
        prepare(args.archive, args.output, verify_public=args.verify_public)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        detail = (
            error.stderr.strip()
            if isinstance(error, subprocess.CalledProcessError) and error.stderr
            else str(error)
        )
        sys.exit(f"Tap preparation failed: {detail}")
    print(
        "Public assets verified." if args.verify_public else "Local rehearsal only. Public assets unchecked."
    )
    print(f"Staged {args.output}. Retire Formula/ypsi.rb before publishing the first cask.")
