# scripts

Local verification helpers. Build products and result bundles belong outside the
repository and are not committed.

| File | Purpose |
|---|---|
| `README.md` | Script inventory. |
| `build-local.sh` | Build a locally signed source preview in an isolated directory without a developer account. |
| `install-preview-publisher.py` | Install or remove the per-user macOS LaunchAgent with a fixed publisher copy and private logs. Use `install --repo /path/to/Ypsi-Display --dry-run` to inspect the plist and `remove --dry-run` to preview removal. |
| `preview.py` | Prepare public README sections, verify a reviewed build or publish its annotated source prerelease. See [release channels](../docs/release-channels.md). |
| `test_preview.py` | Exercise archive checks, release eligibility, tag mismatches, safe retries and README updates offline. |
| `verify.sh` | Check the macOS toolchain, test website and package staging, lint Swift, run XCTest and build Release with retained logs and test results. |
| `package.py` | Build and validate a universal Developer ID candidate, finalize a stapled release or verify the download ZIP, checksum and bundled notices. See [building](../docs/building.md). |
| `test_package.py` | Exercise ZIP staging, malformed entries, notice substitution, tampering and failed validation with disposable fixtures. Signing checks are tested separately on the real app. |

Run `python3 -I scripts/preview.py check` before pushing to check tracked files
for local credential filenames, signing exports, recovery files, private key
headers, common GitHub token formats and URLs with passwords. Verification runs
the same check, and the publisher checks the tagged archive again. This targeted
guard complements GitHub secret scanning. Keep tokens out of build environments
and inspect staged diffs locally. Never paste a suspected key in an issue.

Run verification from the checkout for the version being packaged. Each extracted
candidate or release must include regular files `Contents/Resources/EULA.txt`
and `Contents/Resources/LICENSE` that match the repository originals byte for
byte. Missing, linked, unreadable or modified notices block packaging.
