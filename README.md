<img src="site/ypsi.png" alt="" width="72" align="right">

# Ypsi for Mac

**Free, open-source display controls for macOS 26 and later.** Ypsi is an
independent alternative to BetterDisplay for everyday tasks. Adjust brightness
and warmth, switch resolutions and recall a saved desk from your menu bar.
Your settings stay on this Mac. No account, tracking or paid features.

[Interactive demo](https://ypsi.lab44.dev/) · [Compatibility](docs/compatibility.md) · [Quick start](docs/quickstart.md) · [Release channels](docs/release-channels.md) · [MIT license](LICENSE) · [Sponsor Ypsi](SPONSORS.md)

## Get the source preview

<!-- latest-preview -->

**[Ypsi 1.1.0 preview 4](https://github.com/IamMikeHelsel/Ypsi-Display/releases/tag/source-1.1.0-preview.4)** · **Build 5** · [Source code](https://github.com/IamMikeHelsel/Ypsi-Display/tree/source-1.1.0-preview.4)

The menu now shows nearby and starred sizes first. Ypsi saves the original settings before a preview and offers Restore after an unexpected quit. Monitor changes pause during previews, and failed rollbacks keep a recovery copy.

<!-- /latest-preview -->

[Initial code review and remaining checks](docs/initial-review.md) · [Recover an interrupted change](docs/quickstart.md#recover-an-interrupted-change)

You need **macOS 26 or later** and **full Xcode 26 or later**. Command Line
Tools alone won’t work. The first notarized app is still in testing. Follow
[Releases](https://github.com/IamMikeHelsel/Ypsi-Display/releases) for updates.

> [!WARNING]
> Read the [EULA and hardware risks](EULA.txt) before installing. Physical
> settings can persist after you quit. Exceeding a monitor’s recommended limits
> can damage it. If an input change hides the picture, use the monitor’s buttons
> to switch back.

### Install with Homebrew

Review [Ypsi’s formula](https://github.com/IamMikeHelsel/homebrew-ypsi/blob/main/Formula/ypsi.rb)
before running it. Using its full name [trusts the individual formula](https://docs.brew.sh/Tap-Trust),
allowing [Homebrew](https://brew.sh/) to run its code with your permissions.
Paste both lines into Terminal to build the preview and launch the menu-bar app.

```sh
brew install IamMikeHelsel/ypsi/ypsi
ypsi
```

Quit Ypsi before upgrading or uninstalling. See the [tap guide](https://github.com/IamMikeHelsel/homebrew-ypsi)
for updates, removal and short-name installation.

### Build without Homebrew

To try the latest development code, clone the `testing` branch. It can include
changes made since the tagged preview.

```sh
git clone --branch testing https://github.com/IamMikeHelsel/Ypsi-Display.git
cd Ypsi-Display
bash scripts/build-local.sh
```

Run the printed `open` command. Both paths sign the app locally and keep its
preferences separate from the Developer ID build. Quit Ypsi before switching copies.

## Try it

1. Click the display icon in your menu bar. Try **Daylight**, **Evening** or
   **Dim**, or move **Brightness** and **Warmth**. **Reset all** clears both
   effects on every screen. Use **Refresh displays** after reconnecting hardware.
2. Choose **Open workspace** and select a display. Drag toward **Larger text**
   or **More space** and release. Choose **Keep** within 15 seconds or wait
   for Ypsi to restore the previous mode. If recovery fails, choose **Retry Revert**.
3. Open **Setups** and choose **Save current**. Use **Move Up** or **Move Down**
   to set menu order and shortcut slots. A setup includes display modes, layout
   and software appearance. Physical monitor settings stay separate.
4. Close the workspace to keep Ypsi in the menu bar. Use the ellipsis menu to quit.

![Workspace with two example screens, appearance sliders, resolutions and monitor controls](site/workspace.webp)

## How Ypsi works

![Software effects clear on quit. Ypsi saves the original settings before a 15-second preview. Keep accepts the change. Revert or a timeout attempts recovery. After a crash, reopen Ypsi and choose Restore. Physical monitor changes can persist.](docs/how-ypsi-works.svg)

If Ypsi closes during a preview, reconnect the original displays and choose **Restore** when you reopen it. Ypsi checks each display and mode before applying the saved settings. [Read the recovery guide](docs/quickstart.md#recover-an-interrupted-change).

## What works on your desk?

| Setup | Controls |
|---|---|
| Apple silicon or [supported Intel Mac](docs/compatibility.md#check-your-mac) | Dim or warm the image, pick appearance presets (**Daylight**, **Evening**, **Dim**), choose available resolutions and refresh rates, star favorite modes and save or reorder setups. |
| Built-in or Apple external screen | Use macOS for the physical backlight where available. |
| Compatible DDC/CI monitor on Apple silicon | Choose **Monitor controls → Check controls** to check backlight, contrast, volume, mute and input (standard MCCS presets or custom codes) separately. A dock or adapter can block access. |
| Multiple screens | Identify and arrange displays, choose a main screen, mirror or extend the desktop. |
| Screen sharing | Create a temporary HiDPI desktop at 30 or 60 Hz with a screen connected. |

**Tested on hardware.** Using an M4 Max Mac, we changed and restored backlight
and contrast on a Dell U2720Q. The monitor ignored a volume change.
We also created and removed a virtual desktop at both refresh rates. Intel
Macs, physical mirroring, mute, input switching and wake recovery still need
hands-on testing. [See the test notes](docs/compatibility.md#what-weve-tested).

DDC and virtual screens depend on undocumented macOS interfaces that may
change with OS updates. Ypsi uses the physical display modes macOS provides.
HDR boosting and physical EDID overrides are outside its current scope.

## Help and sponsorship

In Ypsi, choose **Settings → Copy support report** to copy a redacted summary
that omits serial numbers, display IDs, display names, setup names and file paths.
Share a [hardware compatibility report](https://github.com/IamMikeHelsel/Ypsi-Display/issues/new?template=hardware_report.yml),
[report a bug](https://github.com/IamMikeHelsel/Ypsi-Display/issues/new?template=bug_report.yml)
or [email support](mailto:mike@lab44.dev?subject=Ypsi%20support).
[Report security issues privately](SECURITY.md).

[Sponsor Ypsi or lend a display](SPONSORS.md) to help test more hardware.
Sponsorship is optional. All features stay free.

## Project

To [contribute](CONTRIBUTING.md), use `testing` and run `bash scripts/verify.sh`
with full Xcode and Python 3.9 or later. The [build guide](docs/building.md)
covers app tests, website checks, packaging and release verification.

| Path | Contents |
|---|---|
| [Ypsi](Ypsi/README.md) | SwiftUI app, Xcode project and native tests |
| [docs](docs/README.md) | Compatibility, usage, architecture and release channels |
| [scripts](scripts/README.md) | Local builds, verification and release checks |
| [Homebrew](Homebrew/README.md) | Future signed cask preparation and tests |
| [site](site/README.md) | Static website and interactive demo |
| [Resources](Resources/README.md) | Icon artwork |
| [.github](.github/README.md) | Issue forms, ownership, Dependabot and reusable verification |
| [.swift-format](.swift-format) | Swift formatting configuration |
| [.gitignore](.gitignore) | Local credentials, signing material, recovery data and build exclusions |
| [README.md](README.md) | Installation and first steps |
| [Ypsi.md](Ypsi.md) | Implementation and test map |
| [SPONSORS.md](SPONSORS.md) | Voluntary sponsorship and hardware testing inquiries |
| [EULA.txt](EULA.txt) | End-user license and hardware risk notice |
| [LICENSE](LICENSE) | MIT license |
| [SECURITY.md](SECURITY.md) | Security reporting and distribution policy |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Contribution and review process |
