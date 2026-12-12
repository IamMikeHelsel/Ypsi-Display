#!/bin/bash
set -euo pipefail
umask 077
unset CDPATH

if [ "$#" -gt 1 ]; then
    echo "Usage: scripts/verify.sh [new-output-directory]" >&2
    exit 64
fi
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

xcodebuild -version
sdk_version=$(xcrun --sdk macosx --show-sdk-version)
host_version=$(sw_vers -productVersion)
if [ "${sdk_version%%.*}" -lt 26 ] || [ "${host_version%%.*}" -lt 26 ]; then
    echo "Ypsi requires macOS 26+ and a macOS 26+ SDK." >&2
    exit 1
fi

if [ "$#" -eq 1 ]; then
    mkdir -- "$1"
    run_dir=$(cd -- "$1" && pwd)
else
    run_dir=$(mktemp -d "${TMPDIR:-/tmp}/Ypsi-verify.XXXXXX")
fi
echo "Verification evidence: $run_dir"
{
    git rev-parse HEAD
    git status --short
    xcodebuild -version
    sw_vers
} > "$run_dir/environment.txt"

python3 -I scripts/preview.py check
python3 -B site/test_site.py 2>&1 | tee "$run_dir/website.log"
python3 -B Homebrew/test_tap.py 2>&1 | tee "$run_dir/homebrew.log"
python3 -B scripts/test_package.py 2>&1 | tee "$run_dir/packaging.log"
python3 -B scripts/test_preview.py 2>&1 | tee "$run_dir/preview.log"

xcrun swift-format lint --strict --configuration .swift-format \
    --recursive Ypsi/Ypsi Ypsi/YpsiTests

xcodebuild test \
    -project Ypsi/Ypsi.xcodeproj -scheme Ypsi \
    -configuration Debug -destination 'platform=macOS' \
    -derivedDataPath "$run_dir/DerivedData" \
    -resultBundlePath "$run_dir/Tests.xcresult" \
    CODE_SIGNING_ALLOWED=NO 2>&1 | tee "$run_dir/tests.log"

xcodebuild build \
    -project Ypsi/Ypsi.xcodeproj -scheme Ypsi \
    -configuration Release -destination 'platform=macOS' \
    -derivedDataPath "$run_dir/DerivedData" \
    CODE_SIGNING_ALLOWED=NO 2>&1 | tee "$run_dir/release.log"

echo "Verification passed. Logs and XCTest results: $run_dir"
