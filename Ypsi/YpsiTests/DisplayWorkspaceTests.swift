import CoreGraphics
import XCTest

@testable import Ypsi

@MainActor
final class DisplayWorkspaceTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var system: FakeDisplaySystem!
    private var appearance: FakeAppearanceService!
    private var workspace: DisplayWorkspace!
    private var hotkeys: FakeHotkeys!

    override func setUp() async throws {
        suite = "Ypsi.WorkspaceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        system = FakeDisplaySystem()
        appearance = FakeAppearanceService()
        hotkeys = FakeHotkeys()
        workspace = DisplayWorkspace(
            provider: system, modes: system, switcher: system,
            configurationService: system, appearanceService: appearance,
            preferenceStore: WorkspacePreferenceStore(defaults: defaults),
            favoritesStore: UserDefaultsDisplayFavoriteStore(
                defaults: defaults, identity: { "test-\($0)" }),
            hotkeys: hotkeys, enableIntegrations: false)
    }

    override func tearDown() async throws {
        workspace.shutdown()
        workspace = nil
        defaults.removePersistentDomain(forName: suite)
    }

    func test_LinkedAppearanceClampsValuesAndResetsAllScreens() {
        workspace.setLinked(true)
        workspace.setBrightness(-1, for: 41)
        XCTAssertEqual(workspace.appearance(for: 41).brightness, 0.15)
        XCTAssertEqual(workspace.appearance(for: 42).brightness, 0.15)
        workspace.setWarmth(0.6, for: 41)
        XCTAssertEqual(appearance.values[42]?.warmth, 0.6)
        workspace.setBrightness(.nan, for: 41)
        XCTAssertEqual(workspace.appearance(for: 42).brightness, 1)
        workspace.resetAppearance()
        XCTAssertTrue(appearance.values.isEmpty)
        XCTAssertEqual(workspace.appearance(for: 41), DisplayAppearance())
        XCTAssertEqual(
            workspace.preference(for: system.displays[0]).appearance, DisplayAppearance())
    }

    func test_ReusedRuntimeIDDoesNotKeepAnotherPanelsOverlay() {
        let previous = system.displays[0]
        workspace.setBrightness(0.4, for: 41)
        system.displays[0].persistentID = "replacement-panel"
        workspace.refresh()
        XCTAssertNil(workspace.controller(for: previous))
        XCTAssertNil(workspace.hardwareController(for: previous))
        XCTAssertEqual(workspace.appearance(for: 41).brightness, 1)
        XCTAssertEqual(appearance.values[41], DisplayAppearance())
    }

    func test_StaleControllerCannotStartAHiddenPreviewAfterSamePanelReconnects() throws {
        let previous = system.displays[0]
        let oldController = try XCTUnwrap(workspace.controller(for: previous))
        system.displays.removeFirst()
        workspace.refresh()
        system.displays.insert(previous, at: 0)
        workspace.refresh()
        XCTAssertFalse(oldController === workspace.controller(for: previous))
        oldController.applyFavorite(system.alternatives[41]!)
        XCTAssertFalse(oldController.showingConfirmation)
        XCTAssertTrue(system.modeWrites.isEmpty)
    }

    func test_MirrorClosesSecondaryOverlayAndExtendRestoresOnlyWhileConnected() {
        let frame = system.displays[1].bounds
        var windows: [FakeOverlay] = []
        let overlays = SoftwareBrightnessManager(
            visibleFrame: { id in
                self.system.displays.first { $0.id == id && $0.mirrorSourceID == 0 }?.bounds
            },
            makeOverlay: { _ in
                let window = FakeOverlay()
                windows.append(window)
                return window
            })
        let desired = DisplayAppearance(brightness: 0.4, warmth: 0.25)
        overlays.apply(desired, to: 42)
        XCTAssertEqual(windows.count, 1)
        system.displays[1].mirrorSourceID = 41
        overlays.reconcile(connectedIDs: [41, 42])
        XCTAssertEqual(windows.first?.closed, true)
        system.displays[1].mirrorSourceID = 0
        overlays.reconcile(connectedIDs: [41, 42])
        XCTAssertEqual(windows.count, 2)
        XCTAssertEqual(windows.last?.appearance, desired)
        XCTAssertEqual(windows.last?.frame, frame)
        overlays.reconcile(connectedIDs: [41])
        XCTAssertEqual(windows.last?.closed, true)
        overlays.reconcile(connectedIDs: [41, 42])
        XCTAssertEqual(windows.count, 2)
    }

    func test_ReusedRuntimeIDBeforeRefreshRejectsModeAndAppearanceWrites() throws {
        let oldDisplay = system.displays[0]
        let controller = try XCTUnwrap(workspace.controller(for: oldDisplay))
        system.displays[0].persistentID = "replacement-panel"
        controller.applyFavorite(system.alternatives[41]!)
        workspace.setBrightness(0.4, for: 41)
        workspace.setRestoreOnConnect(true, for: oldDisplay)
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertTrue(appearance.values.isEmpty)
        XCTAssertFalse(workspace.preference(for: oldDisplay).restoreOnConnect)
        XCTAssertNotNil(controller.errorMessage)
    }

    func test_ModeRollbackBeforeRefreshDoesNotWriteToReplacementPanel() throws {
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        controller.applyFavorite(system.alternatives[41]!)
        system.displays[0].persistentID = "replacement-panel"
        controller.advanceConfirmation(now: Date().addingTimeInterval(16))
        XCTAssertEqual(system.modeWrites.count, 1)
        XCTAssertFalse(controller.showingConfirmation)
        XCTAssertNotNil(controller.errorMessage)
    }

    func test_ModeKeepBeforeRefreshDoesNotPersistReplacementPanelMode() throws {
        let oldDisplay = system.displays[0]
        let controller = try XCTUnwrap(workspace.controller(for: oldDisplay))
        controller.applyFavorite(system.alternatives[41]!)
        system.displays[0].persistentID = "replacement-panel"
        controller.confirmModeChange()
        XCTAssertNil(workspace.preference(for: oldDisplay).preferredMode)
        XCTAssertFalse(controller.showingConfirmation)
    }

    func test_SetupRollbackBeforeRefreshOnlyWritesToMatchingPanels() {
        workspace.saveSetup(named: "Desk")
        workspace.applySetup(workspace.setups[0])
        system.displays[0].persistentID = "replacement-panel"
        workspace.revertConfiguration()
        XCTAssertNil(workspace.previewName)
        XCTAssertEqual(system.configurations.count, 2)
        XCTAssertEqual(system.configurations.last?.map(\.displayID), [42])
    }

    func test_ReplacementDuringTransactionNeverReceivesSetupOverlay() {
        workspace.setBrightness(0.25, for: 41)
        workspace.saveSetup(named: "Dim")
        workspace.resetAppearance()
        appearance.applied.removeAll()
        system.replaceOnNextConfiguration = true
        workspace.applySetup(workspace.setups[0])
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertEqual(workspace.displays[0].persistentID, "replacement")
        XCTAssertFalse(appearance.applied.contains { $0.0 == 41 && $0.1.brightness < 1 })
        XCTAssertEqual(system.configurations.last?.map(\.displayID), [42])
    }

    func test_ModeKeepPersistsLiveModeAfterAnotherUtilityChangesIt() throws {
        let display = system.displays[0]
        let controller = try XCTUnwrap(workspace.controller(for: display))
        controller.applyFavorite(system.alternatives[41]!)
        system.setCurrent(system.originals[41]!)
        controller.confirmModeChange()
        XCTAssertEqual(controller.currentMode?.id, system.originals[41]?.id)
        XCTAssertEqual(
            workspace.preference(for: display).preferredMode,
            SavedDisplayMode(system.originals[41]!))
    }

    func test_ModeKeepWithoutReadbackLeavesRecoveryAvailable() throws {
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        controller.applyFavorite(system.alternatives[41]!)
        system.current[41] = nil
        controller.confirmModeChange()
        XCTAssertTrue(controller.showingConfirmation)
        XCTAssertNotNil(controller.errorMessage)
        XCTAssertNil(workspace.preference(for: system.displays[0]).preferredMode)
        controller.revertModeChange()
        XCTAssertEqual(system.current[41]?.id, system.originals[41]?.id)
    }

    func test_KeepPersistsObservedModeAfterSystemAdjustment() {
        workspace.saveSetup(named: "Desk")
        workspace.applySetup(workspace.setups[0])
        system.setCurrent(system.alternatives[41]!)
        workspace.confirmConfiguration()
        XCTAssertEqual(
            workspace.preference(for: system.displays[0]).preferredMode,
            SavedDisplayMode(system.alternatives[41]!))
    }

    func test_TimeoutRestoresBothModesAndAppearance() {
        system.setCurrent(system.alternatives[41]!)
        workspace.refresh()
        workspace.setBrightness(0.4, for: 41)
        workspace.saveSetup(named: "Focus")
        let setup = workspace.setups[0]
        system.setCurrent(system.originals[41]!)
        workspace.refresh()
        workspace.setBrightness(0.9, for: 41)
        workspace.applySetup(setup)
        XCTAssertEqual(system.current[41]?.pointSize.width, 2560)
        XCTAssertEqual(workspace.appearance(for: 41).brightness, 0.4)
        XCTAssertNotNil(workspace.previewName)
        workspace.advancePreview(now: Date().addingTimeInterval(16))
        XCTAssertEqual(system.current[41]?.pointSize.width, 1920)
        XCTAssertEqual(workspace.appearance(for: 41).brightness, 0.9)
        XCTAssertNil(workspace.previewName)
        XCTAssertEqual(system.configurations.count, 2)
    }

    func test_KeepPersistsConfirmedSetupAndStopsTimeout() {
        workspace.saveSetup(named: "Desk")
        workspace.setBrightness(0.5, for: 41)
        workspace.applySetup(workspace.setups[0])
        workspace.confirmConfiguration()
        workspace.advancePreview(now: Date().addingTimeInterval(30))
        XCTAssertNil(workspace.previewName)
        XCTAssertEqual(system.configurations.count, 1)
        let saved = WorkspacePreferenceStore(defaults: defaults).load()
        XCTAssertEqual(saved.displays["panel-a"]?.appearance.brightness, 1)
        XCTAssertNotNil(saved.displays["panel-a"]?.preferredMode)
    }

    func test_MissingDisplayRejectsSetupBeforeAnyConfigurationWrite() {
        workspace.saveSetup(named: "Both")
        let setup = workspace.setups[0]
        system.displays.removeLast()
        workspace.refresh()
        workspace.applySetup(setup)
        XCTAssertTrue(system.configurations.isEmpty)
        XCTAssertTrue(workspace.errorMessage?.contains("Connect") == true)
        XCTAssertNil(workspace.previewName)
    }

    func test_MissingModeRejectsSetupBeforeAnyConfigurationWrite() {
        workspace.saveSetup(named: "Both")
        system.available[42] = []
        workspace.applySetup(workspace.setups[0])
        XCTAssertTrue(system.configurations.isEmpty)
        XCTAssertTrue(workspace.errorMessage?.contains("unavailable") == true)
    }

    func test_BackendFailureDoesNotChangeAppearanceOrStartPreview() {
        workspace.saveSetup(named: "Desk")
        workspace.setBrightness(0.5, for: 41)
        system.failure = WorkspaceError.configurationFailed(.failure)
        workspace.applySetup(workspace.setups[0])
        XCTAssertEqual(workspace.appearance(for: 41).brightness, 0.5)
        XCTAssertNil(workspace.previewName)
        XCTAssertNotNil(workspace.errorMessage)
    }

    func test_FailedSetupRollbackCanBeRetried() {
        workspace.saveSetup(named: "Desk")
        workspace.applySetup(workspace.setups[0])
        system.failure = WorkspaceError.configurationFailed(.failure)
        workspace.revertConfiguration()
        XCTAssertNotNil(workspace.previewName)
        XCTAssertEqual(workspace.secondsRemaining, 0)
        XCTAssertTrue(workspace.errorMessage?.contains("restore") == true)
        system.failure = nil
        workspace.revertConfiguration()
        XCTAssertNil(workspace.previewName)
    }

    func test_QuitRequiresObservedLayoutRollbackAndRetryRefreshesInventory() {
        workspace.makeMain(42)
        XCTAssertNotEqual(system.displays[0].bounds.origin, .zero)
        system.ignoreWrites = true
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertNotNil(workspace.previewName)
        XCTAssertTrue(workspace.errorMessage?.contains("restore") == true)
        system.ignoreWrites = false
        workspace.revertConfiguration()
        XCTAssertEqual(workspace.displays[0].bounds.origin, .zero)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(workspace.prepareForTermination())
    }

    func test_QuitCancelsIfModeRollbackIsIgnoredAndRetriesOriginal() throws {
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        controller.applyFavorite(system.alternatives[41]!)
        system.ignoreWrites = true
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertTrue(controller.showingConfirmation)
        XCTAssertEqual(controller.currentMode?.id, system.alternatives[41]?.id)
        XCTAssertEqual(workspace.errorMessage, controller.errorMessage)
        system.ignoreWrites = false
        XCTAssertTrue(workspace.prepareForTermination())
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertEqual(system.current[41]?.id, system.originals[41]?.id)
        XCTAssertNil(workspace.preference(for: system.displays[0]).preferredMode)
    }

    func test_ResetDuringFailedRecoveryStaysResetAfterRetry() {
        workspace.setBrightness(0.4, for: 41)
        workspace.makeMain(42)
        system.failure = WorkspaceError.configurationFailed(.failure)
        workspace.resetAppearance()
        XCTAssertTrue(workspace.hasPendingChange)
        XCTAssertTrue(appearance.values.isEmpty)
        system.failure = nil
        workspace.revertConfiguration()
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertEqual(workspace.appearance(for: 41), DisplayAppearance())
    }

    func test_FailedHotplugRecoveryCannotKeepReplacementAsOldPanel() {
        let original = system.displays[0]
        workspace.makeMain(42)
        system.failure = WorkspaceError.configurationFailed(.failure)
        system.displays[0].persistentID = "replacement"
        workspace.refresh()
        workspace.confirmConfiguration()
        XCTAssertTrue(workspace.hasPendingChange)
        XCTAssertNil(workspace.preference(for: original).preferredMode)
        XCTAssertNil(workspace.preference(for: system.displays[0]).preferredMode)
        system.failure = nil
        workspace.revertConfiguration()
        XCTAssertEqual(system.configurations.last?.map(\.displayID), [42])
    }

    func test_EmptyInventoryDuringRecoveryKeepsOriginalForRetry() {
        let original = system.displays
        workspace.makeMain(42)
        system.displays = []
        workspace.refresh()
        XCTAssertTrue(workspace.hasPendingChange)
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertEqual(system.configurations.count, 1)
        system.displays = original
        workspace.revertConfiguration()
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertEqual(system.configurations.count, 2)
    }

    func test_ModeAndSetupPreviewsCannotOverlap() throws {
        workspace.saveSetup(named: "Desk")
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        controller.applyFavorite(system.alternatives[41]!)
        workspace.applySetup(workspace.setups[0])
        XCTAssertTrue(system.configurations.isEmpty)
        XCTAssertNotNil(workspace.errorMessage)
        controller.revertModeChange()
        workspace.applySetup(workspace.setups[0])
        let modeWrites = system.modeWrites.count
        controller.applyFavorite(system.alternatives[41]!)
        XCTAssertEqual(system.modeWrites.count, modeWrites)
    }

    func test_SetupSurvivesRuntimeDisplayIDChange() {
        workspace.saveSetup(named: "Desk")
        let setup = workspace.setups[0]
        system.replaceFirstDisplayID(with: 101)
        workspace.refresh()
        workspace.applySetup(setup)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(Set(system.configurations.last?.map(\.displayID) ?? []), [101, 42])
    }

    func test_DisconnectDuringPreviewRestoresRemainingScreenOnly() {
        workspace.saveSetup(named: "Desk")
        workspace.applySetup(workspace.setups[0])
        system.displays.removeLast()
        workspace.refresh()
        XCTAssertNil(workspace.previewName)
        XCTAssertEqual(system.configurations.last?.map(\.displayID), [41])
        XCTAssertEqual(appearance.connected, [41])
    }

    func test_MirroredModePreviewRestoresBothEndpointsOnTimeout() throws {
        workspace.mirror(42, source: 41)
        workspace.confirmConfiguration()
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        controller.applyFavorite(system.alternatives[41]!)
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertFalse(controller.showingConfirmation)
        XCTAssertNotNil(workspace.previewName)
        XCTAssertEqual(system.current[41]?.id, system.alternatives[41]?.id)
        // Quartz may also adjust the mirrored panel as a side effect.
        system.setCurrent(system.alternatives[42]!)
        workspace.advancePreview(now: Date().addingTimeInterval(16))
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertEqual(system.current[41]?.id, system.originals[41]?.id)
        XCTAssertEqual(system.current[42]?.id, system.originals[42]?.id)
        XCTAssertEqual(system.displays[1].mirrorSourceID, 41)
    }

    func test_DetachingMirrorRestoresSourceAndIgnoresInertOriginOnlyOnMirror() throws {
        workspace.mirror(42, source: 41)
        workspace.confirmConfiguration()
        workspace.mirror(42, source: nil)
        XCTAssertEqual(system.displays[1].mirrorSourceID, 0)
        workspace.revertConfiguration()
        XCTAssertFalse(workspace.hasPendingChange)
        let restored = try XCTUnwrap(system.configurations.last?.last)
        var sink = system.displays[1]
        sink.bounds.origin = .zero
        XCTAssertTrue(restored.matches(sink, mode: system.current[42]))
        sink.mirrorSourceID = 0
        XCTAssertFalse(restored.matches(sink, mode: system.current[42]))
        sink.mirrorSourceID = 41
        XCTAssertFalse(restored.matches(sink, mode: system.alternatives[42]))
    }

    func test_ReconnectingMirrorCannotAutomaticallyReconfigureItsPeer() throws {
        let panel = system.displays[1]
        workspace.setRestoreOnConnect(true, for: panel)
        system.displays.removeLast()
        workspace.refresh()
        system.displays.append(panel)
        system.displays[1].mirrorSourceID = 41
        system.setCurrent(system.alternatives[42]!)
        workspace.refresh()
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertTrue(system.configurations.isEmpty)
        XCTAssertEqual(system.current[42]?.id, system.alternatives[42]?.id)
        XCTAssertNotNil(workspace.controller(for: panel)?.errorMessage)
    }

    func test_StaleModeSelectionCannotUseRawModeAfterInventoryChange() throws {
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        system.available[41] = [system.originals[41]!]
        controller.applyFavorite(system.alternatives[41]!)
        XCTAssertNotNil(controller.errorMessage)
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertFalse(workspace.hasPendingChange)
    }

    func test_ImportRoundTripDoesNotApplyAndMergesByIdentity() throws {
        workspace.saveSetup(named: "Desk")
        let data = try workspace.exportSetups()
        let decoded = try SetupBackup.decode(data)
        XCTAssertEqual(decoded.setups, workspace.setups)
        workspace.importSetups(data)
        XCTAssertEqual(workspace.setups.count, 1)
        XCTAssertTrue(system.configurations.isEmpty)
    }

    func test_RenamePreservesSnapshotAndUpdatePreservesIdentityAndOrder() throws {
        workspace.saveSetup(named: "Desk")
        workspace.saveSetup(named: "Presentation")
        let before = workspace.setups
        workspace.setWarmth(0.47, for: 41)
        system.setCurrent(system.alternatives[41]!)
        workspace.renameSetup(before[0], to: " Work ")
        let renamed = workspace.setups[0]
        XCTAssertEqual(renamed.name, "Work")
        XCTAssertEqual(renamed.displays, before[0].displays)
        workspace.updateSetup(renamed)
        let edited = workspace.setups
        XCTAssertEqual(edited.map(\.id), before.map(\.id))
        XCTAssertEqual(edited[1], before[1])
        XCTAssertEqual(edited[0].name, "Work")
        XCTAssertEqual(edited[0].displays[0].mode, SavedDisplayMode(system.alternatives[41]!))
        XCTAssertEqual(edited[0].displays[0].appearance.warmth, 0.47)
        XCTAssertEqual(try SetupBackup.decode(workspace.exportSetups()).setups, edited)
        XCTAssertEqual(WorkspacePreferenceStore(defaults: defaults).load().setups, edited)
        XCTAssertTrue(system.configurations.isEmpty)
    }

    func test_SetupEditingRejectsInvalidNamesStaleConfirmationAndPendingCapture() {
        workspace.saveSetup(named: "Desk")
        let original = workspace.setups[0]
        for invalid in [" ", "Two\nlines", String(repeating: "A", count: 81)] {
            workspace.renameSetup(original, to: invalid)
            XCTAssertNotNil(workspace.errorMessage)
            XCTAssertEqual(workspace.setups[0], original)
        }
        workspace.renameSetup(original, to: "Updated")
        let renamed = workspace.setups[0]
        workspace.updateSetup(original)
        XCTAssertNotNil(workspace.errorMessage)
        workspace.removeSetup(original)
        XCTAssertEqual(workspace.setups, [renamed])
        workspace.makeMain(42)
        workspace.updateSetup(renamed)
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertEqual(workspace.setups, [renamed])
        workspace.revertConfiguration()
        system.current[42] = nil
        workspace.updateSetup(renamed)
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertEqual(workspace.setups, [renamed])
    }

    func test_LegacyBrightnessOptInNeverEnablesPreviewShortcuts() throws {
        let data = Data(
            #"{"displays":{},"setups":[],"linkAppearance":false,"shortcutsEnabled":true}"#.utf8)
        let legacy = try JSONDecoder().decode(WorkspacePreferences.self, from: data)
        XCTAssertTrue(legacy.shortcutsEnabled)
        XCTAssertFalse(legacy.previewShortcutsEnabled)
        XCTAssertTrue(hotkeys.actions.isEmpty)
        workspace.setShortcutsEnabled(true)
        XCTAssertEqual(hotkeys.actions, DisplayHotkeys.Action.brightness)
        workspace.saveSetup(named: "Desk")
        XCTAssertEqual(hotkeys.actions, DisplayHotkeys.Action.brightness)
        XCTAssertNil(workspace.setupShortcut(for: workspace.setups[0]))
        hotkeys.fire(.decrease, on: 42)
        XCTAssertEqual(workspace.appearance(for: 42).brightness, 0.95)
        XCTAssertTrue(system.configurations.isEmpty)
    }

    func test_PreviewShortcutsRegisterOnlyOccupiedSlotsAndFollowLibraryOrder() {
        workspace.setPreviewShortcutsEnabled(true)
        XCTAssertEqual(hotkeys.actions, [.previousFavorite, .nextFavorite])
        for name in ["Work", "Read", "Design", "Evening"] { workspace.saveSetup(named: name) }
        XCTAssertEqual(
            hotkeys.actions,
            [.previousFavorite, .nextFavorite, .firstSetup, .secondSetup, .thirdSetup])
        XCTAssertEqual(workspace.setupShortcut(for: workspace.setups[0]), "⌃⌥⌘ 1")
        XCTAssertNil(workspace.setupShortcut(for: workspace.setups[3]))
        XCTAssertTrue(WorkspacePreferenceStore(defaults: defaults).load().previewShortcutsEnabled)
        var opened = 0
        workspace.onShortcutPreview = { opened += 1 }
        workspace.removeSetup(workspace.setups[0])
        hotkeys.fire(.firstSetup)
        XCTAssertEqual(workspace.previewName, "Read")
        XCTAssertEqual(opened, 1)
        hotkeys.fire(.secondSetup)
        XCTAssertEqual(system.configurations.count, 1)
        XCTAssertEqual(workspace.previewName, "Read")
        workspace.advancePreview(now: Date().addingTimeInterval(16))
        XCTAssertFalse(workspace.hasPendingChange)
        workspace.removeSetup(workspace.setups[0])
        XCTAssertFalse(hotkeys.actions.contains(.thirdSetup))
        workspace.setPreviewShortcutsEnabled(false)
        XCTAssertTrue(hotkeys.actions.isEmpty)
        XCTAssertFalse(WorkspacePreferenceStore(defaults: defaults).load().previewShortcutsEnabled)
    }

    func test_FavoriteShortcutCyclesPointerDisplayWithOriginalRollback() throws {
        workspace.setPreviewShortcutsEnabled(true)
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[1]))
        controller.toggleFavorite(mode: system.originals[42]!)
        controller.toggleFavorite(mode: system.alternatives[42]!)
        var opened = 0
        workspace.onShortcutPreview = { opened += 1 }
        hotkeys.fire(.nextFavorite, on: 42)
        XCTAssertEqual(workspace.selectedDisplayID, 42)
        XCTAssertTrue(controller.showingConfirmation)
        XCTAssertEqual(system.modeWrites.last?.id, system.alternatives[42]?.id)
        hotkeys.fire(.previousFavorite, on: 42)
        XCTAssertEqual(system.modeWrites.last?.id, system.originals[42]?.id)
        hotkeys.fire(.previousFavorite, on: 42)
        XCTAssertEqual(system.modeWrites.last?.id, system.alternatives[42]?.id)
        XCTAssertEqual(opened, 3)
        controller.advanceConfirmation(now: Date().addingTimeInterval(16))
        XCTAssertEqual(system.modeWrites.map(\.displayID), [42, 42, 42, 42])
        XCTAssertEqual(system.current[42]?.id, system.originals[42]?.id)
        XCTAssertNil(workspace.preference(for: system.displays[1]).preferredMode)
    }

    func test_PreviewShortcutFailureSurfacesErrorWithoutWrites() {
        workspace.saveSetup(named: "Desk")
        workspace.setPreviewShortcutsEnabled(true)
        var opened = 0
        workspace.onShortcutPreview = { opened += 1 }
        hotkeys.fire(.nextFavorite, on: 42)
        XCTAssertNotNil(workspace.errorMessage)
        system.displays.removeLast()
        workspace.refresh()
        hotkeys.fire(.firstSetup)
        XCTAssertEqual(opened, 2)
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertTrue(system.configurations.isEmpty)
    }

    func test_RegistrationFailureDisablesOnlyConflictingGroupAndNamesChord() {
        workspace.setShortcutsEnabled(true)
        workspace.setPreviewShortcutsEnabled(true)
        hotkeys.conflict = .firstSetup
        workspace.saveSetup(named: "Desk")
        XCTAssertTrue(workspace.preferences.shortcutsEnabled)
        XCTAssertFalse(workspace.preferences.previewShortcutsEnabled)
        XCTAssertTrue(workspace.shortcutError?.contains("⌃⌥⌘ 1") == true)
        XCTAssertEqual(hotkeys.actions, DisplayHotkeys.Action.brightness)
        XCTAssertFalse(WorkspacePreferenceStore(defaults: defaults).load().previewShortcutsEnabled)
        hotkeys.conflict = .increase
        workspace.setPreviewShortcutsEnabled(true)
        XCTAssertFalse(workspace.preferences.shortcutsEnabled)
        XCTAssertTrue(workspace.preferences.previewShortcutsEnabled)
        XCTAssertEqual(hotkeys.actions, [.previousFavorite, .nextFavorite, .firstSetup])
        XCTAssertTrue(workspace.shortcutError?.contains("⌃⌥⌘ ↑") == true)
        workspace.shutdown()
        XCTAssertTrue(hotkeys.actions.isEmpty)
    }

    func test_InvalidImportIsAtomic() throws {
        workspace.saveSetup(named: "Desk")
        let before = workspace.setups
        var backup = SetupBackup(setups: before)
        backup.setups.append(before[0])
        workspace.importSetups(try backup.encoded())
        XCTAssertEqual(workspace.setups, before)
        XCTAssertNotNil(workspace.errorMessage)
        backup = SetupBackup(version: 99, setups: before)
        workspace.importSetups(try backup.encoded())
        XCTAssertTrue(workspace.errorMessage?.contains("different version") == true)
        workspace.importSetups(Data(repeating: 0, count: 1_048_577))
        XCTAssertTrue(workspace.errorMessage?.contains("1 MB") == true)
    }

    func test_CombinedImportMustRemainExportableAndSurviveReload() throws {
        let mode = SavedDisplayMode(system.originals[41]!)
        let entries = (0..<32).map { index in
            SavedDisplaySetting(
                identity: "fixture-\(index)", name: String(repeating: "界", count: 170),
                mode: mode, appearance: DisplayAppearance(), x: Double(index * 1920), y: 0,
                mirrorSource: nil)
        }
        func backup() -> SetupBackup {
            SetupBackup(
                setups: (0..<23).map { DisplaySetup(name: "Setup \($0)", displays: entries) })
        }
        let first = backup()
        workspace.importSetups(try first.encoded())
        XCTAssertEqual(workspace.setups, first.setups)
        workspace.importSetups(try backup().encoded())
        XCTAssertTrue(workspace.errorMessage?.contains("1 MB") == true)
        XCTAssertEqual(try SetupBackup.decode(workspace.exportSetups()).setups, first.setups)
        XCTAssertEqual(WorkspacePreferenceStore(defaults: defaults).load().setups, first.setups)
    }

    func test_BadDesktopCoordinatesAndSessionIdentitiesCannotReachBackend() {
        workspace.saveSetup(named: "Desk")
        let original = workspace.setups[0].displays[0]
        for (identity, x) in [("panel-b", 0.0), ("panel-b", 0.3), ("session-42", 1920.0)] {
            let duplicate = SavedDisplaySetting(
                identity: identity, name: "Bad", mode: original.mode,
                appearance: original.appearance, x: x, y: 0, mirrorSource: nil)
            let setup = DisplaySetup(name: "Bad layout", displays: [original, duplicate])
            XCTAssertThrowsError(try setup.validate())
            workspace.applySetup(setup)
            XCTAssertTrue(system.configurations.isEmpty)
        }
    }

    func test_BackupRejectsOutOfRangeAppearanceAndMirrorCycle() throws {
        workspace.saveSetup(named: "Desk")
        let entries = workspace.setups[0].displays
        let invalid = SavedDisplaySetting(
            identity: entries[0].identity, name: "Bad",
            mode: entries[0].mode, appearance: DisplayAppearance(brightness: -1), x: 0, y: 0,
            mirrorSource: nil)
        XCTAssertThrowsError(try DisplaySetup(name: "Bad", displays: [invalid]).validate())
        let loop = entries.map { item in
            SavedDisplaySetting(
                identity: item.identity, name: item.name, mode: item.mode,
                appearance: item.appearance, x: item.x, y: item.y,
                mirrorSource: entries.first(where: { $0.identity != item.identity })!.identity)
        }
        XCTAssertThrowsError(try DisplaySetup(name: "Loop", displays: loop).validate())
    }

    func test_ReconnectRestorationRequiresOptIn() {
        let first = system.displays[0]
        workspace.setBrightness(0.6, for: first.id)
        system.displays.removeFirst()
        workspace.refresh()
        system.displays.insert(first, at: 0)
        workspace.refresh()
        XCTAssertEqual(workspace.appearance(for: first.id).brightness, 1)
        workspace.setBrightness(0.7, for: first.id)
        workspace.setRestoreOnConnect(true, for: first)
        system.displays.removeFirst()
        workspace.refresh()
        system.displays.insert(first, at: 0)
        workspace.refresh()
        XCTAssertEqual(workspace.appearance(for: first.id).brightness, 0.7)
    }

    func test_DuplicateAndTemporaryIdentitiesCannotRestoreOrOfferHardware() {
        let original = system.displays[0]
        workspace.setBrightness(0.4, for: 41)
        workspace.setRestoreOnConnect(true, for: original)
        system.displays[1].persistentID = original.persistentID
        system.setCurrent(system.alternatives[42]!)
        workspace.refresh()
        XCTAssertNil(workspace.hardwareController(for: original))
        XCTAssertNil(workspace.hardwareController(for: system.displays[1]))
        XCTAssertFalse(workspace.canRestore(original))
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertEqual(workspace.appearance(for: 42), DisplayAppearance())
        workspace.saveSetup(named: "Ambiguous")
        XCTAssertTrue(workspace.setups.isEmpty)

        system.displays[1].persistentID = ""
        workspace.refresh()
        XCTAssertNotNil(workspace.hardwareController(for: original))
        let unknown = system.displays[1]
        workspace.setRestoreOnConnect(true, for: unknown)
        XCTAssertFalse(workspace.preference(for: unknown).restoreOnConnect)
        XCTAssertNil(workspace.hardwareController(for: unknown))
    }

    func test_ReconnectCannotRecordUnreadableModeOrClaimAnIgnoredRestore() throws {
        let screen = system.displays[0]
        system.current[41] = nil
        workspace.setRestoreOnConnect(true, for: screen)
        XCTAssertFalse(workspace.preference(for: screen).restoreOnConnect)
        system.setCurrent(system.originals[41]!)
        workspace.setRestoreOnConnect(true, for: screen)
        system.displays.removeFirst()
        workspace.refresh()
        system.displays.insert(screen, at: 0)
        system.setCurrent(system.alternatives[41]!)
        system.ignoreWrites = true
        workspace.refresh()
        let controller = try XCTUnwrap(workspace.controller(for: screen))
        XCTAssertEqual(controller.currentMode?.id, system.alternatives[41]?.id)
        XCTAssertNotNil(controller.errorMessage)
        XCTAssertFalse(workspace.hasPendingChange)
    }

    func test_ExtendingMirrorAvoidsThirdScreenAndPreservesMain() throws {
        var layout = system.displays.map {
            DisplayConfiguration(
                displayID: $0.id, mode: system.current[$0.id]!, origin: $0.bounds.origin)
        }
        let mode = DisplayMode(
            displayID: 43, pointSize: CGSize(width: 1280, height: 720),
            pixelSize: CGSize(width: 2560, height: 1440), refreshRate: 60, isHiDPI: true)
        layout.append(
            DisplayConfiguration(displayID: 43, mode: mode, origin: .zero, mirrorSourceID: 41))
        DisplayLayout.extend(2, in: &layout)
        try DisplayLayout.validate(layout)
        XCTAssertEqual(layout[2].origin.x, 3840)
        XCTAssertEqual(layout[0].origin, .zero)
    }

    func test_RelativePlacementKeepsMainAtOrigin() throws {
        let original = system.displays.map {
            DisplayConfiguration(
                displayID: $0.id, mode: system.current[$0.id]!, origin: $0.bounds.origin)
        }
        let left = try DisplayLayout.placing(42, relativeTo: 41, at: .left, in: original)
        XCTAssertEqual(left[0].origin, .zero)
        XCTAssertEqual(left[1].origin.x, -1920)
        let mainMoved = try DisplayLayout.placing(41, relativeTo: 42, at: .above, in: original)
        XCTAssertEqual(mainMoved[0].origin, .zero)
        XCTAssertEqual(mainMoved[1].origin.y, 1080)
        let swapped = try DisplayLayout.makingMain(42, in: original)
        XCTAssertEqual(swapped[1].origin, .zero)
        XCTAssertEqual(swapped[0].origin.x, -1920)
    }

    func test_LayoutRejectsMissingMirrorTargetAndNonFiniteOrigin() throws {
        var layout = [
            DisplayConfiguration(
                displayID: 41, mode: system.current[41]!, origin: .zero, mirrorSourceID: 999)
        ]
        XCTAssertThrowsError(try DisplayLayout.validate(layout))
        layout[0].mirrorSourceID = 0
        layout[0].origin.x = .infinity
        XCTAssertThrowsError(try DisplayLayout.validate(layout))
    }
}

@MainActor
private final class FakeHotkeys: DisplayHotkeyRegistering {
    typealias Action = DisplayHotkeys.Action
    private var handler: ((Action, CGDirectDisplayID?) -> Void)?
    var actions: [Action] = []
    var conflict: Action?
    func start(action: @escaping (Action, CGDirectDisplayID?) -> Void) throws {
        handler = action
    }
    func register(_ actions: [Action]) throws {
        if let conflict, actions.contains(conflict) {
            throw DisplayHotkeys.HotkeyError.conflict(conflict)
        }
        self.actions += actions
    }
    func stop() {
        actions = []
        handler = nil
    }
    func fire(_ action: Action, on displayID: CGDirectDisplayID? = nil) {
        XCTAssertTrue(actions.contains(action))
        handler?(action, displayID)
    }
}

@MainActor
private final class FakeOverlay: DisplayOverlay {
    var appearance: DisplayAppearance?
    var frame: CGRect?
    var closed = false
    func update(_ appearance: DisplayAppearance, frame: CGRect) {
        self.appearance = appearance
        self.frame = frame
    }
    func close() { closed = true }
}

@MainActor
private final class FakeAppearanceService: DisplayAppearanceManaging {
    var values: [CGDirectDisplayID: DisplayAppearance] = [:]
    var applied: [(CGDirectDisplayID, DisplayAppearance)] = []
    var connected = Set<CGDirectDisplayID>()
    func apply(_ appearance: DisplayAppearance, to displayID: CGDirectDisplayID) {
        applied.append((displayID, appearance))
        values[displayID] = appearance
    }
    func reconcile(connectedIDs: Set<CGDirectDisplayID>) {
        connected = connectedIDs
        values = values.filter { connectedIDs.contains($0.key) }
    }
    func reset() { values.removeAll() }
}

@MainActor
private final class FakeDisplaySystem: DisplayInventoryProviding, DisplayModeProviding,
    DisplayModeSwitching, DisplayConfigurationApplying
{
    var displays: [DisplayInfo] = []
    var current: [CGDirectDisplayID: DisplayMode] = [:]
    var available: [CGDirectDisplayID: [DisplayMode]] = [:]
    var originals: [CGDirectDisplayID: DisplayMode] = [:]
    var alternatives: [CGDirectDisplayID: DisplayMode] = [:]
    var configurations: [[DisplayConfiguration]] = []
    var modeWrites: [DisplayMode] = []
    var failure: Error?
    var ignoreWrites = false
    var replaceOnNextConfiguration = false

    init() {
        for (index, id) in [CGDirectDisplayID(41), 42].enumerated() {
            let mode = Self.mode(id, width: 1920)
            originals[id] = mode
            alternatives[id] = Self.mode(id, width: 2560)
            current[id] = mode
            available[id] = [mode, alternatives[id]!]
            displays.append(
                DisplayInfo(
                    displayID: id, name: "Panel \(index + 1)",
                    resolution: mode.pixelSize, currentPointSize: mode.pointSize, refreshRate: 60,
                    colorSpaceName: "sRGB", isMainDisplay: index == 0, isBuiltIn: false,
                    brightness: 1,
                    persistentID: index == 0 ? "panel-a" : "panel-b",
                    bounds: CGRect(x: index * 1920, y: 0, width: 1920, height: 1080)))
        }
    }

    func fetchDisplays() -> [DisplayInfo] { displays }
    func fetchModes(for displayID: CGDirectDisplayID) -> [DisplayMode] {
        available[displayID] ?? []
    }
    func currentMode(for displayID: CGDirectDisplayID) -> DisplayMode? { current[displayID] }
    func apply(mode: DisplayMode) throws {
        if let failure { throw failure }
        modeWrites.append(mode)
        if !ignoreWrites { setCurrent(mode) }
    }
    func apply(_ configuration: [DisplayConfiguration]) throws {
        if let failure { throw failure }
        configurations.append(configuration)
        guard !ignoreWrites else { return }
        for item in configuration {
            setCurrent(item.mode)
            if let index = displays.firstIndex(where: { $0.id == item.displayID }) {
                displays[index].bounds.origin = item.origin
                displays[index].mirrorSourceID = item.mirrorSourceID
            }
        }
        if replaceOnNextConfiguration {
            replaceOnNextConfiguration = false
            displays[0].persistentID = "replacement"
        }
    }
    func setCurrent(_ mode: DisplayMode) { current[mode.displayID] = mode }
    func replaceFirstDisplayID(with id: CGDirectDisplayID) {
        let old = displays[0]
        let mode = Self.mode(id, width: Int(old.currentPointSize.width))
        current[id] = mode
        available[id] = [mode, Self.mode(id, width: 2560)]
        displays[0] = DisplayInfo(
            displayID: id, name: old.name, resolution: old.resolution,
            currentPointSize: old.currentPointSize, refreshRate: old.refreshRate,
            colorSpaceName: old.colorSpaceName,
            isMainDisplay: old.isMainDisplay, isBuiltIn: old.isBuiltIn, brightness: 1,
            persistentID: old.persistentID, bounds: old.bounds)
    }
    private static func mode(_ id: CGDirectDisplayID, width: Int) -> DisplayMode {
        DisplayMode(
            displayID: id, pointSize: CGSize(width: width, height: width * 9 / 16),
            pixelSize: CGSize(width: width * 2, height: width * 9 / 8), refreshRate: 60,
            isHiDPI: true)
    }
}
