import CoreGraphics
import XCTest

@testable import Ypsi

@MainActor
final class VirtualDisplayTests: XCTestCase {
    private let suite = "Ypsi.VirtualDisplayTests.\(UUID().uuidString)"
    private var system: VirtualTestSystem!
    private var workspace: DisplayWorkspace!
    private var request: VirtualDisplayRequest!

    override func setUp() async throws {
        system = VirtualTestSystem()
        VirtualTestDriver.system = system
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        workspace = DisplayWorkspace(
            provider: system, modes: system, switcher: system,
            configurationService: system, appearanceService: system,
            preferenceStore: WorkspacePreferenceStore(defaults: defaults),
            favoritesStore: UserDefaultsDisplayFavoriteStore(
                defaults: defaults, identity: { "test-\($0)" }),
            virtualDriver: VirtualTestDriver.self, enableIntegrations: false)
        request = try VirtualDisplayRequest(name: " Desk ", width: 1920, height: 1080)
    }

    override func tearDown() async throws {
        workspace.shutdown()
        VirtualTestDriver.system = nil
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    func test_NativeAdapterIsLinkedWithoutCreatingADisplay() {
        XCTAssertNotNil(VirtualDisplayStore.nativeDriver)
    }

    func test_NameAndDimensionsAreBoundedBeforeCallingDriver() {
        XCTAssertEqual(request.name, "Desk")
        for name in ["", " \t ", "Two\nLines", String(repeating: "a", count: 41)] {
            XCTAssertThrowsError(try VirtualDisplayRequest(name: name, width: 1600, height: 900))
        }
        for (width, height) in [(0, 900), (2561, 1440), (1920, -1), (1024, Int.max)] {
            XCTAssertThrowsError(
                try VirtualDisplayRequest(name: "Test", width: width, height: height))
        }
        XCTAssertNoThrow(try VirtualDisplayRequest(name: "Custom", width: 1664, height: 936))
    }

    func test_RefreshRateIsBoundedAndMustMatchObservedMode() async throws {
        XCTAssertEqual(request.refreshRate, 60)
        for rate in [0, 59, 120, Int.max] {
            XCTAssertThrowsError(
                try VirtualDisplayRequest(
                    name: "Test", width: 1920, height: 1080, refreshRate: rate))
        }
        let sharing = try VirtualDisplayRequest(
            name: "Sharing", width: 1920, height: 1080, refreshRate: 30)
        await workspace.createVirtualDisplay(sharing)
        let observed = try XCTUnwrap(workspace.virtualDisplay.screen)
        XCTAssertEqual(observed.refreshRate, 30)
        XCTAssertTrue(sharing.matches(observed))
        XCTAssertFalse(request.matches(observed))
        system.refreshRate = nil
        XCTAssertFalse(sharing.matches(try XCTUnwrap(system.fetchDisplays().last)))
        workspace.removeVirtualDisplay()
        XCTAssertEqual(system.events, ["release"])
    }

    func test_ObservedScreenIsOwnedUntilRemovalWithNoPhysicalWrites() async throws {
        await workspace.createVirtualDisplay(request)
        let display = try XCTUnwrap(workspace.virtualDisplay.screen)
        XCTAssertEqual(display.name, "Desk")
        XCTAssertTrue(request.matches(display))
        XCTAssertEqual(workspace.displays.count, 2)
        XCTAssertTrue(workspace.virtualDisplay.owns(display))
        XCTAssertFalse(workspace.canRestore(display))
        XCTAssertNil(workspace.hardwareController(for: display))
        workspace.saveSetup(named: "Temporary")
        XCTAssertTrue(workspace.setups.isEmpty)
        await workspace.createVirtualDisplay(request)
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertEqual(system.creations, 1)
        workspace.removeVirtualDisplay()
        XCTAssertNil(workspace.virtualDisplay.displayID)
        XCTAssertEqual(workspace.displays.map(\.id), [41])
        XCTAssertEqual(system.events, ["release"])
    }

    func test_UnsupportedAndRejectedOperationsDoNotInstallAHandle() async {
        system.available = false
        await workspace.createVirtualDisplay(request)
        XCTAssertEqual(workspace.errorMessage, VirtualDisplayError.unavailable.localizedDescription)
        XCTAssertEqual(system.creations, 0)
        system.available = true
        system.rejectCreation = true
        await workspace.createVirtualDisplay(request)
        XCTAssertEqual(workspace.errorMessage, VirtualDisplayError.rejected.localizedDescription)
        XCTAssertNil(workspace.virtualDisplay.displayID)
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertTrue(system.events.isEmpty)
    }

    func test_IncorrectPixelReadbackTimesOutAndReleasesScreen() async {
        system.wrongPixelSize = true
        await workspace.createVirtualDisplay(request)
        XCTAssertEqual(workspace.errorMessage, VirtualDisplayError.readback.localizedDescription)
        XCTAssertNil(workspace.virtualDisplay.screen)
        XCTAssertNil(workspace.virtualDisplay.displayID)
        XCTAssertFalse(workspace.hasPendingChange)
        XCTAssertEqual(system.events, ["release"])
    }

    func test_ExternalRemovalDropsHandleAndRejectsReplacementIdentity() async throws {
        var releases: [Bool] = []
        workspace.virtualDisplay.onRelease = { releases.append($0) }
        await workspace.createVirtualDisplay(request)
        var replacement = try XCTUnwrap(workspace.virtualDisplay.screen)
        replacement.persistentID = "other"
        XCTAssertFalse(workspace.virtualDisplay.owns(replacement))
        system.online = false
        workspace.refresh()
        XCTAssertNil(workspace.virtualDisplay.screen)
        XCTAssertNotNil(workspace.virtualDisplay.notice)
        XCTAssertEqual(system.events, ["release"])
        XCTAssertEqual(releases, [true])
    }

    func test_UnexpectedDisappearancePreservesRecoveryIfThePhysicalModeChanged() async {
        var releases: [Bool] = []
        workspace.virtualDisplay.onRelease = { releases.append($0) }
        await workspace.createVirtualDisplay(request)
        system.online = false
        system.wrongPhysicalMode = true
        workspace.refresh()
        XCTAssertEqual(releases, [false])
        XCTAssertNil(workspace.virtualDisplay.displayID)
        XCTAssertEqual(system.events, ["release"])
    }

    func test_VirtualLossDuringPhysicalPreviewKeepsDiskRecoveryUntilExplicitRestore() async throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("Ypsi-Virtual-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        func launch() -> DisplayWorkspace {
            DisplayWorkspace(
                provider: system, modes: system, switcher: system,
                configurationService: system, appearanceService: system,
                preferenceStore: WorkspacePreferenceStore(defaults: defaults),
                favoritesStore: UserDefaultsDisplayFavoriteStore(
                    defaults: defaults, identity: { "test-\($0)" }),
                virtualDriver: VirtualTestDriver.self,
                recoveryStore: PreviewRecoveryStore(file: file),
                enableIntegrations: false)
        }
        system.allowPhysicalPreview = true
        workspace = launch()
        await workspace.createVirtualDisplay(request)
        let baseline = try Data(contentsOf: file)
        let panel = try XCTUnwrap(workspace.displays.first { $0.id == 41 })
        do {
            let controller = try XCTUnwrap(workspace.controller(for: panel))
            controller.applyFavorite(
                try XCTUnwrap(controller.allModes.first { $0.refreshRate == 30 }))
            XCTAssertTrue(controller.showingConfirmation)
            XCTAssertEqual(system.currentMode(for: 41)?.refreshRate, 30)

            // During disconnection macOS can briefly report the original timing.
            // That single observation must not resolve the still-open preview.
            system.online = false
            system.wrongPhysicalMode = false
            workspace.refresh()
            XCTAssertNil(workspace.virtualDisplay.displayID)
            XCTAssertTrue(controller.showingConfirmation)
            XCTAssertFalse(workspace.hasInterruptedPreview)
            XCTAssertEqual(try Data(contentsOf: file), baseline)
        }
        workspace = nil  // Simulate interruption without graceful quit or timeout.
        system.wrongPhysicalMode = true
        workspace = launch()
        workspace.refresh()
        XCTAssertTrue(workspace.hasInterruptedPreview)
        XCTAssertTrue(workspace.canRestoreInterruptedPreview)
        XCTAssertEqual(try Data(contentsOf: file), baseline)
        XCTAssertEqual(system.events, ["preview", "release"])
        XCTAssertEqual(system.currentMode(for: 41)?.refreshRate, 30)

        workspace.restoreInterruptedPreview()
        XCTAssertEqual(system.events, ["preview", "release", "restore"])
        XCTAssertEqual(system.currentMode(for: 41)?.refreshRate, 60)
        XCTAssertFalse(workspace.hasInterruptedPreview)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func test_DriverMetadataLossOrUnreadableInventoryCannotProveDisconnection() async {
        await workspace.createVirtualDisplay(request)
        system.metadataAvailable = false
        workspace.refresh()
        workspace.removeVirtualDisplay()
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertEqual(workspace.virtualDisplay.displayID, 42)
        XCTAssertNil(workspace.virtualDisplay.screen)
        XCTAssertTrue(system.events.isEmpty)

        system.metadataAvailable = true
        system.virtualIdentity = "replacement"
        workspace.refresh()
        XCTAssertNil(workspace.virtualDisplay.screen)
        XCTAssertFalse(workspace.prepareForTermination())
        system.virtualIdentity = "virtual"
        workspace.refresh()
        XCTAssertNotNil(workspace.virtualDisplay.screen)
        system.online = false
        system.inventoryUnavailable = true
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertEqual(workspace.virtualDisplay.displayID, 42)
        XCTAssertTrue(system.events.isEmpty)
        system.inventoryUnavailable = false
        workspace.refresh()
        XCTAssertNil(workspace.virtualDisplay.displayID)
        XCTAssertEqual(system.events, ["release"])
    }

    func test_RecoveryHooksSurroundOnlyDriverAttemptsAndReleaseExactlyOnce() async {
        var releases = 0
        var snapshots = 0
        workspace.virtualDisplay.beforeCreate = { baseline in
            XCTAssertEqual(baseline.map(\.displayID), [41])
            snapshots += 1
            if snapshots == 1 { throw WorkspaceError.invalidLayout }
        }
        workspace.virtualDisplay.onRelease = { verified in
            XCTAssertTrue(verified)
            releases += 1
        }
        await workspace.createVirtualDisplay(request)
        XCTAssertEqual(system.creations, 0)
        XCTAssertEqual(releases, 0)

        system.rejectCreation = true
        await workspace.createVirtualDisplay(request)
        XCTAssertEqual(releases, 1)
        system.rejectCreation = false
        system.invalidID = true
        await workspace.createVirtualDisplay(request)
        XCTAssertEqual(releases, 2)
        system.invalidID = false
        await workspace.createVirtualDisplay(request)
        XCTAssertEqual(snapshots, 4)
        XCTAssertEqual(releases, 2)
        workspace.removeVirtualDisplay()
        XCTAssertTrue(workspace.prepareForTermination())
        XCTAssertEqual(releases, 3)
    }

    func test_MirrorTimeoutRestoresBeforeScreenCanBeRemoved() async {
        await workspace.createVirtualDisplay(request)
        workspace.mirror(41, source: 42)
        XCTAssertEqual(workspace.secondsRemaining, 15)
        workspace.removeVirtualDisplay()
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertEqual(system.events, ["mirror"])
        workspace.advancePreview(now: Date().addingTimeInterval(16))
        XCTAssertNil(workspace.previewName)
        XCTAssertEqual(system.events, ["mirror", "restore"])
        XCTAssertTrue(system.online)
        workspace.removeVirtualDisplay()
        XCTAssertEqual(system.events, ["mirror", "restore", "release"])
    }

    func test_QuitDuringPreviewRollsBackBeforeRelease() async {
        await workspace.createVirtualDisplay(request)
        workspace.mirror(41, source: 42)
        XCTAssertTrue(workspace.prepareForTermination())
        XCTAssertEqual(system.events, ["mirror", "restore", "release"])
        XCTAssertFalse(system.online)
    }

    func test_QuitAfterKeepRestoresPhysicalLayoutAndAbortsOnUnverifiedRestore() async {
        await workspace.createVirtualDisplay(request)
        workspace.mirror(41, source: 42)
        workspace.confirmConfiguration()
        XCTAssertNil(workspace.previewName)
        system.ignoreConfiguration = true
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertTrue(system.online)
        XCTAssertNotNil(workspace.errorMessage)
        system.ignoreConfiguration = false
        XCTAssertTrue(workspace.prepareForTermination())
        XCTAssertEqual(system.events, ["mirror", "restore", "restore", "release"])
        XCTAssertFalse(system.online)
    }

    func test_PartialRestoreCannotBypassVerificationOnRetry() async {
        await workspace.createVirtualDisplay(request)
        workspace.mirror(41, source: 42)
        workspace.confirmConfiguration()
        system.partialRestore = true
        workspace.removeVirtualDisplay()
        XCTAssertTrue(system.online)
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertTrue(system.online)
        XCTAssertEqual(system.events, ["mirror", "restore", "restore"])
        system.partialRestore = false
        XCTAssertTrue(workspace.prepareForTermination())
        XCTAssertEqual(system.events.suffix(2), ["restore", "release"])
    }

    func test_GoneVirtualScreenDoesNotDiscardUnverifiedPhysicalRollback() async {
        await workspace.createVirtualDisplay(request)
        workspace.mirror(41, source: 42)
        workspace.confirmConfiguration()
        system.wrongPhysicalMode = true
        workspace.removeVirtualDisplay()
        system.online = false
        workspace.refresh()
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertNotNil(workspace.virtualDisplay.displayID)
        XCTAssertNotNil(workspace.virtualDisplay.repairedLayout)
        XCTAssertEqual(system.events, ["mirror", "restore"])
        system.wrongPhysicalMode = false
        XCTAssertTrue(workspace.prepareForTermination())
        XCTAssertEqual(system.events, ["mirror", "restore", "release"])
    }

    func test_ExplicitlyKeepingIndependentPhysicalLayoutRequiresConfirmedAbsence() async throws {
        var releases: [Bool] = []
        workspace.virtualDisplay.onRelease = { releases.append($0) }
        await workspace.createVirtualDisplay(request)
        workspace.mirror(41, source: 42)
        workspace.confirmConfiguration()
        system.wrongPhysicalMode = true
        workspace.removeVirtualDisplay()
        system.metadataAvailable = false
        workspace.refresh()
        XCTAssertNil(workspace.virtualDisplay.repairedLayout)
        system.online = false
        system.noMain = true
        workspace.refresh()
        XCTAssertNil(workspace.virtualDisplay.repairedLayout)
        system.noMain = false
        system.physicalIdentity = "session-41"
        workspace.refresh()
        XCTAssertNil(workspace.virtualDisplay.repairedLayout)
        system.physicalIdentity = "panel"
        workspace.refresh()
        let reviewed = try XCTUnwrap(workspace.virtualDisplay.repairedLayout)
        XCTAssertFalse(workspace.prepareForTermination())
        system.online = true
        workspace.removeVirtualDisplay(keeping: reviewed)
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertTrue(releases.isEmpty)
        system.online = false
        workspace.refresh()
        workspace.removeVirtualDisplay(
            keeping: try XCTUnwrap(workspace.virtualDisplay.repairedLayout))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(workspace.prepareForTermination())
        XCTAssertEqual(system.events, ["mirror", "restore", "release"])
        XCTAssertEqual(releases, [true])
    }

    func test_KeepingRepairedLayoutRequiresConfirmationOfTheExactLiveScreens() async throws {
        var releases: [Bool] = []
        workspace.virtualDisplay.onRelease = { releases.append($0) }
        await workspace.createVirtualDisplay(request)
        XCTAssertNil(workspace.virtualDisplay.repairedLayout)
        XCTAssertThrowsError(try workspace.virtualDisplay.remove(keeping: workspace.displays))
        workspace.mirror(41, source: 42)
        workspace.confirmConfiguration()
        system.wrongPhysicalMode = true
        workspace.removeVirtualDisplay()
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertEqual(system.events, ["mirror", "restore", "restore"])

        let reviewed = try XCTUnwrap(workspace.virtualDisplay.repairedLayout)
        system.physicalIdentity = "replacement"
        workspace.removeVirtualDisplay(keeping: reviewed)
        XCTAssertTrue(system.online)
        XCTAssertNotNil(workspace.errorMessage)
        let repaired = try XCTUnwrap(workspace.virtualDisplay.repairedLayout)
        system.metadataAvailable = false
        XCTAssertThrowsError(try workspace.virtualDisplay.remove(keeping: repaired))
        system.metadataAvailable = true
        system.inventoryUnavailable = true
        XCTAssertThrowsError(try workspace.virtualDisplay.remove(keeping: repaired))
        system.inventoryUnavailable = false
        workspace.refresh()
        workspace.removeVirtualDisplay(keeping: repaired)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(system.events, ["mirror", "restore", "restore", "release"])
        XCTAssertFalse(system.online)
        XCTAssertEqual(releases, [true])
    }

    func test_RepairedLayoutRequiresAnIndependentScreenAndAnotherMainDesktop() async {
        await workspace.createVirtualDisplay(request)
        workspace.mirror(41, source: 42)
        workspace.confirmConfiguration()
        system.ignoreConfiguration = true
        workspace.removeVirtualDisplay()
        XCTAssertNil(workspace.virtualDisplay.repairedLayout)
        system.mirrored = false
        system.noMain = true
        workspace.refresh()
        XCTAssertNil(workspace.virtualDisplay.repairedLayout)
        system.noMain = false
        system.virtualMirrorsPhysical = true
        workspace.refresh()
        XCTAssertNil(workspace.virtualDisplay.repairedLayout)
        system.virtualMirrorsPhysical = false
        system.virtualIdentity = "different-screen"
        workspace.refresh()
        XCTAssertNil(workspace.virtualDisplay.repairedLayout)
        system.virtualIdentity = "virtual"
        workspace.refresh()
        XCTAssertNotNil(workspace.virtualDisplay.repairedLayout)
        XCTAssertEqual(system.events, ["mirror", "restore"])
    }

    func test_CancelledCreationRecoversAutoMirroredDesktopBeforeRelease() async {
        system.wrongPixelSize = true
        system.autoMirror = true
        let creation = Task { await workspace.createVirtualDisplay(request) }
        for _ in 0..<100 where !system.online { await Task.yield() }
        XCTAssertTrue(system.online)
        creation.cancel()
        await creation.value
        XCTAssertEqual(system.events, ["restore", "release"])
        XCTAssertFalse(system.online)
    }

    func test_QuitWhileMirroredNeverTargetsAReplacementPhysicalDisplay() async {
        await workspace.createVirtualDisplay(request)
        workspace.mirror(41, source: 42)
        workspace.confirmConfiguration()
        system.physicalIdentity = "replacement-panel"
        XCTAssertFalse(workspace.prepareForTermination())
        XCTAssertEqual(system.events, ["mirror"])
        XCTAssertTrue(system.online)
        system.physicalIdentity = "panel"
        XCTAssertTrue(workspace.prepareForTermination())
        XCTAssertEqual(system.events, ["mirror", "restore", "release"])
    }

    func test_MissingOriginalModeRetainsScreenForRecovery() async {
        await workspace.createVirtualDisplay(request)
        workspace.mirror(41, source: 42)
        workspace.confirmConfiguration()
        system.modeUnavailable = true
        workspace.removeVirtualDisplay()
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertEqual(system.events, ["mirror"])
        XCTAssertTrue(system.online)
        system.modeUnavailable = false
        workspace.removeVirtualDisplay()
        XCTAssertEqual(system.events, ["mirror", "restore", "release"])
    }
}

@MainActor
private final class VirtualTestDriver: NSObject, NativeVirtualScreen {
    static weak var system: VirtualTestSystem?
    static var isAvailable: Bool { system?.available == true }
    static func screen(named name: String, width: UInt32, height: UInt32, refreshRate: UInt32)
        -> Self?
    {
        guard let system else { return nil }
        system.creations += 1
        guard !system.rejectCreation else { return nil }
        system.name = name
        system.refreshRate = Double(refreshRate)
        system.online = true
        system.mirrored = system.autoMirror
        return Self()
    }
    var displayID: CGDirectDisplayID { Self.system?.invalidID == true ? 41 : 42 }
    var isOnline: Bool { Self.system?.online == true && Self.system?.metadataAvailable == true }
    func invalidate() {
        Self.system?.events.append("release")
        Self.system?.online = false
    }
}

@MainActor
private final class VirtualTestSystem: DisplayInventoryProviding, DisplayModeProviding,
    DisplayModeSwitching, DisplayConfigurationApplying, DisplayAppearanceManaging
{
    var available = true
    var rejectCreation = false
    var creations = 0
    var name = ""
    var physicalIdentity = "panel"
    var virtualIdentity = "virtual"
    var online = false
    var metadataAvailable = true
    var inventoryUnavailable = false
    var invalidID = false
    var noMain = false
    var virtualMirrorsPhysical = false
    var wrongPhysicalMode = false
    var allowPhysicalPreview = false
    var wrongPixelSize = false
    var refreshRate: Double? = 60
    var modeUnavailable = false
    var ignoreConfiguration = false
    var events: [String] = []
    var mirrored = false
    var autoMirror = false
    var partialRestore = false
    private var offset: CGFloat = 0

    func fetchDisplays() -> [DisplayInfo] {
        if inventoryUnavailable { return [] }
        let ids: [CGDirectDisplayID] = online ? [41, 42] : [41]
        return ids.compactMap { id in
            guard let mode = currentMode(for: id) else { return nil }
            let physical = id == 41
            return DisplayInfo(
                displayID: id, name: physical ? "Panel" : name,
                resolution: mode.pixelSize, currentPointSize: mode.pointSize,
                refreshRate: mode.refreshRate,
                colorSpaceName: nil, isMainDisplay: !noMain && physical != mirrored,
                isBuiltIn: false,
                brightness: 1, persistentID: physical ? physicalIdentity : virtualIdentity,
                bounds: CGRect(
                    x: physical ? offset : mirrored ? 0 : 1920, y: 0, width: 1920, height: 1080),
                mirrorSourceID: physical && mirrored
                    ? 42 : (!physical && virtualMirrorsPhysical ? 41 : 0))
        }
    }

    func currentMode(for displayID: CGDirectDisplayID) -> DisplayMode? {
        let points = CGSize(width: 1920, height: 1080)
        let hiDPI = displayID == 42 && !wrongPixelSize
        return DisplayMode(
            displayID: displayID, pointSize: points,
            pixelSize: hiDPI ? CGSize(width: 3840, height: 2160) : points,
            refreshRate: displayID == 42 ? refreshRate : (wrongPhysicalMode ? 30 : 60),
            isHiDPI: hiDPI)
    }

    func fetchModes(for displayID: CGDirectDisplayID) -> [DisplayMode] {
        if modeUnavailable { return [] }
        if displayID == 41 && (wrongPhysicalMode || allowPhysicalPreview) {
            let points = CGSize(width: 1920, height: 1080)
            return (allowPhysicalPreview ? [60.0, 30.0] : [60.0]).map { rate in
                DisplayMode(
                    displayID: 41, pointSize: points, pixelSize: points, refreshRate: rate,
                    isHiDPI: false)
            }
        }
        return [currentMode(for: displayID)].compactMap { $0 }
    }

    func apply(_ configuration: [DisplayConfiguration]) throws {
        try DisplayLayout.validate(configuration)
        let shouldMirror = configuration.contains { $0.mirrorSourceID == 42 }
        events.append(shouldMirror ? "mirror" : "restore")
        if allowPhysicalPreview {
            XCTAssertEqual(configuration.map(\.displayID), [41])
            wrongPhysicalMode = configuration.first?.mode.refreshRate == 30
        }
        if !ignoreConfiguration { mirrored = shouldMirror }
        offset = !shouldMirror && partialRestore ? 80 : 0
    }

    func apply(mode: DisplayMode) throws {
        guard allowPhysicalPreview, mode.displayID == 41 else {
            return XCTFail("Unexpected single-mode write")
        }
        events.append("preview")
        wrongPhysicalMode = mode.refreshRate == 30
    }
    func apply(_ appearance: DisplayAppearance, to displayID: CGDirectDisplayID) {}
    func reconcile(connectedIDs: Set<CGDirectDisplayID>) {}
    func reset() {}
}
