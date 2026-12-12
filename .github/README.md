<img src="../site/ypsi.png" alt="" width="80">

# Ypsi for Mac

Ypsi is a free, open-source alternative to BetterDisplay for macOS 26 and later.
Change brightness, warmth, resolution and refresh rate from the menu bar.
Save a desk setup and restore it when you reconnect your screens.

[Try Ypsi](https://iammikehelsel.github.io/Ypsi-Display/) · [Supported Macs and displays](../docs/compatibility.md) · [Quick start](../docs/quickstart.md) · [MIT license](../LICENSE) · [Sponsor Ypsi](../SPONSORS.md)

![Ypsi workspace with two displays, appearance controls and available resolutions](../site/workspace.webp)

## Install the source preview

You’ll need macOS 26 or later and full Xcode 26 or later. A notarized app is still
in testing. See [installation and test results](../README.md) or [all releases](https://github.com/IamMikeHelsel/Ypsi-Display/releases).

**Before you install**, read the [EULA and hardware risks](../EULA.txt).
Running hardware at its limits or outside manufacturer recommendations can
damage it. Some changes persist after you quit.

```sh
brew install IamMikeHelsel/ypsi/ypsi
ypsi
```

[Try the short Homebrew command](https://github.com/IamMikeHelsel/homebrew-ypsi) · [Contribute](../CONTRIBUTING.md) · [Report a problem](https://github.com/IamMikeHelsel/Ypsi-Display/issues)

## Project maintenance

The public repository accepts contributions without running pull requests on a
maintainer Mac. Build and signing credentials stay outside this repository.

| File or folder | Purpose |
|---|---|
| README.md | Project settings and file inventory |
| FUNDING.yml | Sponsor button for direct funding inquiries |
| CODEOWNERS | Maintainer review routing |
| ISSUE_TEMPLATE/ | Bug reports, feature requests and support links |
| dependabot.yml | Weekly grouped GitHub Actions updates on testing |
| workflows/ | Reusable verification recipe for trusted checkouts |
