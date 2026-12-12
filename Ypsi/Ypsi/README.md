# Ypsi/Ypsi

Primary macOS app source for the Xcode project target. This is the active development tree built with SwiftUI's `@main` / `MenuBarExtra` pattern, targeting macOS 26+.

## Architecture

The code follows an **MVVM + Protocol-Injection** pattern:

- **Models** — immutable value types (`DisplayInfo`, `DisplayMode`, `DisplayModeGroup`).
- **Protocols** — `DisplayInventoryProviding`, `DisplayModeProviding`, `DisplayModeSwitching`, `DisplayFavoriteStoring` — thin abstractions over CoreGraphics, swapped for stubs in tests.
- **Store / ViewModel** — `DisplayStore` and `ModePickerViewModel` are `@MainActor ObservableObject` classes that own state and drive the UI.
- **Views** — pure SwiftUI consuming stores via `@StateObject` / `@ObservedObject`.

## Files

| File | Purpose |
|------|---------|
| `YpsiApp.swift` | `@main` entry point — owns one `DisplayWorkspace` shared by the workspace window and menu panel. Suppresses hardware/controller startup during XCTest runs and cleans up on quit. |
| `ContentView.swift` | Workspace sidebar and shared appearance, display selection, recovery banners and app options. |
| `Twilight.jpg` | Original Great Lakes illustration shared with the website. |
| `AppConfiguration.swift` | Platform constants — `SupportedPlatform` enum, minimum macOS 26.0 version, and an `isSupported(_:on:)` helper used in tests and diagnostics. |
| `DisplayModels.swift` | `DisplayInfo` value type — display ID, name, resolution, refresh rate, color space, main/built-in flags, and computed description helpers. Defines the `DisplayInventoryProviding` protocol. |
| `DisplayInventoryProvider.swift` | `CoreGraphicsDisplayInventoryProvider` — enumerates online displays via `CGGetOnlineDisplayList`, reads `NSScreen` metadata, and returns sorted `[DisplayInfo]`. |
| `DisplayStore.swift` | `DisplayStore` (`ObservableObject`) — holds `@Published displays` and delegates refresh to an injected `DisplayInventoryProviding` provider. |
| `DisplayBrightnessService.swift` | Click-through software dimming and warmth overlays, reconciled on display changes and removed on reset/quit. |
| `Features/` | Feature modules; `DisplayWorkspace/` owns shared controllers, stable setups, layout, shortcuts and settings. |
| `DisplayMode.swift` | `DisplayMode` value type — wraps a `CGDisplayMode` with point/pixel sizes, refresh rate, HiDPI flag, backing scale, pixel encoding, and IO flags. Also declares `DisplayModeProviding`, `DisplayModeSwitching`, and `DisplayFavoriteStoring` protocols. |
| `DisplayModeService.swift` | Concrete implementations — `CoreGraphicsDisplayModeProvider` (fetches and sorts modes), `CoreGraphicsDisplayModeSwitcher` (applies a mode with rollback on failure), and `UserDefaultsDisplayFavoriteStore` (persists favorites and last-used mode per display in `UserDefaults`). |
| `ModePickerView.swift` | Resolution slider, current-mode favorite, refresh picker, favorite chips and searchable/HiDPI-filtered mode sheet. |
| `ModePickerViewModel.swift` | `ModePickerViewModel` — reads actual current mode, deduplicates/groups modes, preserves refresh, manages favorites and keeps the original rollback state until confirmation. |
| `PrivacyInfo.xcprivacy` | Declares app-local preferences, no tracking and no collected data. |
| `Ypsi.entitlements` | Minimal entitlements for the direct-download app; Hardened Runtime is enabled in Xcode settings. |
| [Assets.xcassets/](Assets.xcassets/README.md) | System accent, twilight app icons and original menu template. |
