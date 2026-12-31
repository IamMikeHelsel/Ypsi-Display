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
| External monitor with DDC/CI | Choose **Monitor controls → Check controls**. Ypsi checks backlight, contrast, volume, **mute**, and **input source** separately, offering standard MCCS input presets alongside custom decimal or hex codes. USB-C has no universal MCCS code. A monitor can report a value and still ignore changes; input switching requires explicit confirmation and the monitor’s buttons for recovery. |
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

## Troubleshooting

1. **Missing screen, resolution or refresh rate.** Check **System Settings → Displays**.
   Ypsi uses the modes macOS offers for physical screens. Resolution and refresh
   depend on the Mac, other displays, [cable and adapter](https://support.apple.com/en-us/102501).
   Use **Refresh displays** in the menu bar after reconnecting hardware.
2. **Missing hardware controls.** Try connecting directly instead of through a hub
   or dock. A video signal alone doesn’t establish DDC/CI support. Enable DDC/CI
   in the monitor’s on-screen menu if available, then refresh Ypsi and run
   **Monitor controls → Check controls** again.
3. **Volume or mute ignored by the monitor.** Ypsi verifies writes through readback.
   Some monitors expose audio or mute VCP ranges yet ignore commands over DisplayPort,
   HDMI, or USB-C, or report an unsupported mute encoding that Ypsi declines rather
   than risking a screen blank.
4. **Blank screen after a resolution or layout preview.** Wait 15 seconds for
   automatic recovery without choosing **Keep**. If rollback fails, check the
   connection and choose **Retry Revert**. If Ypsi closed unexpectedly, reopen it,
   reconnect the original screens and choose **Restore**.
5. **Blank screen after switching monitor input.** **Restore** and quitting do not
   replay or undo physical monitor commands. Use the monitor’s own buttons to
   switch back to your Mac’s input.

## Hardware testing checklist

- Software dimming, warmth and appearance presets (**Daylight**, **Evening**, **Dim**)
- Resolution and refresh preview (**Keep** and 15-second **Revert**)
- DDC/CI backlight and contrast readback and restoration
- DDC/CI volume and mute toggle (noting whether changes take effect or are ignored)
- DDC/CI input source read, standard preset or custom code switch, and monitor-button return
- Temporary virtual display creation (30 and 60 Hz) and removal
- Multi-display arrangement, mirroring, hotplug or sleep/wake recovery

## Share a redacted support report

In Ypsi, open **Settings** and choose **Preview support report** to inspect what will
be copied, or **Copy support report** to place it on your clipboard. Generating the
report stays offline and does not probe the DDC/CI bus.

- **Included:** app version and build, macOS version, CPU architecture, workspace
  flags (saved setup count, virtual display active, link appearance, shortcut
  toggles, pending change and recovery flags), connected display count, generic
  positional display labels, built-in/external/virtual and mirror status, logical
  and rendered resolution, UI scale, refresh rate, available mode count,
  canonicalized color-space names, HDR headroom, identity-stability and
  restore-on-connect flags, software appearance percentages, and cached control
  summaries.
- **Omitted:** serial numbers, display IDs, display names, setup names and file paths.

Share results with a [hardware compatibility report](https://github.com/IamMikeHelsel/Ypsi-Display/issues/new?template=hardware_report.yml)
or [report a bug](https://github.com/IamMikeHelsel/Ypsi-Display/issues/new?template=bug_report.yml).
See the [quick start](quickstart.md) for control and recovery steps.
