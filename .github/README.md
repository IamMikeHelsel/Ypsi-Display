[![Ypsi. One menu. Every display. Free display controls for Mac.](../site/share.jpg)](https://ypsi.lab44.dev/)

# Ypsi for Mac

Make text larger for reading, warm the screen in the evening or switch your
whole desk back to a saved layout. Ypsi puts these controls in the menu bar.
It’s a free, [open-source](../LICENSE) alternative to BetterDisplay, with no
account, analytics or paid features.

[Try the interactive demo](https://ypsi.lab44.dev/) · [Check your Mac and monitor](../docs/compatibility.md) · [Quick start](../docs/quickstart.md) · [Sponsor Ypsi](../SPONSORS.md)

## Install the source preview

<!-- latest-preview -->

**[Ypsi 1.1.0 preview 4](https://github.com/IamMikeHelsel/Ypsi-Display/releases/tag/source-1.1.0-preview.4)** · **Build 5** · [Source code](https://github.com/IamMikeHelsel/Ypsi-Display/tree/source-1.1.0-preview.4)

The menu now shows nearby and starred sizes first. Ypsi saves the original settings before a preview and offers Restore after an unexpected quit. Monitor changes pause during previews, and failed rollbacks keep a recovery copy.

<!-- /latest-preview -->

[Initial code review and remaining checks](../docs/initial-review.md) · [Recover an interrupted change](../docs/quickstart.md#recover-an-interrupted-change)

You’ll need **macOS 26 or later**, **full Xcode 26 or later** and
[Homebrew](https://brew.sh/). Command Line Tools alone won’t work. Homebrew
builds and signs the app on your Mac. A notarized download is still in testing.

> [!WARNING]
> Read the [EULA and hardware risks](../EULA.txt) before installing. Physical
> settings can persist after you quit. Exceeding a monitor’s recommended limits
> can damage it. If an input change hides the picture, use the monitor’s buttons
> to switch back.

[Review Ypsi’s formula](https://github.com/IamMikeHelsel/homebrew-ypsi/blob/main/Formula/ypsi.rb)
first. The install command trusts that formula to run code with your permissions.
Paste both lines into Terminal to install and launch Ypsi.

```sh
brew install IamMikeHelsel/ypsi/ypsi
ypsi
```

[Update or uninstall](https://github.com/IamMikeHelsel/homebrew-ypsi) · [Build without Homebrew](../README.md#build-without-homebrew) · [All releases](https://github.com/IamMikeHelsel/Ypsi-Display/releases)

## Try it on your Mac

1. Click the display icon in the menu bar. Move **Warmth** a little, then
   choose **Reset all** to clear dimming and warmth on every screen.
2. Choose **Open workspace** and select a display. Move the resolution slider
   toward **Larger text**. Choose **Keep** within 15 seconds or let Ypsi try
   to restore the previous mode. If that fails, choose **Retry Revert**.
3. Use **Setups** to save the arrangement, modes and appearance of your desk.
   For a presentation, create a temporary **Virtual display** and share just
   that screen.

[![Ypsi workspace showing two example displays, brightness, warmth and resolution controls](../site/workspace.webp)](../docs/quickstart.md)

## How Ypsi works

![Software effects clear on quit. Ypsi saves the original settings before a 15-second preview. Keep accepts the change. Revert or a timeout attempts recovery. After a crash, reopen Ypsi and choose Restore. Physical monitor changes can persist.](../docs/how-ypsi-works.svg)

If Ypsi closes during a preview, reconnect the original displays and choose **Restore** when you reopen it. Ypsi checks each display and mode before applying the saved settings. [Read the recovery guide](../docs/quickstart.md#recover-an-interrupted-change).

## How well will it work?

Software dimming and warmth work independently of the monitor’s backlight.
Physical controls require Apple silicon and a compatible DDC/CI connection.
On an M4 Max Mac with a Dell U2720Q, we changed and restored backlight and
contrast. The monitor ignored a volume change. Intel Macs, physical mirroring,
input switching and wake recovery still need hands-on testing.
[See compatibility and test results](../docs/compatibility.md).

## Get help or pitch in

- [Report a display issue](https://github.com/IamMikeHelsel/Ypsi-Display/issues/new?template=bug_report.yml),
  share a [hardware compatibility report](https://github.com/IamMikeHelsel/Ypsi-Display/issues/new?template=hardware_report.yml),
  or [email support](mailto:mike@lab44.dev?subject=Ypsi%20support). Use
  **Settings → Copy support report** to omit serial numbers, display IDs, display names, setup names and file paths.
- [Sponsor Ypsi or lend test hardware](../SPONSORS.md) to help cover more
  Macs, monitors and docks. Every feature stays free.
- [Contribute](../CONTRIBUTING.md) or [report a security issue privately](../SECURITY.md).

<details>
<summary>GitHub project files</summary>

The [project map](../README.md#project) covers the app, tests and build tools.
This folder holds GitHub settings and contribution resources.

| File or folder | Purpose |
|---|---|
| [README.md](README.md) | Repository welcome page and GitHub file inventory |
| [FUNDING.yml](FUNDING.yml) | Sponsor button for voluntary funding inquiries |
| [CODEOWNERS](CODEOWNERS) | Maintainer review routing |
| [ISSUE_TEMPLATE/](ISSUE_TEMPLATE/README.md) | Bug reports (`bug_report.yml`), hardware compatibility reports (`hardware_report.yml`), feature requests and support links |
| [dependabot.yml](dependabot.yml) | Weekly grouped GitHub Actions updates on testing |
| [workflows/](workflows/README.md) | Reusable verification for trusted checkouts |

</details>
