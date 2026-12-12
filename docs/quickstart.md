# Quick start

Ypsi requires macOS 26 or later. Open `Ypsi/Ypsi.xcodeproj` in a compatible Xcode,
choose the Ypsi scheme and run. CLI build commands are in the [README](../README.md).

## Displays

Click the display icon in the menu bar for quick adjustments. Choose a display, click
a starred mode or open **Setups** to preview a saved desk. Choose **Open workspace**
to see the full list of displays in the sidebar. **Identify** numbers each screen.

Select a screen in the sidebar. **Brightness** dims the image to a minimum of 15%;
**Warmth** adds a warm tint. These software effects do not change the hardware backlight
or calibrated white point. Link the sliders across screens in Settings.

The resolution slider runs from **Larger text** on the left to **More space** on the right.
Dragging updates the proposed size. Release to preview it. The slider preserves screen
shape and avoids sizes below 600 points on the shorter side. Use **All resolutions…**
to see other shapes and smaller sizes. Search by typing `2560x1440`, `4K` or `60 Hz`.

The refresh picker lists rates available at the current logical and rendered dimensions.
**All resolutions…** includes search, a HiDPI filter and favorite stars.

After a mode switch, choose **Keep** within 15 seconds. **Revert** restores the original
mode; closing the window or menu does not stop the timer. **Reset dimming & warmth** in the ellipsis menu attempts rollback and removes all overlays.
A failed restoration keeps Revert available and can cancel quitting. Check the connection, refresh and try again.

With multiple displays, **Arrangement** provides relative placement, main-screen
selection and mirror/extend. Those changes use the same timed confirmation flow.
**Match workspace size** matches logical width, not physical pixels per inch.

On an external monitor, choose **Monitor controls → Check controls** to read DDC/CI
values. Backlight, Contrast and Volume appear when the monitor reports a valid
range. Values update from readback after you release a slider. Enable DDC/CI in the
monitor's on-screen menu if needed. The current backend requires Apple Silicon.

**Input source** accepts a monitor-documented decimal or hexadecimal code and asks for
confirmation. Switching can disconnect this Mac; use the monitor's buttons to return.
Hardware settings remain on the monitor after quitting and are not part of saved setups,
reconnect restoration, software shortcuts or **Reset dimming & warmth**.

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
after confirmation, or delete it. Updating preserves the backup identifier.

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

Close the workspace to continue using the menu-bar panel. Use the ellipsis menu to quit.
Dimming/warmth overlays are removed on quit. Confirmed display layouts/modes remain for
the current login session; unconfirmed changes attempt rollback.

## Further reading

- [Mac and display support](compatibility.md)
- [Release channels](release-channels.md)
