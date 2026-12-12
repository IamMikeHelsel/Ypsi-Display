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
        await workspace.createVirtualDisplay(request)
        var replacement = try XCTUnwrap(workspace.virtualDisplay.screen)
        replacement.persistentID = "other"
        XCTAssertFalse(workspace.virtualDisplay.owns(replacement))
        system.online = false
        workspace.refresh()
        XCTAssertNil(workspace.virtualDisplay.screen)
        XCTAssertNotNil(workspace.virtualDisplay.notice)
        XCTAssertEqual(system.events, ["release"])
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
        return Self()
    }
    var displayID: CGDirectDisplayID { 42 }
    var isOnline: Bool { Self.system?.online == true }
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
    var online = false
    var wrongPixelSize = false
    var refreshRate: Double? = 60
    var modeUnavailable = false
    var ignoreConfiguration = false
    var events: [String] = []
    private var mirrored = false

    func fetchDisplays() -> [DisplayInfo] {
        let ids: [CGDirectDisplayID] = online ? [41, 42] : [41]
        return ids.compactMap { id in
            guard let mode = currentMode(for: id) else { return nil }
            let physical = id == 41
            return DisplayInfo(
                displayID: id, name: physical ? "Panel" : name,
                resolution: mode.pixelSize, currentPointSize: mode.pointSize,
                refreshRate: mode.refreshRate,
                colorSpaceName: nil, isMainDisplay: physical != mirrored, isBuiltIn: false,
                brightness: 1, persistentID: physical ? physicalIdentity : "virtual",
                bounds: CGRect(x: physical || mirrored ? 0 : 1920, y: 0, width: 1920, height: 1080),
                mirrorSourceID: physical && mirrored ? 42 : 0)
        }
    }

    func currentMode(for displayID: CGDirectDisplayID) -> DisplayMode? {
        let points = CGSize(width: 1920, height: 1080)
        let hiDPI = displayID == 42 && !wrongPixelSize
        return DisplayMode(
            displayID: displayID, pointSize: points,
            pixelSize: hiDPI ? CGSize(width: 3840, height: 2160) : points,
            refreshRate: displayID == 42 ? refreshRate : 60, isHiDPI: hiDPI)
    }

    func fetchModes(for displayID: CGDirectDisplayID) -> [DisplayMode] {
        if modeUnavailable { return [] }
        return [currentMode(for: displayID)].compactMap { $0 }
    }

    func apply(_ configuration: [DisplayConfiguration]) throws {
        try DisplayLayout.validate(configuration)
        let shouldMirror = configuration.contains { $0.mirrorSourceID == 42 }
        events.append(shouldMirror ? "mirror" : "restore")
        if !ignoreConfiguration { mirrored = shouldMirror }
    }

    func apply(mode: DisplayMode) throws { XCTFail("Unexpected single-mode write") }
    func apply(_ appearance: DisplayAppearance, to displayID: CGDirectDisplayID) {}
    func reconcile(connectedIDs: Set<CGDirectDisplayID>) {}
    func reset() {}
}
