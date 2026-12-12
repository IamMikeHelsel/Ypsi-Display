<img src="site/ypsi.png" alt="" width="80">

# Ypsi for Mac

**Free, open-source display controls for macOS 26 and later.** Ypsi is an independent
alternative to BetterDisplay for everyday tasks. Adjust brightness and warmth,
switch resolutions or restore an entire desk from the menu bar. No account,
tracking or paid features.

[Try Ypsi](https://iammikehelsel.github.io/Ypsi-Display/) · [Mac and display compatibility](docs/compatibility.md) · [Quick start](docs/quickstart.md) · [Release channels](docs/release-channels.md) · [MIT license](LICENSE) · [Sponsor Ypsi](SPONSORS.md)

![Ypsi showing a Studio Display and a MacBook Pro, with appearance, resolution and monitor controls](site/workspace.webp)

## Get the source preview

**Hardware risk.** Ypsi can help you run a screen at its limits or outside the
manufacturer’s recommended settings. Changes can persist after quitting and
may damage equipment. Read the [EULA and hardware risks](EULA.txt) before
installing. Your [MIT license](LICENSE) rights are unchanged.

**Ypsi 1.1.0 is available as source.** You need full Xcode 26 or newer to build it.
For a ready-to-open Mac app, follow [Releases](https://github.com/IamMikeHelsel/Ypsi-Display/releases).
The first notarized binary is still in testing.

With [Homebrew](https://github.com/IamMikeHelsel/homebrew-ypsi), use the full package name for the first install.

```sh
brew install IamMikeHelsel/ypsi/ypsi
ypsi
```

Prefer to build it yourself? From a terminal on your Mac, run the following commands.

```sh
git clone https://github.com/IamMikeHelsel/Ypsi-Display.git
cd Ypsi-Display
bash scripts/build-local.sh
```

Run the printed `open` command. Both paths build for your Mac with a local
signature and separate preferences from the distribution app. Quit Ypsi before switching copies.
See [build and test instructions](docs/building.md).

## What works on your desk?

| Setup | Controls |
|---|---|
| Apple silicon Mac or [supported Intel Mac](docs/compatibility.md#check-your-mac) | Software dimming and warmth, available resolutions, refresh rates, favorites and saved setups |
| Built-in or Apple external screen | Choose the modes macOS provides. Use macOS to change the physical backlight where available. |
| Compatible DDC/CI monitor on Apple silicon | Check physical backlight, contrast, volume and input support separately. Docks and adapters can limit access. |
| Two or more screens | Identify displays, arrange them, select a main screen, mirror or extend. Physical multi-screen acceptance is ongoing. |
| Screen sharing | Create one temporary HiDPI desktop at 30 or 60 Hz on a compatible Mac with a screen attached. |

We verified backlight and contrast changes and restoration on a Dell U2720Q
with an M4 Max. That monitor ignored a volume change. We also tested creating
and removing a virtual desktop at both refresh rates. Intel execution, physical
mirroring, input switching and wake recovery still need hands-on testing.
[Read the full test notes](docs/compatibility.md#what-weve-tested).

## Try it

1. Select a screen. Use **Brightness** and **Warmth** for software appearance,
   or **Monitor controls → Check controls** for physical controls.
2. Drag toward **Larger text** or **More space** and release. Choose **Keep**
   within 15 seconds, or let Ypsi restore the previous mode. Use **Revert**
   to retry if the restore fails.
3. Open **Setups** and save your desk. A setup includes modes, layout and
   appearance. Monitor hardware values stay separate.
4. Close the window to leave Ypsi in the menu bar. Use the ellipsis menu to quit.

Input changes can disconnect the Mac. Use the monitor’s buttons to switch back.
DDC and virtual screens use undocumented macOS interfaces and can change with
OS updates. Ypsi does not provide physical EDID overrides or HDR boosting.

## Project

[Contribute](CONTRIBUTING.md) · [Report a bug](https://github.com/IamMikeHelsel/Ypsi-Display/issues/new?template=bug_report.yml) · [Report a security issue privately](SECURITY.md)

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
| [.gitignore](.gitignore) | Local build and editor exclusions |
| [README.md](README.md) | Installation and first steps |
| [Ypsi.md](Ypsi.md) | Implementation and test map |
| [SPONSORS.md](SPONSORS.md) | Voluntary sponsorship and hardware testing inquiries |
| [EULA.txt](EULA.txt) | End-user license and hardware risk notice |
| [LICENSE](LICENSE) | MIT license |
| [SECURITY.md](SECURITY.md) | Security reporting and distribution policy |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Contribution and review process |
