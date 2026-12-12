#!/bin/bash
# Build a development copy with a local signature and isolated preferences.
set -euo pipefail
umask 077
unset CDPATH
if [ "$#" -gt 1 ]; then
    echo "Usage: scripts/build-local.sh [new-build-directory]" >&2
    exit 64
fi
if [ "$#" -eq 1 ]; then
    mkdir -- "$1"
    build_dir=$(cd -- "$1" && pwd)
else
    build_dir=$(mktemp -d "${TMPDIR:-/tmp}/Ypsi-local.XXXXXX")
fi
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
app="$build_dir/Build/Products/Release/Ypsi.app"
xcodebuild build -project Ypsi/Ypsi.xcodeproj -scheme Ypsi \
    -configuration Release -destination 'platform=macOS' \
    -derivedDataPath "$build_dir" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
    OTHER_CODE_SIGN_FLAGS= ONLY_ACTIVE_ARCH=YES \
    PRODUCT_BUNDLE_IDENTIFIER=dev.lab44.ypsi.Local

codesign --verify --deep --strict "$app"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = dev.lab44.ypsi.Local
printf 'Built a local development copy. Open with\nopen %q\n' "$app"
