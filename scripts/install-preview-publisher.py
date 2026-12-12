#!/usr/bin/python3
"""Register or remove the current Mac user's source-preview publisher."""

import argparse
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
from xml.parsers.expat import ExpatError

LABEL = "dev.lab44.ypsi.source-preview"
ORIGIN = "https://github.com/IamMikeHelsel/Ypsi-Display.git"
PATH = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
SOURCE = Path(__file__).resolve().with_name("preview.py")
LIBRARY = Path.home() / "Library"
SUPPORT = LIBRARY / "Application Support/Ypsi Preview Publisher"
COPY = SUPPORT / SOURCE.name
PLIST = LIBRARY / "LaunchAgents" / (LABEL + ".plist")
DOMAIN = f"gui/{os.getuid()}"


def checkout(path):
    repo = path.expanduser().resolve(strict=True)
    git = repo / ".git"
    if git.is_symlink() or not git.is_dir():
        raise ValueError("Expected a public checkout with a real .git directory")
    # Check both the stored URL and any active Git URL rewrites.
    for args in (
        ["config", "--local", "--get-all", "remote.origin.url"],
        ["remote", "get-url", "--all", "origin"],
    ):
        result = subprocess.run(
            ["/usr/bin/git", "--git-dir", git, *args], capture_output=True, env={"PATH": PATH}
        )
        if result.returncode or result.stdout != (ORIGIN + "\n").encode():
            raise ValueError(f"Expected a single public origin at {ORIGIN}")
    return repo


def job(repo):
    return {
        "Label": LABEL,
        "ProgramArguments": ["/usr/bin/python3", "-I", str(COPY), "publish", "--repo", str(repo)],
        "EnvironmentVariables": {"PATH": PATH},
        "RunAtLoad": True,
        "StartInterval": 300,
        "WatchPaths": [str(repo / ".git/refs/tags")],
        "StandardOutPath": str(SUPPORT / "publisher.log"),
        "StandardErrorPath": str(SUPPORT / "publisher-error.log"),
        "Umask": 0o077,
    }


def regular(path):
    if path.is_symlink() or (path.exists() and (not path.is_file() or path.stat().st_nlink != 1)):
        raise ValueError(f"Refusing a linked or non-regular file at {path}")


def installed_repo():
    regular(PLIST)
    if not PLIST.exists():
        return None
    try:
        current = plistlib.loads(PLIST.read_bytes())
        repo = Path(current["ProgramArguments"][-1])
        if repo.is_absolute() and current == job(repo):
            return repo
    except (ValueError, KeyError, TypeError, IndexError, plistlib.InvalidFileException, ExpatError):
        pass
    raise ValueError(f"Conflicting LaunchAgent at {PLIST}")


def loaded():
    result = subprocess.run(
        ["/bin/launchctl", "print", f"{DOMAIN}/{LABEL}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
    )
    if result.returncode not in (0, 113):  # launchctl reports 113 for an absent service.
        raise ValueError(f"Could not check {DOMAIN}/{LABEL}")
    return result.returncode == 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("install", "remove"))
    parser.add_argument("--repo", type=Path, help="Public Ypsi-Display checkout, required for install")
    parser.add_argument(
        "--dry-run", action="store_true", help="Print the plan without writing or registering"
    )
    args = parser.parse_args()
    if (args.action == "install") != bool(args.repo):
        parser.error("Supply --repo only when installing")
    if os.getuid() == 0 or sys.platform != "darwin":
        parser.error("Run as your logged-in Mac user")
    for directory in (LIBRARY, PLIST.parent, SUPPORT.parent, SUPPORT):
        if directory.is_symlink():
            raise ValueError(f"Refusing a linked directory at {directory}")
    previous = installed_repo()
    regular(COPY)
    if args.action == "remove":
        if previous is None:
            print("No publisher plist installed.")
            return
        if args.dry_run:
            print(f"Would unregister {DOMAIN}/{LABEL} and remove {PLIST} and {COPY}. Logs stay in {SUPPORT}.")
            return
        if loaded():
            subprocess.run(["/bin/launchctl", "bootout", DOMAIN, PLIST], check=True)
        PLIST.unlink()
        COPY.unlink(missing_ok=True)
        print(f"Publisher removed. Logs stay in {SUPPORT}.")
        return

    repo = checkout(args.repo)
    if previous and previous != repo:
        raise ValueError(f"Conflicting checkout in {PLIST}. Remove the existing publisher first.")
    if not previous and COPY.exists():
        raise ValueError(f"Unmanaged publisher copy at {COPY}")
    config = job(repo)
    logs = [Path(config[key]) for key in ("StandardOutPath", "StandardErrorPath")]
    for log in logs:
        regular(log)
    regular(SOURCE)
    program = SOURCE.read_bytes()
    compile(program, str(SOURCE), "exec")
    data = plistlib.dumps(config)
    if args.dry_run:
        sys.stdout.buffer.write(data)
        return

    running = loaded()
    if running and not previous:
        raise ValueError(f"Another service already uses {DOMAIN}/{LABEL}")
    SUPPORT.mkdir(mode=0o700, parents=True, exist_ok=True)
    SUPPORT.chmod(0o700)
    PLIST.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    for log in logs:
        log.touch(mode=0o600, exist_ok=True)
        log.chmod(0o600)
    with tempfile.TemporaryDirectory(dir=SUPPORT) as folder:
        staged = Path(folder) / COPY.name
        staged.write_bytes(program)
        staged.chmod(0o600)
        staged.replace(COPY)
    if not previous:
        with PLIST.open("xb") as file:
            os.fchmod(file.fileno(), 0o600)
            file.write(data)
    if not running:
        try:
            subprocess.run(["/bin/launchctl", "bootstrap", DOMAIN, PLIST], check=True)
        except (OSError, subprocess.CalledProcessError):
            if not previous:
                PLIST.unlink()
                COPY.unlink()
            raise
    print(f"Publisher installed for {repo}. Logs are in {SUPPORT}.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, SyntaxError, subprocess.CalledProcessError) as error:
        sys.exit(f"Publisher registration failed: {error}")
