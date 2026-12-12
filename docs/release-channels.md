# Ypsi release channels

Ypsi is a free, MIT-licensed app. There is no account, paid tier or background
update service. Check [Releases](https://github.com/IamMikeHelsel/Ypsi-Display/releases)
for publication status. Check [compatibility](compatibility.md) before installing.

| Channel | Audience | Source | Delivery |
|---|---|---|---|
| Development | Contributors | `testing` | Current source, including changes between previews |
| Source preview | Testers with Xcode | `source-X.Y.Z-preview.N` on `testing` | GitHub prerelease with source code and a checksum-pinned [Homebrew formula](https://github.com/IamMikeHelsel/homebrew-ypsi) |
| Stable | Mac owners | `vX.Y.Z` on reviewed `main` | Developer ID signed, notarized, stapled universal app and a SHA-256 checksum |

There is no stable binary yet. The source preview compiles the app on your Mac.
It uses a local signature and a separate preferences domain. The app runs from
Homebrew's directory. Quit it before upgrading, uninstalling or switching channels.
Export any setups you want to keep. Running two copies can duplicate overlays
or cause shortcut conflicts.

## Get the source preview

Install full Xcode 26 or newer and select it as the active developer directory.
Ensure the Mac meets [Ypsi’s requirements](compatibility.md). If using Homebrew,
review the [tap](https://github.com/IamMikeHelsel/homebrew-ypsi) first. See the
[Homebrew tap guide](https://docs.brew.sh/Taps) for individual item trust.

```bash
brew install IamMikeHelsel/ypsi/ypsi
ypsi
```

Use `brew upgrade IamMikeHelsel/ypsi/ypsi` to build an updated preview or
`brew uninstall IamMikeHelsel/ypsi/ypsi` to remove the build and launcher.
Personal settings remain on your Mac.

## Publishing a source preview

1. Review the exact `testing` commit. Run `bash scripts/verify.sh` and the
   local source build on a clean Mac checkout. Review the changed files and
   confirm that the archive contains no private or generated files.
2. Create a fresh tag such as `source-1.1.0-preview.1` for that commit. Create
   a GitHub **prerelease**, explicitly labeled source only. Keep the latest
   stable pointer unchanged. Never overwrite a published tag.
3. Check that the public source archive resolves to the intended tree, compute
   its SHA-256 and update the pinned formula. Test a clean install, launcher
   and `brew test` before publishing the tap change.
4. The source archive has no installable prebuilt app. Never attach a signing
   candidate, build log or unverified ZIP.

## Publishing the first stable version

Review the diff from `testing` to `main`, including physical display results,
Keep, Revert and timeout recovery. Record untested setups. Use a merge commit
after acceptance. Verify that the proposed release tag points to that accepted
source. Run the [signing and packaging steps](building.md) on a trusted Mac.

Attach only `Ypsi-vX.Y.Z.zip` and `Ypsi-vX.Y.Z.zip.sha256` as binary release
assets. Download both from the reviewed draft and run `python3 scripts/package.py verify` on the ZIP. Ensure the verified public download and checksum match it.
Publish as stable only after these checks. Never disable Gatekeeper or SIP.

At the first stable release, retire the source formula before enabling the
same-name [stable cask](../Homebrew/README.md). Provide migration instructions
to formula users. A third-party tap is separate from inclusion in
[Homebrew Cask](https://docs.brew.sh/Acceptable-Casks).
