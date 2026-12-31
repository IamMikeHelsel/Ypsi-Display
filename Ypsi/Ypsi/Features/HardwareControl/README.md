# HardwareControl

Direct monitor controls for the Ypsi-only direct-distribution build. Hardware writes
are separate from software dimming and never run automatically on launch or reconnect.

| File | Purpose |
|---|---|
| `README.md` | Backend scope and source references. |
| `DDCModels.swift` | VCP controls (including `0x8D` mute), MCCS input reference presets (`0x60`), unique monitor matching, raw unit rounding, input requests, validated packets and errors. |
| `AppleSiliconDDCTransport.swift` | Serialized IOAVService transport with live identity checks and a fresh setting read before each write. |
| `HardwareControlStore.swift` | Per-monitor probing, independent failures, readback-verified mute toggle, confirmation checks and verified readback. |
| `HardwareControlView.swift` | Physical control warning, offline EULA, backlight, contrast and volume sliders, readback-only mute switch, MCCS input presets and explicit input confirmation. |

Dragging a level previews its rounded percentage. Releasing commits one request.
Arrow keys and accessibility adjustments move one raw monitor unit at a time.
The displayed result comes from the monitor, including when a requested change
was ignored. A failed readback removes that control until the next refresh.

Audio mute uses VESA MCCS VCP `0x8D` and accepts only low-byte `1` (muted) or `2`
(unmuted) with a reported maximum of `0` or `2`. Non-zero Screen Blank high bytes,
`0`/`1` boolean firmware (`maximum == 1`) and other values fail closed and remove the
control until refresh. Mute repeats Set Parameter before verifying readback, and the
toggle holds no local optimistic state.

The transport refuses ambiguous external displays with a shared UUID or identical
vendor, model and serial fields. A stale value or range also cancels the request.
Display changes and sleep invalidate queued writes. The three-second deadline
bounds each transport wait. It cannot retract an operation already in the driver.
If a write may have taken effect, check the physical monitor before retrying.
Input codes retain all 16 bits. Standard MCCS 2.2a/3.0 desktop input presets match
exact 16-bit codes only (never low-byte masking) and omit USB-C / Thunderbolt because
there is no universal standard code; enter the monitor's code manually for those ports.
Confirmation binds the selected monitor, generation and both codes, noting that preset
names are standard MCCS reference names. Ypsi sends a single input change because it
can interrupt the connection. Use the monitor's buttons to return if necessary. Input
switching still requires attended physical acceptance.

Connection and DDC/CI protocol research used [m1ddc](https://github.com/waydabber/m1ddc)
at `9d75fb6c407ac60dc77a9e32c43d60fd0e6d1612`. Ypsi's implementation uses system
frameworks directly and does not invoke, bundle or download that executable.
The current transport supports Apple Silicon; Intel and unsupported connections
retain software appearance controls. Unit tests use fakes and do not write to monitors.
