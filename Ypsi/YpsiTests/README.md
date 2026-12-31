# Ypsi/YpsiTests

XCTest unit-test suite for the Xcode project app target (`Ypsi/Ypsi/`). Tests are run inside the macOS host app via `xcodebuild test`.

## Files

| File | Purpose |
|------|---------|
| `ContentViewTests.swift` | Installed build label and fallbacks, release link, scale drag, mode search and choices, artwork, byte-for-byte notice checks and macOS 26 minimum version policy. |
| `DisplayStoreTests.swift` | Verifies that `DisplayStore.refresh()` populates its `displays` array from a stubbed `DisplayInventoryProviding` provider. |
| `HardwareControlTests.swift` | DDC wire/checksum fixtures, full-width input values, bounded commands, independent capability failures, actual readback, stale/disconnected targets and pending-preview gating. No monitor writes. |
| `DisplayInventoryProviderTests.swift` | Tests `CoreGraphicsDisplayInventoryProvider.prune(displays:count:)` for within-bounds, equal-bounds, and exceeding-bounds count values. |
| `DisplayModeServiceTests.swift` | Asserts that `CoreGraphicsDisplayModeSwitcher.apply(mode:)` throws `.missingUnderlyingMode` when no underlying `CGDisplayMode` is present. |
| `DisplayWorkspaceTests.swift` | Simulated abrupt termination, protected recovery files, blocked reconnects, failed retries, linked appearance, setup preflight, keep/timeout/retry, live readback, display-ID reuse before refresh, disconnects, reconnect opt-in, JSON validation and layout geometry. No physical display writes. |
| `DisplayPersistenceTests.swift` | Stable favorites across runtime ID changes, legacy migration and fractional refresh/mode descriptor identity. |
| `ModePickerViewModelTests.swift` | Exercises `ModePickerViewModel` — initial load populates grouped modes, slider index, and favorites; applying a favorite invokes the switcher and persists last-used only after Keep; toggling favorites updates the store; and failed/repeated previews, failed rollback, unsupported reconnect modes, no-op selection and slider direction have regression coverage. Uses stub implementations of all injected protocols. |
| `SupportReportTests.swift` | Redacted support report determinism, injected environments and architectures, canary/newline redaction, color-space allowlist, zero hardware probing and empty/unstable/duplicate identity handling. |
| `VirtualDisplayTests.swift` | Virtual screen request limits, ownership, live readback, rejection, removal and mirroring recovery with injected services. |
| `WorkspaceRenderTests.swift` | Offscreen native snapshots and layout checks of the quick panel, workspace and Settings support report controls, using a synthetic two-display desk. |
