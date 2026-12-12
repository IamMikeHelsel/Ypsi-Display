# HardwareControl

Direct monitor controls for the Ypsi-only direct-distribution build. Hardware writes
are separate from software dimming and never run automatically on launch or reconnect.

| File | Purpose |
|---|---|
| `README.md` | Backend scope and source references. |
| `DDCModels.swift` | VCP controls, unique monitor matching, raw unit rounding, input requests, validated packets and errors. |
| `AppleSiliconDDCTransport.swift` | Serialized IOAVService transport with live identity checks and a fresh setting read before each write. |
| `HardwareControlStore.swift` | Per-monitor probing, independent failures, confirmation checks and verified readback. |
| `HardwareControlView.swift` | Physical control warning, offline EULA, backlight, contrast and volume sliders, and explicit input confirmation. |

Dragging a level previews its rounded percentage. Releasing commits one request.
Arrow keys and accessibility adjustments move one raw monitor unit at a time.
The displayed result comes from the monitor, including when a requested change
was ignored. A failed readback removes that control until the next refresh.

The transport refuses ambiguous external displays with a shared UUID or identical
vendor, model and serial fields. A stale value or range also cancels the request.
Display changes and sleep invalidate queued writes. The three-second deadline
bounds each transport wait. It cannot retract an operation already in the driver.
If a write may have taken effect, check the physical monitor before retrying.
Input codes retain all 16 bits. Confirmation binds the selected monitor and both
codes. Ypsi sends a single input change because it can interrupt the connection.
Use the monitor's buttons to return if necessary. Input switching still requires
attended physical acceptance.

Connection and DDC/CI protocol research used [m1ddc](https://github.com/waydabber/m1ddc)
at `9d75fb6c407ac60dc77a9e32c43d60fd0e6d1612`. Ypsi's implementation uses system
frameworks directly and does not invoke, bundle or download that executable.
The current transport supports Apple Silicon; Intel and unsupported connections
retain software appearance controls. Unit tests use fakes and do not write to monitors.
