# Contributing to Ypsi

Open a pull request into `testing`. Explain the user-visible change and include
a test for a normal path or a failure case. Keep display writes bounded and
verify the display identity before changing or restoring it. Include a screenshot
for interface changes, using sample displays or removing identifying information.

Run `bash scripts/verify.sh` on a Mac with Xcode 26 or newer and Python 3.
Report the commands you ran, actual hardware used and checks still outstanding.
Tests use injected display services. Do not send raw logs or display identifiers.
Follow [the build guide](docs/building.md) for a local copy.

Use `main` only for reviewed, accepted changes. Dependabot groups GitHub Actions
updates weekly for review on `testing`. Pull requests never run on a maintainer
signing machine. See [release channels](docs/release-channels.md) and
[security reporting](SECURITY.md).
