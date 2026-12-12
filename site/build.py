#!/usr/bin/env python3
"""Stage one portable web root. Never publish the checkout or a development ZIP."""

import argparse
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
HOST = "https://ypsi.lab44.dev/"
NOTICES = {"EULA.txt": HERE.parent / "EULA.txt", "LICENSE.txt": HERE.parent / "LICENSE"}
FILES = (
    "style.css",
    "demo.js",
    "icons.svg",
    "twilight.webp",
    "ypsi.png",
    "workspace.webp",
)


def replace_block(html, key, text):
    pattern = rf"<!-- {key} -->.*?<!-- /{key} -->"
    if len(re.findall(pattern, html, flags=re.DOTALL)) != 1:
        raise ValueError(f"Missing or repeated {key} slot")
    return re.sub(pattern, text, html, flags=re.DOTALL)


def include_release(directory, html, archive):
    match = re.fullmatch(r"Ypsi-v([0-9]+\.[0-9]+\.[0-9]+)\.zip", archive.name)
    if not match:
        raise ValueError("Expected a finalized Ypsi-vX.Y.Z.zip with a .zip.sha256 file")
    downloads = directory / "downloads"
    downloads.mkdir()
    # Verify the exact staged bytes, including the stapled notarization ticket.
    for file in (archive, archive.with_suffix(".zip.sha256")):
        shutil.copyfile(file, downloads / file.name)
    subprocess.run(
        [
            sys.executable,
            HERE.parent / "scripts/package.py",
            "verify",
            downloads / archive.name,
        ],
        check=True,
    )
    url = "downloads/" + archive.name
    button = (
        f'<a class="button" download href="{url}">Download for Mac '
        '<svg aria-hidden="true"><use href="icons.svg#Download"/></svg></a>'
    )
    # Keep the hardware notice and both licenses ahead of every install path.
    html = replace_block(
        html,
        "primary",
        '<a class="button" href="#availability">Get Ypsi for Mac '
        '<svg aria-hidden="true"><use href="icons.svg#ArrowDown"/></svg></a>',
    )
    html = replace_block(
        html,
        "availability",
        f"<p>Version {match[1]} · Universal Mac app. Open the ZIP, move Ypsi to Applications, "
        "then open it and look for the display icon in your menu bar.</p>",
    )
    return replace_block(
        html, "install", f'{button}<a class="checksum" href="{url}.sha256">SHA-256</a>'
    )


def build(output, archive=None):
    output = output.absolute()
    if output.exists() or output.is_symlink():
        raise FileExistsError(f"Choose a new output path. {output} already exists")
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        public = Path(temp) / "public"
        public.mkdir()
        for name in FILES:
            shutil.copyfile(HERE / name, public / name)
        for name, source in NOTICES.items():
            data = source.read_bytes()
            if not data.decode("utf-8").strip() or b"\x00" in data:
                raise ValueError(f"Expected readable UTF-8 text in {source.name}")
            (public / name).write_bytes(data)
        shutil.copyfile(HERE.parent / "Ypsi/Ypsi/Twilight.jpg", public / "twilight.jpg")
        html = (HERE / "index.html").read_text(encoding="utf-8")
        if archive:
            html = include_release(public, html, archive)
        (public / "index.html").write_text(html, encoding="utf-8")
        (public / "robots.txt").write_text(
            f"User-agent: *\nAllow: /\nSitemap: {HOST}sitemap.xml\n"
        )
        (public / "sitemap.xml").write_text(
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'
            f"<url><loc>{HOST}</loc></url></urlset>\n"
        )
        (public / "_headers").write_text(
            "/*\n  X-Content-Type-Options: nosniff\n  Referrer-Policy: no-referrer\n"
            "  Permissions-Policy: camera=(), microphone=(), geolocation=()\n"
            "  Content-Security-Policy: default-src 'self'; base-uri 'none'; object-src 'none'; "
            "frame-ancestors 'none'; form-action 'none'\n"
            "/EULA.txt\n  Content-Type: text/plain; charset=utf-8\n"
            "/LICENSE.txt\n  Content-Type: text/plain; charset=utf-8\n"
            "/downloads/*\n  Cache-Control: public, max-age=31536000, immutable\n"
        )
        public.rename(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New output directory")
    parser.add_argument("--release", type=Path, help="Finalized notarized ZIP")
    args = parser.parse_args()
    try:
        build(args.output, args.release)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Site staging failed: {error}")
    print("Release" if args.release else "Preview", "site staged at", args.output)
