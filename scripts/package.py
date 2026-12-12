#!/usr/bin/env python3
"""Build local Ypsi candidates or verify a stapled ZIP for direct distribution."""

import argparse
import hashlib
import plistlib
import re
import stat
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = "Ypsi.lab44.dev.Ypsi"
TEAM = "Z9C4U9TM7E"
TAG = r"v(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}"
# Pin the project team, Developer ID Application leaf certificate and designated identifier.
REQUIREMENT = (
    "anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists "
    f'and certificate leaf[subject.OU] = "{TEAM}" and identifier "{BUNDLE}"'
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify_notices(app):
    contents = app / "Contents"
    resources = contents / "Resources"
    for directory in (app, contents, resources):
        require(not directory.is_symlink() and directory.is_dir(), f"Missing or linked directory {directory}")
    for name in ("EULA.txt", "LICENSE"):
        original = ROOT / name
        bundled = resources / name
        for path in (original, bundled):
            require(not path.is_symlink() and path.is_file(), f"Expected a regular notice file at {path}")
        data = original.read_bytes()
        require(
            data.decode("utf-8").strip() and b"\x00" not in data, f"Expected readable UTF-8 text in {name}"
        )
        require(bundled.read_bytes() == data, f"Bundled {name} differs from the project original")


def verify_project_version(info, project):
    for key, field in (("MARKETING_VERSION", "CFBundleShortVersionString"),
                       ("CURRENT_PROJECT_VERSION", "CFBundleVersion")):
        expected = set(re.findall(rf"^\s*{key} = ([0-9.]+);$", project, re.MULTILINE))
        require(expected == {info.get(field)}, f"App {field} differs from the reviewed project")


def verify_app(app, tag, *, release):
    verify_notices(app)
    subprocess.run(
        ["codesign", "--verify", "--deep", "--strict", "--all-architectures", "-R=" + REQUIREMENT, app],
        check=True,
    )
    contents = app / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    verify_project_version(info, (ROOT / "Ypsi/Ypsi.xcodeproj/project.pbxproj").read_text())
    require(
        info.get("CFBundleIdentifier") == BUNDLE and info.get("CFBundleExecutable") == "Ypsi",
        "Wrong bundle or executable",
    )
    require(info.get("LSMinimumSystemVersion") == "26.0", "Expected macOS 26.0 minimum")
    version = "v" + info["CFBundleShortVersionString"]
    require(re.fullmatch(TAG, version), "Expected a three-part version in Info.plist")
    require(tag is None or version == tag, f"App version {version} does not match {tag}")
    privacy = plistlib.loads((contents / "Resources/PrivacyInfo.xcprivacy").read_bytes())
    require(
        privacy.get("NSPrivacyTracking") is False and privacy.get("NSPrivacyCollectedDataTypes") == [],
        "Expected Ypsi's local-only privacy manifest",
    )
    require(
        not any(path.suffix in (".md", ".code-workspace") for path in contents.rglob("*")),
        "Development documents in release app",
    )
    arches = subprocess.check_output(["lipo", "-archs", contents / "MacOS/Ypsi"], text=True).split()
    require(set(arches) == {"arm64", "x86_64"}, "Expected universal app")
    for arch in arches:
        display = ["codesign", "-d", "--arch", arch]
        signature = subprocess.check_output(
            [*display, "--verbose=4", app], stderr=subprocess.STDOUT, text=True
        )
        require(
            re.search(r"^CodeDirectory .*flags=.*\([^)]*\bruntime\b", signature, re.M),
            f"Missing Hardened Runtime for {arch}",
        )
        require(re.search(r"^Timestamp=.", signature, re.M), f"Missing secure timestamp for {arch}")
        raw = subprocess.check_output(
            [*display, "--entitlements", "-", "--xml", app], stderr=subprocess.DEVNULL
        )
        # This direct build needs no sandbox, debugger or runtime exceptions.
        require(not raw.strip() or plistlib.loads(raw) == {}, f"Unexpected release entitlements for {arch}")
    if release:
        subprocess.run(["xcrun", "stapler", "validate", app], check=True)
        subprocess.run(["spctl", "--assess", "--type", "execute", "--verbose=2", app], check=True)
    return version


def checksum(path):
    digest = hashlib.sha256()
    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(chunk)
    return f"{digest.hexdigest()}  {path.name}\n"


def check_structure(path):
    # ditto emits AppleDouble metadata under __MACOSX alongside the one app.
    with zipfile.ZipFile(path) as archive:
        entries = archive.infolist()
        require(
            len(entries) <= 2048 and sum(i.file_size for i in entries) < 200 * 1024 * 1024,
            "Oversized archive",
        )
        seen = set()
        for entry in entries:
            name = entry.filename.rstrip("/")
            parts = name.split("/")
            require(
                name.casefold() not in seen
                and not set(parts).intersection({"", ".", ".."})
                and "\\" not in name
                and ":" not in name,
                "Unsafe ZIP path",
            )
            seen.add(name.casefold())
            mode = entry.external_attr >> 16
            require(stat.S_ISDIR(mode) if entry.is_dir() else stat.S_ISREG(mode), "Unexpected ZIP entry type")
            if parts[0] == "__MACOSX":
                require(
                    (len(parts) == 1 or parts[1] == "Ypsi.app" or parts == ["__MACOSX", "._Ypsi.app"])
                    and (entry.is_dir() or parts[-1].startswith("._")),
                    "Unexpected ZIP metadata",
                )
            else:
                require(parts[0] == "Ypsi.app", "Unexpected item alongside Ypsi.app")


def verify_zip(path, *, release, tag=None):
    if release:
        match = re.fullmatch(rf"Ypsi-({TAG})\.zip", path.name)
        require(match, "Expected Ypsi-vX.Y.Z.zip")
        tag = match[1]
    require(path.with_suffix(".zip.sha256").read_text() == checksum(path), "ZIP checksum mismatch")
    check_structure(path)
    with tempfile.TemporaryDirectory(prefix="Ypsi-check-") as tmp:
        subprocess.run(["ditto", "-x", "-k", path, tmp], check=True)
        require([p.name for p in Path(tmp).iterdir()] == ["Ypsi.app"], "Expected one top-level app")
        return verify_app(Path(tmp) / "Ypsi.app", tag, release=release)


def package(directory, tag, *, release):
    name = f"Ypsi-{tag}.zip" if release else "Ypsi-candidate.zip"
    destination = directory / name
    sidecar = destination.with_suffix(".zip.sha256")
    require(not destination.exists() and not sidecar.exists(), "Package or checksum already exists")
    with tempfile.TemporaryDirectory(dir=directory) as tmp:
        archive = Path(tmp) / name
        subprocess.run(
            ["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", directory / "Ypsi.app", archive],
            check=True,
        )
        digest = archive.with_suffix(".zip.sha256")
        digest.write_text(checksum(archive))
        version = verify_zip(archive, release=release, tag=tag)
        archive.rename(destination)
        digest.rename(sidecar)
    state = "notarized release" if release else "signed candidate, unverified for distribution"
    print(f"Ypsi {version} ({state})\n{destination}\n{sidecar.read_text().strip()}")


def build(directory, tag):
    directory.mkdir(mode=0o700)
    archive = directory / "Ypsi.xcarchive"
    log = directory / "build.log"
    print(f"Building Ypsi. Log at {log}", flush=True)
    with log.open("w") as output:
        subprocess.run(
            [
                "xcodebuild",
                "archive",
                "-project",
                "Ypsi/Ypsi.xcodeproj",
                "-scheme",
                "Ypsi",
                "-configuration",
                "Release",
                "-destination",
                "generic/platform=macOS",
                "-derivedDataPath",
                directory / "DerivedData",
                "-archivePath",
                archive,
                "ARCHS=arm64 x86_64",
                "ONLY_ACTIVE_ARCH=NO",
                "CODE_SIGN_STYLE=Manual",
                f"DEVELOPMENT_TEAM={TEAM}",
                "CODE_SIGN_IDENTITY=Developer ID Application",
            ],
            cwd=ROOT,
            stdout=output,
            stderr=subprocess.STDOUT,
            check=True,
        )
    subprocess.run(["ditto", archive / "Products/Applications/Ypsi.app", directory / "Ypsi.app"], check=True)
    package(directory, tag, release=False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    for action, help_text in [
        ("build", "Sign a local candidate into a new directory"),
        ("finalize", "Package the stapled app in a candidate directory"),
    ]:
        command = commands.add_parser(action, help=help_text)
        command.add_argument("directory", type=Path)
        command.add_argument("--tag", required=action == "finalize", help="Expected tag, e.g. v1.0.0")
    commands.add_parser("verify", help="Check public release ZIP and SHA-256").add_argument("zip", type=Path)
    args = parser.parse_args()
    if args.action == "verify":
        version = verify_zip(args.zip.absolute(), release=True)
        print(f"Verified notarized Ypsi {version} and checksum")
        return
    if args.tag is not None:
        require(re.fullmatch(TAG, args.tag), "Expected a stable vX.Y.Z tag")
    directory = args.directory.resolve()
    require(directory != ROOT and ROOT not in directory.parents, "Choose a directory outside the checkout")
    if args.action == "build":
        build(directory, args.tag)
    else:
        package(directory, args.tag, release=True)


if __name__ == "__main__":
    try:
        main()
    except (
        OSError,
        ValueError,
        KeyError,
        zipfile.BadZipFile,
        plistlib.InvalidFileException,
        subprocess.CalledProcessError,
    ) as error:
        sys.exit(f"Ypsi packaging failed: {error}")
