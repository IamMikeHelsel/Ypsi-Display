# Feature specification for free public distribution

**Branch** `testing` · **Created** 2026-12-12 · **Status** Source preview. Stable release pending.

Ypsi is a free, MIT-licensed Mac display utility. Give Mac owners a way to
check compatibility before installing. Keep public source work separate from
the private signing environment and offer clearly labeled release channels.

## User scenarios and testing

### 1. Check a Mac and monitor (P1)

A visitor should know which controls are likely to work on a particular
connection. Check the website and guide against the compiled minimum OS, both
binary architectures, the monitor transport and physical observations. Distinguish
software appearance from hardware backlight and observed behavior from eligibility.

### 2. Inspect or build Ypsi (P1)

A new contributor should be able to clone public source, read the license and
build without a maintainer certificate. Verify a fresh public checkout. Keep
private history, archived refs, machine settings and release credentials separate.
Route routine dependency proposals to testing and verify security settings.

### 3. Choose a release (P1)

A tester can opt into an explicitly marked source preview. An ordinary Mac owner
must be able to distinguish a source build from a reviewed stable binary.
Stable downloads require Developer ID, Hardened Runtime, notarization, a stapled
ticket and verified archive integrity. Keep prereleases out of stable updates.

### 4. Install with Homebrew (P2)

Test a checksum-pinned source formula in a separate Homebrew prefix with Xcode
and no writes to Applications. Prepare a separate stable cask with an exact
release checksum. Validate that an unpublished ZIP never becomes a download.

### 5. Share a preview with a friend (P1)

A visitor arriving from a message can see what Ypsi does, check the Mac and
Xcode requirements, read the hardware notice and copy a working installation
command. Offer a separate path for the short Homebrew name, clearly label
formula trust and explain how to launch the app and report problems.

- Test the complete first install in an empty Homebrew prefix and the short
  name after tap setup. Confirm the trusted formula, bundle and notice files.
- Stage static assets with correct absolute sharing URLs for either the public
  preview path or the custom domain. Publish only the web root on a dedicated
  branch. Keep source, workflows, credentials and build archives out of it.
- Check desktop, narrow-screen and keyboard use, links, copy feedback and the
  simulated display controls over HTTPS. Keep the commands readable without JS.
- Preserve the stable download gate. Do not advertise the custom domain until
  it resolves over HTTPS and the intended public site loads there.

## Edge cases and requirements

- The public default branch must work before the first stable release.
- No untrusted pull request may execute on the maintainer's Mac.
- Missing Xcode, unsupported Macs, limited docks and unavailable DDC capabilities
  need explicit explanations. Preserve Gatekeeper, privacy controls and SIP.
- Announce a short Homebrew invocation only when the tap resolves it. Distinguish
  third-party tap installation from acceptance by the Homebrew project.

## Success criteria

Public anonymous readback and a reproducible local build, active Dependabot
configuration, documented channel boundaries, an installable tap or a verified
release gate, and accessible compatibility guidance on GitHub and the site.
