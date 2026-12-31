# Project map

See [the repository layout](README.md#project), [architecture](docs/architecture.md)
and [compatibility guide](docs/compatibility.md).

| Implemented feature | Source and tests |
|---|---|
| [How Ypsi works](docs/how-ypsi-works.svg) | Illustrated guide to display controls and recovery |
| Quick controls and [interrupted preview recovery](Ypsi/Ypsi/Features/DisplayWorkspace/PreviewRecoveryStore.swift) | [Initial release review](docs/initial-review.md) |
| Version and build in Settings, automatic source previews | [Release channels](docs/release-channels.md), [publisher and tests](scripts/README.md) |
| Offline license and hardware warnings | [Hardware notice spec](docs/hardware-notice-spec.md), [EULA](EULA.txt) and [MIT license](LICENSE) |
| Inventory and mode selection | [App models](Ypsi/Ypsi/README.md), [native tests](Ypsi/YpsiTests/README.md) |
| Quick controls, appearance presets (`Daylight`, `Evening`, `Dim`), saved setups with ordering and status, redacted support report, recovery and virtual displays | [Display workspace](Ypsi/Ypsi/Features/DisplayWorkspace/README.md) |
| Physical monitor controls (DDC/CI backlight, contrast, volume, mute and standard MCCS input presets or custom codes) | [Hardware service](Ypsi/Ypsi/Features/HardwareControl/README.md) |
| Source previews and stable verification | [Distribution spec](docs/public-distribution-spec.md), [channel guide](docs/release-channels.md) |
| [Interactive preview](https://ypsi.lab44.dev/), Homebrew instructions and branded link preview | [Website and share card](site/README.md) |

[Support development](SPONSORS.md) through voluntary sponsorship or display testing. All app features stay free.

## Pending

The first notarized stable app and corresponding binary cask require release
acceptance. Intel testing, physical multi-monitor recovery and broader dock
coverage remain open. See [compatibility](docs/compatibility.md) for the tested
hardware. Headless virtual screens, physical EDID overrides, Intel DDC and
HDR boosting are outside the current feature set.
