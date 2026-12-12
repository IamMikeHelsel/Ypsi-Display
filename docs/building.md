# Build Ypsi

Use a Mac running macOS 26 or later with full Xcode 26 or newer, its macOS SDK
and Python 3.9 or newer for the verification scripts. The application uses
system frameworks. There is no Swift package installation step.

## Local copy

From the repository root, choose a new directory for the build.

```bash
bash scripts/build-local.sh /tmp/Ypsi-Local
open /tmp/Ypsi-Local/Build/Products/Release/Ypsi.app
```

This builds for the current Mac, uses a local ad hoc signature with Hardened
Runtime, verifies it and checks the separate `dev.lab44.ypsi.Local` identifier.
No developer team or credentials are needed. To work in the IDE, open
`Ypsi/Ypsi.xcodeproj`, select the Ypsi scheme and choose Sign to Run Locally
or your own development team. Do not change any existing container permissions.

## Tests

```bash
bash scripts/verify.sh
```

The script records the commit and environment, tests site staging, packaging
and the Homebrew cask, checks Swift formatting, runs XCTest and builds Release.
Use the printed directory for logs and the XCTest result bundle. Native tests
use injected display backends. Verify real hardware separately with a signed
copy and a way to restore the input on the monitor itself.

## Maintainer builds

Before distributing an app, review [the stable channel requirements](release-channels.md).
The following commands require the maintainer’s Developer ID Application certificate,
network access for trusted timestamps and an existing Apple notarization profile.
Use a new directory and substitute the accepted version. The packaging script
pins the expected public signer and app identity. It contains no signing key.

```bash
python3 scripts/package.py build /tmp/Ypsi-Stable --tag v1.1.0
```

Only after release approval, submit the candidate to Apple.

```bash
xcrun notarytool submit /tmp/Ypsi-Stable/Ypsi-candidate.zip --keychain-profile "$YPSI_NOTARY_PROFILE" --wait
```

Continue only if Apple returns **Accepted**.

```bash
xcrun stapler staple /tmp/Ypsi-Stable/Ypsi.app
python3 scripts/package.py finalize /tmp/Ypsi-Stable --tag v1.1.0
python3 scripts/package.py verify /tmp/Ypsi-Stable/Ypsi-v1.1.0.zip
```

Verification checks the adjacent SHA-256, ZIP structure, signed app, both
architectures, entitlements, version, privacy manifest, ticket and Gatekeeper
assessment. The [site](../site/README.md) and [stable cask](../Homebrew/README.md)
use this same verified archive.
