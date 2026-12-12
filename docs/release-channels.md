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

The public repository has no attached runner. On the maintainer Mac, the
publisher only reads a locally verified commit and its GitHub tag. It never
runs build scripts or signs binaries. The public tag is the approval step.

1. Update the Xcode build number on `testing`. In the public checkout, run
   `python3 scripts/preview.py prepare --number 4 --summary "Describe the change for testers."`
   using the next unused preview number and real release notes. Review both
   README diffs and the source, then commit and push to `testing`. Both READMEs
   link to the upcoming release, so finish the remaining steps together.
2. Run `python3 scripts/preview.py verify` from this clean public checkout.
   It runs the Mac test suite, builds a locally signed preview, checks the
   compiled version and build, and records the commit and tag in
   `.git/ypsi-preview-verified`. Review the result before proceeding.
3. Approve the exact name printed by verification with an annotated tag.
   For example, for version 1.1.0 preview 4, run
   `git tag -a source-1.1.0-preview.4 -m "Approve source preview 4"` and
   `git push origin refs/tags/source-1.1.0-preview.4`. Never move an existing tag.
4. The Mac checks when local tags change and every five minutes while the
   maintainer is logged in. It verifies the local and remote annotated tag,
   the current public testing tip, the README sections and the contents of
   GitHub's source tarball. It publishes one **source-only prerelease** with
   notes and SHA-256. Stable releases, existing releases and assets stay
   untouched. A successful check moves the receipt to `.git/ypsi-preview-published`.
5. Check the release and download the tagged archive again. Update the
   Homebrew formula with the exact version and hash. Run an isolated install
   and `brew test Ypsi` before publishing the tap change. This remains a
   separate review step. Never upload a candidate ZIP, private log or key.

### Mac publisher setup

For maintainers with write access and an authenticated GitHub CLI, install
once from a reviewed public checkout with
`/usr/bin/python3 -I scripts/install-preview-publisher.py install --repo "$PWD"`.
Inspect it first by adding `--dry-run`. A per-user LaunchAgent uses a fixed
copy under `~/Library/Application Support/Ypsi Preview Publisher/`. Reinstall
after reviewing publisher updates. No account tokens are copied into the job.
Check `publisher.log` and `publisher-error.log` there. Run
`python3 scripts/preview.py publish` for a manual retry. Keep the branch on
the verified commit until publication. Missing tags wait for the next check.
Remove the agent and its installed copy with
`/usr/bin/python3 -I scripts/install-preview-publisher.py remove`.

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
