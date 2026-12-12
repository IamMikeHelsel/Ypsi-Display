# Will Ypsi work with my Mac and display?

Ypsi requires **macOS 26 or later**. The universal candidate contains Apple silicon
and Intel code. The Homebrew source preview builds for the Mac running Xcode. Physical monitor controls require **Apple silicon** and a
monitor connection that supports DDC/CI. Software dimming works independently.

## Check your Mac

Find your model and chip in **Apple menu → About This Mac**. Check Apple’s lists for
[macOS 26 Tahoe](https://support.apple.com/en-us/122867) or
[macOS 27 Golden Gate](https://support.apple.com/en-us/127255).
Select your Mac family below for display limits and specifications.

| Mac | Apple silicon | Intel (Ypsi on macOS 26 only) |
|---|---|---|
| [MacBook Air](https://support.apple.com/en-us/122212) | M1 and later | None |
| [MacBook Pro](https://support.apple.com/en-us/101571) | M1 and later | 16-inch 2019, or 13-inch 2020 with **four** Thunderbolt 3 ports |
| [MacBook Neo](https://support.apple.com/en-us/126473) | A18 Pro | None |
| [iMac](https://support.apple.com/en-us/108054) | 24-inch models from 2021 | 27-inch Retina 5K, 2020 |
| [Mac mini](https://support.apple.com/en-us/102194) | M1 and later | None |
| [Mac Studio](https://support.apple.com/en-us/101910) | All models | None |
| [Mac Pro](https://support.apple.com/en-us/101829) | 2023 | 2019 |

## Check your display

| Your setup | What to expect |
|---|---|
| Built-in Mac screen | Choose available modes, dim the image or add warmth. Use macOS for the physical backlight. |
| Apple external display | Use Ypsi for modes and appearance. Use macOS brightness controls where available. Apple display hardware controls are unverified in Ypsi. |
| External monitor with DDC/CI | Choose **Monitor controls → Check controls**. Ypsi checks backlight, contrast, volume and input separately. A monitor can report a value and still ignore changes. |
| Multiple displays | **Identify** numbers the screens. Ypsi declines hardware commands for indistinguishable monitors. Mirrored screens follow their source for dimming and warmth. |
| Virtual display | With a screen connected, add one temporary 2× desktop, 800–2560 points wide and 600–1600 high, at 30 or 60 Hz. Remove it manually or quit Ypsi. Headless startup is unavailable. |

**Brightness** under **Appearance** dims the image down to 15%. **Backlight**
changes the monitor itself. **Reset dimming & warmth** and quitting clear the
software effects only. Keep the monitor’s buttons within reach when switching
inputs. You may need them to get the Mac’s picture back.

## What we’ve tested

On an M4 Max Mac running macOS 27.2.1, a **Dell U2720Q** reported and restored
both backlight and contrast changes. A volume change left the reported value
unchanged. We read the input without switching it.

We also verified an extended virtual desktop at **1920 × 1080 points**
(3840 × 2160 rendered pixels) at both **30 and 60 Hz**, including removal.
Physical mirroring, multiple physical monitors, hotplug, wake and Intel hardware
still need hands-on testing. DDC/CI and virtual screens rely on undocumented
macOS interfaces, so support can change with OS updates.

## Missing a screen, resolution or control?

1. Check **System Settings → Displays**. Ypsi uses the modes macOS offers
   for physical screens. Resolution and refresh depend on the Mac, other
   displays, [cable and adapter](https://support.apple.com/en-us/102501).
2. Try connecting directly instead of through a hub or dock. A video signal
   alone doesn’t establish DDC/CI support. Enable DDC/CI in the monitor’s
   menu if available, then refresh Ypsi and check controls again.
3. If a preview is unreadable, wait 15 seconds for automatic recovery.
   If it fails, check the connection and choose **Revert** again.

[Report a compatibility issue](https://github.com/IamMikeHelsel/Ypsi-Display/issues/new?template=bug_report.yml)
with the Ypsi and macOS versions, Mac model and chip, monitor model, cable
and dock, requested setting and observed result. Omit serial numbers, display
identifiers and personal information. See the [quick start](quickstart.md)
for control and recovery steps.
