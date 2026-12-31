# Architecture

Ypsi uses SwiftUI for its workspace and menu-bar panel, AppKit for display metadata and
click-through overlays, and public CoreGraphics/ColorSync APIs for modes, configuration
and persistent identities. It has no third-party runtime dependencies.
Apple Silicon hardware control uses dynamically resolved, undocumented CoreDisplay and
IOAVService functions in a dedicated backend.

## Ownership and state

`YpsiApp` owns one `DisplayWorkspace` for the application lifetime. The window's
`ContentView` and menu panel's `QuickControls` share it. The workspace retains one
`ModePickerViewModel` per connected display and forwards its updates, so a closed
popover cannot destroy a rollback timer.

`DisplayMonitor` reports reconfiguration events. The workspace debounces them, refreshes
the inventory and modes, removes disconnected controllers/overlays and restores opted-in
preferences only for newly connected displays. Wake notifications trigger reconciliation.
While a secondary is mirrored, its independent overlay closes. Extending the desktop
restores that overlay, while disconnecting the screen forgets its active overlay state.

The older `DisplayStore` remains as a small inventory abstraction and regression fixture;
the app's interactive state is owned by `DisplayWorkspace`.

## Services

| Protocol | Concrete backend | Responsibility |
|---|---|---|
| `DisplayInventoryProviding` | `CoreGraphicsDisplayInventoryProvider` | Online display metadata. |
| `DisplayModeProviding` | `CoreGraphicsDisplayModeProvider` | Current and available system modes; deduplication. |
| `DisplayModeSwitching` | `CoreGraphicsDisplayModeSwitcher` | A mode change with immediate failure rollback. |
| `DisplayFavoriteStoring` | `UserDefaultsDisplayFavoriteStore` | Stable favorites and confirmed last-used mode. |
| `DisplayConfigurationApplying` | `CoreGraphicsDisplayConfigurationService` | CoreGraphics mode/origin/mirror transaction. |
| `DisplayAppearanceManaging` | `SoftwareBrightnessManager` | Bounded, click-through dim/tint overlays. |
| `DDCTransport` | `AppleSiliconDDCTransport` | Serialized DDC/CI with framebuffer/EDID matching, live UUID checks, bounded retries and readback. |
| `NativeVirtualScreen` | `YPVirtualDisplayDriver` | Runtime-checked virtual screen creation and release. `VirtualDisplayStore` verifies dimensions and coordinates restoration. |

Tests inject fake services. No regression test switches a real display mode or registers
a real global hotkey.

`HardwareControlStore` exposes only observed monitor values. `DDCControl.Kind`
distinguishes `.continuous` ranges, `.mute` toggles, and `.input` codes. Probing is
explicit, controls fail independently, and writes are disabled during display previews.
Read requests and ordinary absolute writes are sent twice for monitors that ignore the
first transfer. An input switch is sent once because it may disconnect the Mac
immediately. Replies must match the requested control and checksum. Mute (VCP `0x8D`)
fails closed by rejecting Screen Blank high bytes and ambiguous `max == 1` ranges; valid
toggles are verified via readback. `DDCStandardInput` provides exact 16-bit MCCS
reference names without hardcoding a universal USB-C code. Hardware values are neither
saved in setups nor written automatically on launch/reconnect; Reset dimming does not
reset the monitor.

## Preview lifecycle

The resolution slider holds a local draft until release. Each selection is checked against
the current mode list. Mode previews retain the original mode across repeated selections.
A common-run-loop timer uses a 15-second wall-clock deadline, so normal menu tracking does
not pause it. Keep records the observed mode. Revert or expiry restores the original and
checks the result. Failed rollback leaves the recovery action available, including when
the first switch and its immediate rollback both fail.

Setup and layout previews capture all display modes, origins, mirror relationships and
software appearance. Only one configuration preview is allowed at a time. The whole
setup is resolved before the backend is invoked. CoreGraphics configuration return codes
are checked, and incomplete transactions are cancelled. Changes apply for the current
login session. Changes to a mirrored display use the same whole-layout preview because
Quartz can adjust other members of the mirror set. Revert checks the identity, mode,
mirror source and independent desktop origin of each restored display. A mirrored
secondary has no independent desktop origin.

Connection changes during a layout preview trigger recovery for the remaining identified
screens. An empty inventory leaves the snapshot available for retry. Normal quit first
reverts pending previews and removes any Ypsi virtual screen. If recovery fails, the
delegate cancels quit and shows the error. Final shutdown removes the overlays. A crash
or force quit can bypass this in-process recovery.

## Persistence and imports

ColorSync UUIDs identify physical displays across runtime-ID changes. Mode descriptors
store logical/render dimensions, refresh and HiDPI status. Refresh comparisons use the
portable mode ID's hundredth-Hz precision to distinguish rates such as 23.976 and 24 Hz.
Setup saving and reconnect restoration require unique, stable display identities. A mirrored
screen skips automatic resolution changes on reconnect. While a Ypsi virtual display
exists, setup saving, setup application and reconnect mode persistence are suspended.

Workspace preferences and setups are JSON in UserDefaults. Import validates schema version,
size, counts, finite/ranged values, unique IDs, integer desktop origins and mirror relationships.
It merges by setup ID and never applies the imported configuration. The combined library
must fit into the 1 MiB export limit before replacing saved data. Preflight refuses
unresolved screens or modes.

Renaming preserves the stored settings. Updating requires explicit confirmation and
captures a new snapshot through the same checks as Save current. Both operations
preserve the setup ID and its position in the library. `moveSetup` reorders the library
while preserving setup IDs so **Move Up / Move Down** directly updates menu and shortcut
order. A stale confirmation cannot overwrite or remove a setup that changed while the
dialog was open.

The workspace caches `SetupStatus` summaries (marking the active setup **Current** or
flagging unavailable setups) alongside `AppearancePreset` definitions (`Daylight`,
`Evening`, `Dim`). `SupportReport` is a pure redacted formatter that reads already
captured workspace and cached hardware state with zero DDC bus probing, allowlisting
and canonicalizing color-space names, replacing display/setup names with generic
positional labels, and omitting serial numbers, display IDs, and file paths.

## Global shortcuts

Brightness and preview shortcuts have separate, initially disabled preferences.
Older preferences retain the brightness setting and grant no preview shortcuts.
`DisplayHotkeys` registers each group atomically using Carbon. A key conflict
disables the affected group and identifies the chord in Settings. Tests inject
`DisplayHotkeyRegistering` and synthetic display IDs.

All chords use Control–Option–Command. Up, Down and 0 adjust or reset appearance.
Left and Right cycle the starred resolutions on the screen under the pointer.
Keys 1–3 preview setups in library order. Only occupied positions are registered.
Reordering with `moveSetup` or deleting a setup updates which setups occupy slots 1–3.
Preview shortcuts use the same display controllers and 15-second rollback path as the
window and menu. The workspace calls `onShortcutPreview` to reveal the decision or a
failed preflight.

## Permissions and integration

The application follows the approved Ypsi-only direct-distribution policy: App Sandbox
is disabled, while Hardened Runtime, release signing and notarization remain required.
Setup import/export still uses user-selected files. Undocumented display backends are
isolated behind explicit capability and identity checks. Global shortcuts use Carbon's
registered hotkey API, not Accessibility event interception. Launch at login uses
`SMAppService` and remains opt-in. Neither integration is enabled by unit-test startup.

See the [workspace source map](../Ypsi/Ypsi/Features/DisplayWorkspace/README.md).
