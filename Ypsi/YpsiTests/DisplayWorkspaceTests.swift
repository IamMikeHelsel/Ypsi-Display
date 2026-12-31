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

    private func temporaryRecoveryFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Ypsi-Recovery-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("preview.json")
    }

    /// Drop the previous workspace without invoking normal quit recovery.
    private func relaunch(using file: URL) {
        workspace = nil
        workspace = DisplayWorkspace(
            provider: system, modes: system, switcher: system, configurationService: system,
            appearanceService: appearance,
            preferenceStore: WorkspacePreferenceStore(defaults: defaults),
            favoritesStore: UserDefaultsDisplayFavoriteStore(
                defaults: defaults, identity: { "test-\($0)" }),
            virtualDriver: nil, recoveryStore: PreviewRecoveryStore(file: file),
            enableIntegrations: false)
    }

    func test_InterruptedModeWaitsForUserAndRestoresByStableIdentityBeforeReconnect() throws {
        let file = try temporaryRecoveryFile()
        relaunch(using: file)
        let panel = system.displays[0]
        workspace.setRestoreOnConnect(true, for: panel)
        try XCTUnwrap(workspace.controller(for: panel)).applyFavorite(system.alternatives[41]!)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(workspace.hasInterruptedPreview)
        system.modeWrites.removeAll()
        system.replaceFirstDisplayID(with: 101)
        system.setCurrent(try XCTUnwrap(system.available[101]?.last))
        relaunch(using: file)
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertTrue(system.configurations.isEmpty)
        XCTAssertEqual(system.current[101]?.pointSize.width, 2560)
        workspace.restoreInterruptedPreview()
        XCTAssertEqual(system.modeWrites.map(\.displayID), [101])
        XCTAssertEqual(system.current[101]?.pointSize.width, 1920)
        XCTAssertFalse(workspace.hasInterruptedPreview)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func test_InterruptedSecondaryModeRefusesNewMirrorGroup() throws {
        let file = try temporaryRecoveryFile()
        relaunch(using: file)
        let secondary = system.displays[1]
        try XCTUnwrap(workspace.controller(for: secondary)).applyFavorite(system.alternatives[42]!)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(system.current[42], system.alternatives[42])
        system.modeWrites.removeAll()
        system.displays[1].mirrorSourceID = 41
        relaunch(using: file)
        workspace.restoreInterruptedPreview()
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertTrue(system.configurations.isEmpty)
        system.displays[1].mirrorSourceID = 0
        workspace.refresh()
        workspace.restoreInterruptedPreview()
        XCTAssertEqual(system.modeWrites.map(\.displayID), [42])
        XCTAssertEqual(system.displays[1].bounds.origin, secondary.bounds.origin)
        XCTAssertFalse(workspace.hasInterruptedPreview)
    }

    func test_InterruptedLayoutRemapsMirrorSourceAndRetainsSnapshotUntilVerified() throws {
        let file = try temporaryRecoveryFile()
        system.displays[1].mirrorSourceID = 41
        system.displays[1].bounds.origin = .zero
        relaunch(using: file)
        workspace.mirror(42, source: nil)
        XCTAssertEqual(system.displays[1].mirrorSourceID, 0)
        XCTAssertFalse(workspace.hasInterruptedPreview)
        system.configurations.removeAll()
        system.replaceFirstDisplayID(with: 101)
        relaunch(using: file)
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertTrue(system.configurations.isEmpty)
        system.ignoreWrites = true
        workspace.restoreInterruptedPreview()
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        system.ignoreWrites = false
        workspace.restoreInterruptedPreview()
        XCTAssertFalse(workspace.hasInterruptedPreview)
        XCTAssertEqual(system.configurations.count, 2)
        XCTAssertEqual(system.displays[1].mirrorSourceID, 101)
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func test_InterruptedModeRejectsReplacementAndMissingTimingAndSurvivesRepeatedFailure() throws {
        let file = try temporaryRecoveryFile()
        relaunch(using: file)
        let original = system.displays[0]
        try XCTUnwrap(workspace.controller(for: original)).applyFavorite(system.alternatives[41]!)
        system.modeWrites.removeAll()
        system.displays[0].persistentID = "replacement"
        relaunch(using: file)
        workspace.restoreInterruptedPreview()
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertTrue(system.configurations.isEmpty)
        system.displays[0] = original
        let available = system.available[41]
        system.available[41] = [system.alternatives[41]!]
        workspace.refresh()
        workspace.restoreInterruptedPreview()
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertTrue(system.modeWrites.isEmpty)
        system.available[41] = available
        system.failure = WorkspaceError.configurationFailed(.failure)
        workspace.restoreInterruptedPreview()
        XCTAssertTrue(workspace.hasInterruptedPreview)
        system.failure = nil
        system.ignoreWrites = true
        workspace.restoreInterruptedPreview()
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        system.ignoreWrites = false
        workspace.restoreInterruptedPreview()
        XCTAssertEqual(system.current[41], system.originals[41])
        XCTAssertFalse(workspace.hasInterruptedPreview)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func test_InterruptedLayoutNeverOverwritesAReplacementAndCanBeDiscarded() throws {
        let file = try temporaryRecoveryFile()
        relaunch(using: file)
        workspace.makeMain(42)
        system.configurations.removeAll()
        system.displays[1].persistentID = "replacement"
        relaunch(using: file)
        workspace.restoreInterruptedPreview()
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertTrue(system.configurations.isEmpty)
        workspace.discardInterruptedPreview()
        XCTAssertFalse(workspace.hasInterruptedPreview)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(system.configurations.isEmpty)
        XCTAssertTrue(system.modeWrites.isEmpty)
    }

    func test_NormalKeepAndVerifiedRevertClearRecoveryFile() throws {
        let file = try temporaryRecoveryFile()
        relaunch(using: file)
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        controller.applyFavorite(system.alternatives[41]!)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        controller.confirmModeChange()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        controller.applyFavorite(system.originals[41]!)
        system.ignoreWrites = true
        controller.revertModeChange()
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        system.ignoreWrites = false
        controller.revertModeChange()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        workspace.makeMain(42)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        workspace.confirmConfiguration()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        workspace.makeMain(41)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        workspace.revertConfiguration()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        relaunch(using: file)
        XCTAssertFalse(workspace.hasInterruptedPreview)
    }

    func test_UnwritableRecoveryFilePreventsModeAndLayoutWrites() throws {
        let file = try temporaryRecoveryFile()
        relaunch(using: file)
        // A regular file in the parent path makes the write fail independently of user privileges.
        let directory = file.deletingLastPathComponent()
        try FileManager.default.removeItem(at: directory)
        try Data("occupied".utf8).write(to: directory)
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        controller.applyFavorite(system.alternatives[41]!)
        XCTAssertFalse(controller.showingConfirmation)
        XCTAssertTrue(system.modeWrites.isEmpty)
        workspace.makeMain(42)
        XCTAssertTrue(system.configurations.isEmpty)
        XCTAssertNil(workspace.previewName)
        XCTAssertNotNil(workspace.errorMessage)
    }

    func test_ChangedRecoveryRecordCannotBeRestoredOrDiscardedUsingAnOldPrompt() throws {
        let file = try temporaryRecoveryFile()
        relaunch(using: file)
        workspace.makeMain(42)
        relaunch(using: file)
        XCTAssertTrue(workspace.hasInterruptedPreview)
        let replacement = Data("another session".utf8)
        try replacement.write(to: file, options: .atomic)
        system.configurations.removeAll()
        workspace.restoreInterruptedPreview()
        workspace.discardInterruptedPreview()
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertEqual(try Data(contentsOf: file), replacement)
        XCTAssertTrue(system.configurations.isEmpty)
        XCTAssertTrue(system.modeWrites.isEmpty)
    }

    func test_CorruptRecoveryFileRequiresDiscardBeforeAnyPreviewWrite() throws {
        let file = try temporaryRecoveryFile()
        let damaged = Data("{truncated".utf8)
        try damaged.write(to: file)
        relaunch(using: file)
        XCTAssertTrue(workspace.hasInterruptedPreview)
        workspace.restoreInterruptedPreview()
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        controller.applyFavorite(system.alternatives[41]!)
        workspace.makeMain(42)
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertTrue(system.configurations.isEmpty)
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        workspace.discardInterruptedPreview()
        XCTAssertFalse(workspace.hasInterruptedPreview)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        workspace.makeMain(42)
        XCTAssertEqual(system.configurations.count, 1)
        workspace.revertConfiguration()
    }

    func test_RecoveryRespectsExplicitResetAfterFailedRevert() throws {
        let file = try temporaryRecoveryFile()
        relaunch(using: file)
        workspace.setBrightness(0.3, for: 41)
        workspace.makeMain(42)
        system.failure = WorkspaceError.configurationFailed(.failure)
        workspace.resetAppearance()
        XCTAssertTrue(workspace.hasPendingChange)
        system.failure = nil
        relaunch(using: file)
        workspace.restoreInterruptedPreview()
        XCTAssertFalse(workspace.hasInterruptedPreview)
        XCTAssertEqual(workspace.appearance(for: 41), DisplayAppearance())
    }

    func test_InterruptedAutomaticRestoreIsNotReplayedAfterRecovery() throws {
        let file = try temporaryRecoveryFile()
        relaunch(using: file)
        let display = system.displays[0]
        workspace.setRestoreOnConnect(true, for: display)
        system.setCurrent(system.alternatives[41]!)
        system.loseInventoryOnNextModeChange = true
        relaunch(using: file)
        XCTAssertTrue(workspace.hasPendingChange)
        system.incomplete = false
        relaunch(using: file)
        XCTAssertTrue(workspace.hasInterruptedPreview)
        workspace.restoreInterruptedPreview()
        XCTAssertFalse(workspace.hasInterruptedPreview)
        XCTAssertEqual(system.current[41], system.alternatives[41])
        system.modeWrites.removeAll()
        relaunch(using: file)
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertFalse(workspace.preference(for: display).restoreOnConnect)
    }

    func test_AdoptingManualRepairRequiresFailedRecoveryAndReadableLayout() throws {
        let file = try temporaryRecoveryFile()
        relaunch(using: file)
        system.loseInventoryOnNextConfiguration = true
        workspace.makeMain(42)
        workspace.acceptCurrentLayoutAfterFailure()
        XCTAssertTrue(workspace.hasPendingChange)
        workspace.revertConfiguration()
        workspace.acceptCurrentLayoutAfterFailure()
        XCTAssertTrue(workspace.hasPendingChange)
        system.incomplete = false
        workspace.acceptCurrentLayoutAfterFailure()
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(system.configurations.count, 1)
        XCTAssertNil(workspace.preference(for: system.displays[0]).preferredMode)
    }

    func test_PostTimeoutMirrorMayBeAcceptedWithoutSavingItsTimingOrWriting() throws {
        let file = try temporaryRecoveryFile()
        relaunch(using: file)
        let display = system.displays[0]
        let controller = try XCTUnwrap(workspace.controller(for: display))
        controller.applyFavorite(system.alternatives[41]!)
        system.displays[1].mirrorSourceID = 41
        controller.acceptCurrentModeAfterFailure()
        XCTAssertTrue(controller.showingConfirmation)
        controller.advanceConfirmation(now: Date().addingTimeInterval(16))
        controller.acceptCurrentModeAfterFailure()
        XCTAssertFalse(controller.showingConfirmation)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(system.modeWrites.count, 1)
        XCTAssertNil(workspace.preference(for: display).preferredMode)
    }

    func test_VirtualBaselineMustCoverEveryPhysicalScreenAndRemainIntact() throws {
        let file = try temporaryRecoveryFile()
        let store = PreviewRecoveryStore(file: file)
        let physical = system.displays[0]
        let entry = DisplayConfiguration(
            displayID: physical.id, mode: system.originals[41]!,
            origin: .zero, identity: physical.settingsKey)
        try store.begin(.virtual, original: [entry], displays: [physical], appearances: [:])
        try store.begin(
            .mode, original: [entry], displays: system.displays, appearances: [:], virtualID: 42)
        var changed = system.displays
        changed[0].persistentID = "unexpected"
        XCTAssertThrowsError(
            try store.begin(
                .mode, original: [entry], displays: changed, appearances: [:], virtualID: 42))
        try FileManager.default.removeItem(at: file)
        XCTAssertThrowsError(
            try store.begin(
                .mode, original: [entry], displays: system.displays, appearances: [:], virtualID: 42
            ))
    }

    func test_OriginallyOversizedRecoveryCannotDeleteNewerFile() throws {
        let file = try temporaryRecoveryFile()
        try Data(repeating: 0, count: SetupBackup.maximumBytes + 1).write(to: file)
        relaunch(using: file)
        let replacement = Data("new recovery".utf8)
        try replacement.write(to: file, options: .atomic)
        workspace.discardInterruptedPreview()
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertEqual(try Data(contentsOf: file), replacement)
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

    func test_AppearanceUpdatesImmediatelyAndFlushesLastValueOnQuit() throws {
        let store = WorkspacePreferenceStore(defaults: defaults)
        let key = system.displays[0].settingsKey
        let before = store.load().displays[key]?.appearance
        for value in [0.3, 0.4, 0.5] { workspace.setBrightness(value, for: 41) }
        XCTAssertEqual(appearance.values[41]?.brightness, 0.5)
        XCTAssertEqual(store.load().displays[key]?.appearance, before)
        workspace.shutdown()
        XCTAssertEqual(store.load().displays[key]?.appearance.brightness, 0.5)
    }

    func test_DelayedAppearanceSaveCannotUndoReset() async throws {
        let store = WorkspacePreferenceStore(defaults: defaults)
        let key = system.displays[0].settingsKey
        workspace.setWarmth(0.3, for: 41)
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(store.load().displays[key]?.appearance.warmth, 0.3)
        workspace.setWarmth(0.7, for: 41)
        workspace.resetAppearance()
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(store.load().displays[key]?.appearance, DisplayAppearance())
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

    func test_TemporaryUUIDLossPreservesSingleScreenAndLayoutRecovery() throws {
        let original = system.displays[0]
        let controller = try XCTUnwrap(workspace.controller(for: original))
        controller.applyFavorite(system.alternatives[41]!)
        system.displays[0].persistentID = ""
        workspace.refresh()
        XCTAssertTrue(workspace.hasPendingChange)
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertEqual(system.modeWrites.count, 1)
        system.displays[0].persistentID = original.persistentID
        controller.revertModeChange()
        XCTAssertEqual(system.current[41], system.originals[41])
        workspace.makeMain(42)
        system.displays[0].persistentID = ""
        workspace.refresh()
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertEqual(system.configurations.count, 1)
        system.displays[0].persistentID = original.persistentID
        workspace.revertConfiguration()
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertEqual(system.configurations.last?.map(\.displayID), [41, 42])
    }

    func test_FailedReadbackAfterSetupWriteCannotUseCachedInventoryForOverlays() {
        workspace.setBrightness(0.2, for: 41)
        workspace.saveSetup(named: "Dim")
        workspace.resetAppearance()
        appearance.applied.removeAll()
        system.loseInventoryOnNextConfiguration = true
        workspace.applySetup(workspace.setups[0])
        XCTAssertTrue(workspace.hasPendingChange)
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertTrue(appearance.applied.isEmpty)
        system.incomplete = false
        workspace.confirmConfiguration()
        XCTAssertTrue(workspace.hasPendingChange)
        workspace.revertConfiguration()
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertEqual(workspace.appearance(for: 41), DisplayAppearance())
    }

    func test_ModePreviewSurvivesUnavailableInventoryThroughKeepTimeoutAndQuit() throws {
        let original = system.displays
        let controller = try XCTUnwrap(workspace.controller(for: original[0]))
        controller.applyFavorite(system.alternatives[41]!)
        system.displays = []
        workspace.refresh()
        XCTAssertTrue(controller === workspace.controller(for: original[0]))
        controller.confirmModeChange()
        controller.advanceConfirmation(now: Date().addingTimeInterval(16))
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertTrue(controller.showingConfirmation)
        XCTAssertNil(workspace.preference(for: original[0]).preferredMode)
        XCTAssertEqual(system.modeWrites.count, 1)

        system.displays = original
        workspace.refresh()
        XCTAssertTrue(workspace.prepareForTermination())
        XCTAssertEqual(system.current[41], system.originals[41])
    }

    func test_PartialInventoryNeverCommitsOrDiscardsAWholeDesktopRollback() {
        let original = system.displays
        workspace.makeMain(42)
        system.incomplete = true
        system.displays.removeFirst()
        workspace.refresh()
        workspace.confirmConfiguration()
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertTrue(workspace.hasPendingChange)
        XCTAssertEqual(system.configurations.count, 1)
        XCTAssertEqual(workspace.displays.count, 2)
        system.displays = original
        system.incomplete = false
        workspace.revertConfiguration()
        XCTAssertEqual(system.configurations.last?.map(\.displayID), [41, 42])
        XCTAssertFalse(workspace.hasPendingChange)
    }

    func test_NewMirrorBlocksSingleScreenKeepAndRevertUntilExtended() throws {
        for sink in [0, 1] {
            let target = system.displays[0]
            let controller = try XCTUnwrap(workspace.controller(for: target))
            controller.applyFavorite(system.alternatives[41]!)
            let writes = system.modeWrites.count
            system.displays[sink].mirrorSourceID = system.displays[1 - sink].id
            controller.confirmModeChange()
            XCTAssertNil(workspace.preference(for: target).preferredMode)
            workspace.refresh()
            controller.advanceConfirmation(now: Date().addingTimeInterval(16))
            XCTAssertFalse(workspace.prepareForTermination())
            XCTAssertEqual(system.modeWrites.count, writes)
            XCTAssertTrue(controller.showingConfirmation)
            XCTAssertTrue(controller.errorMessage?.contains("mirroring") == true)
            system.displays[sink].mirrorSourceID = 0
            controller.revertModeChange()
            XCTAssertFalse(workspace.hasPendingChange)
            XCTAssertEqual(system.current[41], system.originals[41])
        }
    }

    func test_ResetShortcutAlsoRetriesSingleDisplayRollback() throws {
        workspace.setShortcutsEnabled(true)
        workspace.setBrightness(0.5, for: 41)
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        controller.applyFavorite(system.alternatives[41]!)
        system.ignoreWrites = true
        hotkeys.fire(.reset)
        XCTAssertTrue(appearance.values.isEmpty)
        XCTAssertTrue(controller.showingConfirmation)
        XCTAssertNotNil(controller.errorMessage)
        system.ignoreWrites = false
        hotkeys.fire(.reset)
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertEqual(system.current[41], system.originals[41])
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

    private func workspaceWithMonitor(_ transport: any DDCTransport) -> DisplayWorkspace {
        DisplayWorkspace(
            provider: system, modes: system, switcher: system, configurationService: system,
            appearanceService: appearance,
            preferenceStore: WorkspacePreferenceStore(defaults: defaults),
            favoritesStore: UserDefaultsDisplayFavoriteStore(
                defaults: defaults, identity: { "test-\($0)" }),
            virtualDriver: nil, hardwareTransport: transport, enableIntegrations: false)
    }

    func test_DisconnectAndSameIDReturnBeforeDebounceCancelPendingMonitorWrite() async throws {
        let started = expectation(description: "Monitor request queued before Set")
        let transport = PausedMonitorTransport(pauseBeforeSet: true) { started.fulfill() }
        workspace = workspaceWithMonitor(transport)
        let panel = system.displays[1]
        let original = try XCTUnwrap(workspace.hardwareController(for: panel))
        await original.refresh()
        let operation = Task { await original.setFraction(0.5, for: .brightness) }
        await fulfillment(of: [started], timeout: 2)

        system.displays.removeLast()
        workspace.observeDisplayChange(.removeFlag)
        system.displays.append(panel)
        workspace.observeDisplayChange(.addFlag)
        await transport.finish()
        await operation.value
        let writes = await transport.transfers
        XCTAssertEqual(writes, 0)
        XCTAssertNil(workspace.hardwareController(for: panel))

        system.incomplete = true
        workspace.refresh()
        await original.setFraction(0.4, for: .brightness)
        XCTAssertNil(workspace.hardwareController(for: panel))
        system.incomplete = false
        workspace.refresh()
        let fresh = try XCTUnwrap(workspace.hardwareController(for: panel))
        XCTAssertFalse(fresh === original)
        XCTAssertFalse(fresh.hasProbed)
        await original.setFraction(0.7, for: .brightness)
        await fresh.refresh()
        await fresh.setFraction(0.6, for: .brightness)
        let total = await transport.transfers
        XCTAssertEqual(total, 1)
    }

    func test_DisableAndSleepInvalidateHardwareUntilSuccessfulRefresh() async throws {
        let transport = PausedMonitorTransport(pauseBeforeSet: true) {}
        await transport.finish()
        workspace = workspaceWithMonitor(transport)
        let panel = system.displays[1]
        let original = try XCTUnwrap(workspace.hardwareController(for: panel))
        await original.refresh()
        workspace.observeDisplayChange(.disabledFlag)
        await original.setFraction(0.7, for: .brightness)
        XCTAssertNil(workspace.hardwareController(for: panel))
        workspace.refresh()
        workspace.prepareForSleep()
        workspace.refresh()
        if let suspended = workspace.hardwareController(for: panel) {
            await suspended.refresh()
            await suspended.setFraction(0.6, for: .brightness)
        }
        let sleepingWrites = await transport.transfers
        XCTAssertEqual(sleepingWrites, 0)
        workspace.didWake()
        workspace.refresh()
        let ready = try XCTUnwrap(workspace.hardwareController(for: panel))
        await ready.refresh()
        await ready.setFraction(0.5, for: .brightness)
        let resumedWrites = await transport.transfers
        XCTAssertEqual(resumedWrites, 1)
    }

    func test_MonitorWriteBlocksOtherChangesAndQuitEvenAfterDisconnect() async throws {
        let started = expectation(description: "Monitor write paused")
        let transport = PausedMonitorTransport { started.fulfill() }
        workspace = workspaceWithMonitor(transport)
        let hardware = try XCTUnwrap(workspace.hardwareController(for: system.displays[1]))
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        await hardware.refresh()
        let operation = Task { await hardware.setFraction(0.5, for: .brightness) }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(workspace.hasPendingChange)
        workspace.makeMain(42)
        XCTAssertTrue(system.configurations.isEmpty)
        workspace.saveSetup(named: "Blocked")
        XCTAssertTrue(workspace.setups.isEmpty)
        system.displays.removeLast()
        workspace.refresh()
        controller.applyFavorite(system.alternatives[41]!)
        XCTAssertTrue(system.modeWrites.isEmpty)
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertTrue(workspace.errorMessage?.contains("monitor change") == true)
        await transport.finish()
        await operation.value
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertTrue(workspace.prepareForTermination())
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

    func test_MirrorKeepPreservesBothStandaloneReconnectModesAndCanStillSaveSetup() throws {
        for display in system.displays { workspace.setRestoreOnConnect(true, for: display) }
        workspace.mirror(42, source: 41)
        system.setCurrent(system.alternatives[41]!)
        system.setCurrent(system.alternatives[42]!)
        workspace.confirmConfiguration()
        for display in system.displays {
            XCTAssertFalse(workspace.canRestore(display))
            XCTAssertEqual(
                workspace.preference(for: display).preferredMode,
                SavedDisplayMode(system.originals[display.id]!))
        }
        workspace.saveSetup(named: "Mirror pair")
        XCTAssertEqual(workspace.setups.first?.displays.last?.mirrorSource, "panel-a")
    }

    func test_ReconnectSkippedDuringAnotherPreviewIsVisibleAndNeverWritesLate() throws {
        let second = system.displays[1]
        workspace.setRestoreOnConnect(true, for: second)
        system.displays.removeLast()
        workspace.refresh()
        let controller = try XCTUnwrap(workspace.controller(for: system.displays[0]))
        controller.applyFavorite(system.alternatives[41]!)
        system.displays.append(second)
        system.setCurrent(system.alternatives[42]!)
        workspace.refresh()
        XCTAssertTrue(workspace.controller(for: second)?.errorMessage?.contains("Skipped") == true)
        controller.revertModeChange()
        workspace.refresh()
        XCTAssertEqual(system.modeWrites.map(\.displayID), [41, 41])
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

    func test_SetupAndRecoveryRequireTheExactTimingVariant() throws {
        let original = system.originals[41]!
        let variant = DisplayMode(
            displayID: 41, pointSize: original.pointSize, pixelSize: original.pixelSize,
            refreshRate: original.refreshRate, isHiDPI: original.isHiDPI, ioFlags: 1)
        workspace.saveSetup(named: "Original")
        system.available[41] = [variant]
        workspace.applySetup(workspace.setups[0])
        XCTAssertTrue(system.configurations.isEmpty)
        system.available[41] = [variant, original]
        workspace.applySetup(workspace.setups[0])
        XCTAssertEqual(system.configurations.last?.first?.mode.id, original.id)
        system.setCurrent(variant)
        system.ignoreWrites = true
        workspace.revertConfiguration()
        XCTAssertTrue(workspace.hasPendingChange)
        system.ignoreWrites = false
        workspace.revertConfiguration()
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertEqual(system.current[41], original)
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

    func test_UnavailableReadbackAfterReconnectRetainsTimedRecovery() throws {
        let screen = system.displays[0]
        workspace.setRestoreOnConnect(true, for: screen)
        system.displays.removeFirst()
        workspace.refresh()
        system.displays.insert(screen, at: 0)
        system.setCurrent(system.alternatives[41]!)
        system.loseInventoryOnNextModeChange = true
        workspace.refresh()
        let controller = try XCTUnwrap(workspace.controller(for: screen))
        XCTAssertTrue(controller.showingConfirmation)
        XCTAssertEqual(controller.confirmationSecondsRemaining, 15)
        XCTAssertFalse(workspace.prepareForTermination())
        system.incomplete = false
        controller.revertModeChange()
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertEqual(system.current[41], system.alternatives[41])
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

    func test_MoveSetupReordersLibraryUpdatesShortcutSlotsAndPersists() {
        for title in ["One", "Two", "Three", "Four"] {
            workspace.saveSetup(named: title)
        }
        workspace.setPreviewShortcutsEnabled(true)
        let one = workspace.setups[0]
        let two = workspace.setups[1]
        let three = workspace.setups[2]
        let four = workspace.setups[3]
        XCTAssertEqual(workspace.setupShortcut(for: one), "⌃⌥⌘ 1")
        XCTAssertEqual(workspace.setupShortcut(for: two), "⌃⌥⌘ 2")
        XCTAssertEqual(workspace.setupShortcut(for: three), "⌃⌥⌘ 3")
        XCTAssertNil(workspace.setupShortcut(for: four))

        workspace.moveSetup(four, direction: .up)
        XCTAssertEqual(workspace.setups.map(\.name), ["One", "Two", "Four", "Three"])
        XCTAssertEqual(workspace.setupShortcut(for: four), "⌃⌥⌘ 3")
        XCTAssertNil(workspace.setupShortcut(for: three))
        XCTAssertEqual(workspace.statusMessage, "Moved “Four” up.")

        workspace.moveSetup(four, direction: .up)
        XCTAssertEqual(workspace.setups.map(\.name), ["One", "Four", "Two", "Three"])
        XCTAssertEqual(workspace.setupShortcut(for: four), "⌃⌥⌘ 2")
        XCTAssertEqual(workspace.setupShortcut(for: two), "⌃⌥⌘ 3")
        let persisted = WorkspacePreferenceStore(defaults: defaults).load()
        XCTAssertEqual(persisted.setups.map(\.name), ["One", "Four", "Two", "Three"])

        workspace.moveSetup(one, direction: .down)
        XCTAssertEqual(workspace.setups.map(\.name), ["Four", "One", "Two", "Three"])
        XCTAssertEqual(workspace.setupShortcut(for: four), "⌃⌥⌘ 1")
        XCTAssertEqual(workspace.setupShortcut(for: one), "⌃⌥⌘ 2")
        XCTAssertEqual(workspace.statusMessage, "Moved “One” down.")
        let reloaded = WorkspacePreferenceStore(defaults: defaults).load()
        XCTAssertEqual(reloaded.setups.map(\.name), ["Four", "One", "Two", "Three"])
    }

    func test_MoveSetupRejectsStaleSnapshotAndIgnoresBounds() {
        workspace.saveSetup(named: "First")
        workspace.saveSetup(named: "Second")
        let first = workspace.setups[0]
        let second = workspace.setups[1]

        workspace.moveSetup(first, direction: .up)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertNil(workspace.statusMessage)
        XCTAssertEqual(workspace.setups.map(\.name), ["First", "Second"])

        workspace.moveSetup(second, direction: .down)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertNil(workspace.statusMessage)
        XCTAssertEqual(workspace.setups.map(\.name), ["First", "Second"])

        workspace.renameSetup(first, to: "Renamed")
        workspace.moveSetup(first, direction: .down)
        XCTAssertEqual(workspace.errorMessage, WorkspaceError.changedSetup.localizedDescription)
        XCTAssertEqual(workspace.setups.map(\.name), ["Renamed", "Second"])
    }

    func test_SetupStatusDistinguishesActiveReadyMissingAndExtraDisplays() throws {
        workspace.saveSetup(named: "Desk")
        let desk = try XCTUnwrap(workspace.setups.first)
        XCTAssertEqual(workspace.setupStatus(for: desk), .active)
        XCTAssertTrue(workspace.setupStatus(for: desk).canPreview)
        XCTAssertNil(workspace.setupStatus(for: desk).unavailableReason)

        workspace.setBrightness(0.5, for: 41)
        XCTAssertEqual(workspace.setupStatus(for: desk), .ready)
        XCTAssertTrue(workspace.setupStatus(for: desk).canPreview)
        workspace.setBrightness(1.0, for: 41)
        XCTAssertEqual(workspace.setupStatus(for: desk), .active)

        system.setCurrent(system.alternatives[41]!)
        workspace.refresh()
        XCTAssertEqual(workspace.setupStatus(for: desk), .ready)
        system.setCurrent(system.originals[41]!)
        workspace.refresh()
        XCTAssertEqual(workspace.setupStatus(for: desk), .active)

        system.displays[1].bounds.origin.x = 2000
        workspace.refresh()
        XCTAssertEqual(workspace.setupStatus(for: desk), .ready)
        system.displays[1].bounds.origin.x = 1920
        workspace.refresh()
        XCTAssertEqual(workspace.setupStatus(for: desk), .active)

        system.displays[1].mirrorSourceID = 41
        workspace.refresh()
        XCTAssertEqual(workspace.setupStatus(for: desk), .ready)
        system.displays[1].mirrorSourceID = 0
        workspace.refresh()
        XCTAssertEqual(workspace.setupStatus(for: desk), .active)

        let removed = system.displays.removeLast()
        workspace.refresh()
        let missingStatus = workspace.setupStatus(for: desk)
        XCTAssertEqual(missingStatus, .missingDisplays(["Panel 2"]))
        XCTAssertFalse(missingStatus.canPreview)
        XCTAssertNotNil(missingStatus.unavailableReason)

        system.displays.append(removed)
        let extraMode = DisplayMode(
            displayID: 43, pointSize: CGSize(width: 1920, height: 1080),
            pixelSize: CGSize(width: 3840, height: 2160), refreshRate: 60, isHiDPI: true)
        system.current[43] = extraMode
        system.available[43] = [extraMode]
        system.displays.append(
            DisplayInfo(
                displayID: 43, name: "Panel 3",
                resolution: extraMode.pixelSize, currentPointSize: extraMode.pointSize,
                refreshRate: 60, colorSpaceName: "sRGB", isMainDisplay: false, isBuiltIn: false,
                brightness: 1, persistentID: "panel-c",
                bounds: CGRect(x: 3840, y: 0, width: 1920, height: 1080)))
        workspace.refresh()
        let extraStatus = workspace.setupStatus(for: desk)
        XCTAssertEqual(extraStatus, .extraDisplaysConnected)
        XCTAssertFalse(extraStatus.canPreview)
        XCTAssertNotNil(extraStatus.unavailableReason)

        system.displays.removeLast()
        let originalID = system.displays[1].persistentID
        system.displays[1].persistentID = system.displays[0].persistentID
        workspace.refresh()
        XCTAssertEqual(workspace.setupStatus(for: desk), .missingDisplays(["Panel 1", "Panel 2"]))

        system.displays[1].persistentID = originalID
        workspace.refresh()
        try XCTUnwrap(workspace.controller(for: system.displays[0]))
            .applyFavorite(system.alternatives[41]!)
        let blockedStatus = workspace.setupStatus(for: desk)
        XCTAssertEqual(blockedStatus, .blockedByPendingChange)
        XCTAssertFalse(blockedStatus.canPreview)
        XCTAssertNotNil(blockedStatus.unavailableReason)
        try XCTUnwrap(workspace.controller(for: system.displays[0])).revertModeChange()
        XCTAssertEqual(workspace.setupStatus(for: desk), .active)
    }

    func test_AppearancePresetsRespectBoundsLinkingResetAndMakeZeroHardwareWrites() async throws {
        XCTAssertEqual(AppearancePreset.allCases, [.daylight, .evening, .dim])
        let transport = ZeroHardwareTransport()
        let localDefaults = try XCTUnwrap(UserDefaults(suiteName: suite + ".presets"))
        defer { localDefaults.removePersistentDomain(forName: suite + ".presets") }
        let localWorkspace = DisplayWorkspace(
            provider: system, modes: system, switcher: system,
            configurationService: system, appearanceService: appearance,
            preferenceStore: WorkspacePreferenceStore(defaults: localDefaults),
            favoritesStore: UserDefaultsDisplayFavoriteStore(
                defaults: localDefaults, identity: { "preset-\($0)" }),
            hardwareTransport: transport, enableIntegrations: false)
        defer { localWorkspace.shutdown() }

        localWorkspace.applyAppearancePreset(.dim, for: 41)
        XCTAssertTrue(AppearancePreset.dim.matches(localWorkspace.appearance(for: 41)))
        XCTAssertEqual(localWorkspace.appearance(for: 41).brightness, 0.40, accuracy: 0.0001)
        XCTAssertEqual(localWorkspace.appearance(for: 41).warmth, 0.70, accuracy: 0.0001)
        XCTAssertEqual(localWorkspace.appearance(for: 42), DisplayAppearance())

        localWorkspace.setAppearance(DisplayAppearance(brightness: 2.0, warmth: -1.0), for: 41)
        XCTAssertEqual(
            localWorkspace.appearance(for: 41),
            DisplayAppearance(brightness: 1, warmth: 0))
        XCTAssertTrue(AppearancePreset.daylight.matches(localWorkspace.appearance(for: 41)))

        localWorkspace.setAppearance(DisplayAppearance(brightness: 0.01, warmth: 5.0), for: 41)
        XCTAssertEqual(
            localWorkspace.appearance(for: 41),
            DisplayAppearance(brightness: 0.15, warmth: 1.0))

        localWorkspace.setLinked(true)
        localWorkspace.applyAppearancePreset(.evening, for: 41)
        for id in [CGDirectDisplayID(41), 42] {
            XCTAssertTrue(AppearancePreset.evening.matches(localWorkspace.appearance(for: id)))
            XCTAssertEqual(localWorkspace.appearance(for: id).brightness, 0.75, accuracy: 0.0001)
            XCTAssertEqual(localWorkspace.appearance(for: id).warmth, 0.55, accuracy: 0.0001)
        }

        localWorkspace.resetAppearance()
        for id in [CGDirectDisplayID(41), 42] {
            XCTAssertTrue(AppearancePreset.daylight.matches(localWorkspace.appearance(for: id)))
        }

        let counts = await transport.counts()
        XCTAssertEqual(counts.reads, 0)
        XCTAssertEqual(counts.writes, 0)
    }
}

private actor ZeroHardwareTransport: DDCTransport {
    private var readCount = 0
    private var writeCount = 0

    func read(_ control: DDCControl, target: DDCDisplayTarget) async throws -> DDCReading {
        readCount += 1
        return control == .mute
            ? DDCReading(current: 2, maximum: 2)
            : DDCReading(current: 100, maximum: 100)
    }

    func write(
        _ control: DDCControl, value: UInt16, expected: DDCReading, target: DDCDisplayTarget,
        permit: HardwareWritePermit
    ) async throws -> DDCReading {
        writeCount += 1
        try permit.beginTransfer()
        return DDCReading(current: value, maximum: expected.maximum)
    }

    func counts() -> (reads: Int, writes: Int) { (readCount, writeCount) }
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

private actor PausedMonitorTransport: DDCTransport {
    private let onPaused: @Sendable () -> Void
    private var continuation: CheckedContinuation<Void, Never>?
    private let pauseBeforeSet: Bool
    private var finished = false
    private(set) var transfers = 0

    init(pauseBeforeSet: Bool = false, onPaused: @escaping @Sendable () -> Void) {
        self.pauseBeforeSet = pauseBeforeSet
        self.onPaused = onPaused
    }

    func read(_ control: DDCControl, target: DDCDisplayTarget) async throws -> DDCReading {
        control == .mute
            ? DDCReading(current: 2, maximum: 2)
            : DDCReading(current: 100, maximum: 100)
    }

    func write(
        _ control: DDCControl, value: UInt16, expected: DDCReading, target: DDCDisplayTarget,
        permit: HardwareWritePermit
    ) async throws -> DDCReading {
        if pauseBeforeSet { await pause() }
        try permit.beginTransfer()
        transfers += 1
        if !pauseBeforeSet { await pause() }
        return DDCReading(current: value, maximum: expected.maximum)
    }

    private func pause() async {
        guard !finished else { return }
        await withCheckedContinuation {
            continuation = $0
            onPaused()
        }
    }

    func finish() {
        finished = true
        continuation?.resume()
        continuation = nil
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
    var loseInventoryOnNextConfiguration = false
    var loseInventoryOnNextModeChange = false
    var incomplete = false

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
    func validatedDisplays() throws -> [DisplayInfo] {
        guard !incomplete, !displays.isEmpty else { throw WorkspaceError.inventoryUnavailable }
        return displays
    }
    func fetchModes(for displayID: CGDirectDisplayID) -> [DisplayMode] {
        available[displayID] ?? []
    }
    func currentMode(for displayID: CGDirectDisplayID) -> DisplayMode? { current[displayID] }
    func apply(mode: DisplayMode) throws {
        if let failure { throw failure }
        modeWrites.append(mode)
        if !ignoreWrites { setCurrent(mode) }
        if loseInventoryOnNextModeChange {
            loseInventoryOnNextModeChange = false
            incomplete = true
        }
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
        if loseInventoryOnNextConfiguration {
            loseInventoryOnNextConfiguration = false
            incomplete = true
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
