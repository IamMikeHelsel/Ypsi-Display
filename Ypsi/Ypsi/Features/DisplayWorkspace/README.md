# DisplayWorkspace

Everyday display management shared by the menu-bar panel and workspace window.

| File | Purpose |
|---|---|
| `WorkspaceModels.swift` | Validated appearance, stable mode descriptors, preferences and versioned setups. |
| `PreviewRecoveryStore.swift` | Atomic, local pre-change records and verified restoration after an interruption. |
| `DisplayConfigurationService.swift` | Atomic CoreGraphics mode, origin and mirror transactions plus layout planning. |
| `DisplayWorkspace.swift` | App-lifetime mode and hardware controllers, profile preview/rollback, hotplug reconciliation, live identity checks before recovery and persistence. |
| `DesktopIntegration.swift` | Global brightness, favorite and setup shortcuts, login launch and on-screen identification. |
| `WorkspaceViews.swift` | Setup library, arrangement overview, diagnostics and Settings with installed build, release history and offline notices. |
| `VirtualDisplayDriver.m` | Runtime-checked CoreGraphics virtual display adapter with explicit handle lifetime. |
| `VirtualDisplayStore.swift` | Bounded HiDPI requests, live inventory checks and physical layout recovery. |
| `VirtualDisplayView.swift` | Temporary display creation, dimensions, mirroring and removal controls. |
| `QuickControls.swift` | Menu panel, direct setup and favorite access, and navigation to the workspace. |
