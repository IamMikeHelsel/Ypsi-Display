# Quick start

Ypsi requires macOS 26 or later. Open `Ypsi/Ypsi.xcodeproj` in a compatible Xcode,
choose the Ypsi scheme and run. CLI build commands are in the [README](../README.md).

## Displays

Click the menu-bar display icon. Pick a size or a starred mode. Ypsi shows up to six
alternative sizes, favoring stars and sizes near the current one. Choose **Refresh displays**
to rescan connected screens after plugging or unplugging hardware. Choose **Open workspace**
for the full list. **Identify** appears when you have more than one screen. **Setups**
appears in the menu after you save your first setup in the workspace.

Select a screen in the sidebar. **Brightness** dims the image to a minimum of 15%;
**Warmth** adds a warm tint. Quick **Appearance presets** (**Daylight**, **Evening**,
**Dim**) jump directly to balanced software values. These software effects do not
change the hardware backlight or calibrated white point. Link the sliders across screens
in Settings.

The resolution slider runs from **Larger text** on the left to **More space** on the right.
Dragging updates the proposed size. Release to preview it. The slider preserves screen
shape and avoids sizes below 600 points on the shorter side. Use **All resolutions…**
to see other shapes and smaller sizes. Search by typing `2560x1440`, `4K` or `60 Hz`.

The refresh picker lists rates available at the current logical and rendered dimensions.
**All resolutions…** includes search, a HiDPI filter and favorite stars.

After a mode switch, choose **Keep** within 15 seconds or **Revert** to go back.
Closing the menu or window leaves the timer running. **Reset dimming & warmth**
in the ellipsis menu attempts rollback and removes all overlays. If recovery fails,
check the connection, refresh and choose **Retry Revert**. After fixing the layout
in System Settings, choose **Use current…** only if each screen looks right.

With multiple displays, **Arrangement** provides relative placement, main-screen
selection and mirror/extend. Those changes use the same timed confirmation flow.
**Match workspace size** matches logical width, not physical pixels per inch.

On an external monitor, choose **Monitor controls → Check controls** to read DDC/CI
values. Backlight, Contrast, Volume and **Mute** (VCP `0x8D`) appear when the monitor
reports a valid, supported range. Values update from readback after you release a slider
or toggle mute. Enable DDC/CI in the monitor's on-screen menu if needed. The current
backend requires Apple Silicon.

**Input source** lists standard MCCS input presets alongside raw decimal or hexadecimal
input. USB-C has no universal MCCS code, so enter your monitor's documented code if a
preset does not match. Switching asks for explicit confirmation and can disconnect this
Mac; keep the monitor's buttons within reach to return. Hardware settings remain on the
monitor after quitting and are not part of saved setups, reconnect restoration, software
shortcuts or **Reset dimming & warmth**.

## Virtual display

With a screen connected, choose **Virtual display** in the sidebar. Give the temporary
desktop a name. Choose a preset or a custom width of 800–2560 and height of 600–1600
points, then select 30 or 60 Hz. Choose **Create display**. Ypsi checks the actual
dimensions, 2× pixels and refresh rate before showing it as connected.

Use this separate desktop in a screen-sharing app or choose **Mirror here** for
a 15-second preview. A mirrored secondary follows its source for software dimming.
Move important windows back before **Remove display…**. If the temporary desktop is
main or mirrored, Ypsi first tries to restore the previous layout. Remove it before
saving, updating or applying a setup. Quitting removes it too.

## Setups

Enter a name and select **Save current** after confirming any pending changes. Setups
contain display identities, modes, layout, mirrors and appearance. **Preview setup** checks
that every required display and mode is available, then previews the complete setup.

Use a setup’s ellipsis menu to rename it, replace it with the current configuration
after confirmation, move it with **Move Up** or **Move Down**, or delete it. Updating
preserves the backup identifier. Reordering sets menu order and controls which setups
occupy the **Control–Option–Command–1 / 2 / 3** shortcut slots. Each setup displays a
status indicator marking the **Current** desk or flagging unavailable displays or modes.

**Export…** writes a versioned JSON file. **Import…** validates and merges setups by their
IDs; it never applies them automatically. The maximum backup size is 1 MB and the maximum
library size is 50 setups. Applying requires the same connected set of displays.

## Settings

Brightness and preview shortcuts have separate switches in **Settings**. Both start off.

| Shortcut | Action |
|---|---|
| Control–Option–Command–Up | Increase software brightness 5 percentage points. |
| Control–Option–Command–Down | Decrease software brightness 5 percentage points. |
| Control–Option–Command–0 | Reset dimming/warmth on all screens and attempt pending rollback. |
| Control–Option–Command–Left / Right | Preview the previous or next favorite on the display under the pointer. |
| Control–Option–Command–1 / 2 / 3 | Preview the corresponding setup in library order. Only occupied slots register. |

Brightness shortcuts target the screen under the pointer, or all screens when linked. Conflicts
are reported in Settings. They do not require Accessibility or Input Monitoring access.

**Launch at login** uses macOS Login Items and displays an approval link if macOS requires
one. The app does not enable login launch or global shortcuts without a user selection.

**Restore this display’s settings on reconnect** is an opt-in per-display setting. It records
the current confirmed mode and appearance. Later changes are recorded only when confirmed;
unsupported or unavailable modes are skipped. Ypsi skips automatic resolution changes for mirrored displays. Turn it off to leave new connections alone.

Choose **Preview support report** or **Copy support report** in **Settings** to inspect
or copy an offline, redacted diagnostic summary. It omits serial numbers, display IDs,
display names, setup names and file paths, and never probes the DDC/CI bus.

Close the workspace to continue using the menu-bar panel. Use the ellipsis menu to quit.
Dimming/warmth overlays are removed on quit. Confirmed display layouts/modes remain for
the current login session; unconfirmed changes attempt rollback.

## Recover an interrupted change

If Ypsi quits unexpectedly, reopen the same copy. Reconnect the original screens
and choose **Restore** in the menu or workspace. Ypsi checks each screen and timing
before applying the saved settings. If it cannot verify the result, the recovery
copy remains available. A failed automatic restore pauses reconnect for that screen.
Turn it back on only after checking the picture.

Choose **Discard…** only if you want to keep the current configuration. This deletes
the recovery copy. Ypsi does not replay physical monitor commands. Use the monitor’s
own controls to restore its input if the picture has disappeared.

Ypsi keeps the original mode or layout, appearance and stable screen identifiers
under `~/Library/Application Support/<bundle identifier>/UnfinishedPreview.json`.
The Homebrew build uses `dev.lab44.ypsi.Local`. Leave this file in place during
recovery and omit it from public bug reports. A preview needs a unique, stable
screen identity and writable storage. To keep a configuration beyond a confirmed
change, save it in **Setups** before making the change.

## Further reading

- [Initial release review](initial-review.md)

- [Mac and display support](compatibility.md)
- [Release channels](release-channels.md)
