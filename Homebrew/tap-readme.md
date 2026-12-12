# Ypsi for Mac

Use Ypsi to adjust display settings from the menu bar, switch resolutions with
a timed preview and save setups. Requires macOS 26 or later on Apple silicon or Intel.
See [Ypsi](https://github.com/IamMikeHelsel/Ypsi-Display) for source and
[releases](https://github.com/IamMikeHelsel/Ypsi-Display/releases) for direct downloads.

## Install

If you used the old source formula, quit Ypsi and remove the formula first
with `brew uninstall --formula ypsi`.

```bash
brew install --cask IamMikeHelsel/ypsi/ypsi
```

Open Ypsi from Applications, then look for the display icon in the menu bar.

For the short install command, add the tap and [trust this cask](https://docs.brew.sh/Tap-Trust).

```bash
brew tap IamMikeHelsel/ypsi
brew trust --cask IamMikeHelsel/ypsi/ypsi
brew install ypsi
```

## Update

```bash
brew update
brew upgrade --cask ypsi
```

## Files

| File | Purpose |
|---|---|
| `README.md` | Installation and upgrade instructions. |
| `Casks/` | Versioned Ypsi app and SHA-256 checksum definition. |
| `LICENSE` | MIT license. |

Maintainers retiring the source formula should remove `Formula/ypsi.rb` when
adding `Casks/ypsi.rb`. Keep one active package named `ypsi`.
