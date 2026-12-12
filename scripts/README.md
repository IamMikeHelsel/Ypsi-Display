# scripts

Local verification helpers. Build products and result bundles belong outside the
repository and are not committed.

| File | Purpose |
|---|---|
| `README.md` | Script inventory. |
| `build-local.sh` | Build a locally signed source preview in an isolated directory without a developer account. |
| `verify.sh` | Check the macOS toolchain, test website and package staging, lint Swift, run XCTest and build Release with retained logs and test results. |
| `package.py` | Build and validate a universal Developer ID candidate, finalize a stapled release or verify the download ZIP, checksum and bundled notices. See [building](../docs/building.md). |
| `test_package.py` | Exercise ZIP staging, malformed entries, notice substitution, tampering and failed validation with disposable fixtures. Signing checks are tested separately on the real app. |

Run verification from the checkout for the version being packaged. Each extracted
candidate or release must include regular files `Contents/Resources/EULA.txt`
and `Contents/Resources/LICENSE` that match the repository originals byte for
byte. Missing, linked, unreadable or modified notices block packaging.
