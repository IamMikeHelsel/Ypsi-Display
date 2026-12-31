# DisplayWorkspace

Everyday display management shared by the menu-bar panel and workspace window.

| File | Purpose |
|---|---|
| `WorkspaceModels.swift` | Validated appearance, appearance presets, setup move/status models, stable mode descriptors, preferences and versioned setups. |
| `PreviewRecoveryStore.swift` | Atomic, local pre-change records and verified restoration after an interruption. |
| `DisplayConfigurationService.swift` | Atomic CoreGraphics mode, origin and mirror transactions plus layout planning. |
| `DisplayWorkspace.swift` | App-lifetime mode and hardware controllers, appearance presets, setup reordering and cached status, redacted support report snapshots, profile preview/rollback, hotplug reconciliation, live identity checks before recovery and persistence. |
| `SupportReport.swift` | Redacted, deterministic diagnostic report snapshot, color-space allowlist sanitizer and POSIX formatter. |
| `DesktopIntegration.swift` | Global brightness, favorite and setup shortcuts, login launch and on-screen identification. |
| `WorkspaceViews.swift` | Setup library with reordering and cached status badges, arrangement overview, diagnostics and Settings with installed build, release history, offline notices and redacted support report export/preview. |
| `VirtualDisplayDriver.m` | Runtime-checked CoreGraphics virtual display adapter with explicit handle lifetime. |
| `VirtualDisplayStore.swift` | Bounded HiDPI requests, live inventory checks and physical layout recovery. |
| `VirtualDisplayView.swift` | Temporary display creation, dimensions, mirroring and removal controls. |
| `QuickControls.swift` | Menu panel, setup status indicators, direct setup and favorite access, and navigation to the workspace. |
