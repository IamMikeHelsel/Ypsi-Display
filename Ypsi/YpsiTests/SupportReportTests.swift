import CoreGraphics
import Foundation
import XCTest

@testable import Ypsi

@MainActor
final class SupportReportTests: XCTestCase {
    private let suite = "Ypsi.SupportReportTests.\(UUID().uuidString)"
    private var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        ReportVirtualDriver.desk = nil
        defaults.removePersistentDomain(forName: suite)
    }

    private func makeWorkspace(
        desk: ReportDesk,
        transport: any DDCTransport = SpyDDCTransport(),
        virtualDriver: NativeVirtualScreen.Type? = nil
    ) -> DisplayWorkspace {
        DisplayWorkspace(
            provider: desk,
            modes: desk,
            switcher: desk,
            configurationService: desk,
            appearanceService: desk,
            preferenceStore: WorkspacePreferenceStore(defaults: defaults),
            favoritesStore: UserDefaultsDisplayFavoriteStore(
                defaults: defaults, identity: { "report-\($0)" }),
            virtualDriver: virtualDriver,
            hardwareTransport: transport,
            enableIntegrations: false
        )
    }

    func test_SupportReportIsDeterministicWithInjectedEnvironmentAndArchitectures() {
        XCTAssertTrue(
            ["arm64", "x86_64", "unknown"].contains(SupportReport.Environment.currentArchitecture)
        )
        XCTAssertEqual(SupportReport.sanitizeColorSpace("Display P3"), "Display P3")
        XCTAssertEqual(SupportReport.sanitizeColorSpace("sRGB"), "sRGB")
        XCTAssertEqual(SupportReport.sanitizeColorSpace("Color LCD"), "Color LCD")
        XCTAssertEqual(
            SupportReport.sanitizeColorSpace("sRGB IEC61966-2.1"), "sRGB IEC61966-2.1"
        )
        XCTAssertEqual(SupportReport.sanitizeColorSpace("Rec. 709"), "Rec. 709")
        XCTAssertEqual(SupportReport.sanitizeColorSpace("Adobe RGB (1998)"), "Adobe RGB (1998)")
        XCTAssertEqual(SupportReport.sanitizeColorSpace("P3"), "P3")
        XCTAssertEqual(SupportReport.sanitizeColorSpace(nil), "Not reported")
        XCTAssertEqual(SupportReport.sanitizeColorSpace("   \n\t "), "Not reported")
        XCTAssertEqual(
            SupportReport.sanitizeColorSpace("Display P3 - Jane SN9988"),
            "Custom / monitor profile"
        )

        let probed: [DDCControl: Bool] = [
            .input: true,
            .volume: false,
            .mute: true,
            .contrast: true,
            .brightness: false,
        ]
        for arch in ["arm64", "x86_64", "unknown"] {
            let environment = SupportReport.Environment(
                appBuildLabel: "Ypsi 1.2.3 (build 45)",
                osVersion: "Version 26.2 (Build 25C1)",
                architecture: arch
            )
            let snapshot = SupportReport.Snapshot(
                environment: environment,
                savedSetupCount: 1,
                virtualDisplayActive: true,
                linkAppearance: true,
                brightnessShortcutsEnabled: true,
                previewShortcutsEnabled: false,
                hasPendingChange: false,
                hasInterruptedPreview: true,
                displays: [
                    SupportReport.DisplayEntry(
                        index: 1,
                        kind: .external,
                        role: .main,
                        pointWidth: 2560,
                        pointHeight: 1440,
                        pixelWidth: 5120,
                        pixelHeight: 2880,
                        uiScale: 2.0,
                        refreshRate: 59.94,
                        availableModeCount: 6,
                        colorSpace: "Display P3",
                        potentialHDRHeadroom: 1.5,
                        hasStableIdentity: true,
                        restoreOnConnect: true,
                        appearance: DisplayAppearance(brightness: 0.75, warmth: 0.55),
                        hardwareControls: .probed(probed)
                    ),
                    SupportReport.DisplayEntry(
                        index: 2,
                        kind: .virtual,
                        role: .mirrored(sourceIndex: 1),
                        pointWidth: 1600,
                        pointHeight: 900,
                        pixelWidth: 3200,
                        pixelHeight: 1800,
                        uiScale: 2.0,
                        refreshRate: 60.0,
                        availableModeCount: 1,
                        colorSpace: "Not reported",
                        potentialHDRHeadroom: 1.0,
                        hasStableIdentity: false,
                        restoreOnConnect: false,
                        appearance: DisplayAppearance(),
                        hardwareControls: .notApplicableVirtual
                    ),
                ]
            )
            let report = SupportReport(snapshot: snapshot)
            let text = report.formattedText
            XCTAssertEqual(text, report.formattedText)
            XCTAssertTrue(text.contains("App: Ypsi 1.2.3 (build 45)"))
            XCTAssertTrue(text.contains("macOS: Version 26.2 (Build 25C1)"))
            XCTAssertTrue(text.contains("Architecture: \(arch)"))
            XCTAssertTrue(text.contains("1 saved setup, virtual display active"))
            XCTAssertTrue(text.contains("2560 × 1440 pt · 5120 × 2880 px · 2.0×"))
            XCTAssertTrue(text.contains("Refresh: 59.94 Hz"))
            XCTAssertTrue(text.contains("HDR headroom: 1.5×"))
            XCTAssertTrue(text.contains("75% brightness, 55% warmth"))
            let expectedControls =
                "Monitor controls: probed (backlight: unavailable, contrast: available, "
                + "volume: unavailable, mute: available, input: available)"
            XCTAssertTrue(text.contains(expectedControls), text)
            XCTAssertTrue(text.contains("Display 2 (Virtual (Ypsi), mirrored from Display 1)"))
            XCTAssertTrue(text.contains("Monitor controls: not applicable (virtual)"))
        }
    }

    func test_SupportReportRedactsAllSensitiveIdentifiersAndPersonalData() async throws {
        let desk = ReportDesk(displays: [
            DisplayInfo(
                displayID: 987_654,
                name: "Jane's Private Monitor",
                resolution: CGSize(width: 5120, height: 2880),
                currentPointSize: CGSize(width: 2560, height: 1440),
                refreshRate: 60,
                colorSpaceName: "Display P3 - Jane SN9988\nINJECTED-COLOR",
                isMainDisplay: true,
                isBuiltIn: false,
                brightness: 1,
                persistentID: "SERIAL-SECRET-ALPHA-001",
                bounds: CGRect(x: 0, y: 0, width: 2560, height: 1440)
            ),
            DisplayInfo(
                displayID: 444_555,
                name: "Secret Laptop Name",
                resolution: CGSize(width: 3456, height: 2234),
                currentPointSize: CGSize(width: 1728, height: 1117),
                refreshRate: 120,
                colorSpaceName: "Color LCD",
                isMainDisplay: false,
                isBuiltIn: true,
                brightness: 1,
                persistentID: "SERIAL-SECRET-BETA-002",
                bounds: CGRect(x: 2560, y: 0, width: 1728, height: 1117)
            ),
        ])
        ReportVirtualDriver.desk = desk
        let workspace = makeWorkspace(desk: desk, virtualDriver: ReportVirtualDriver.self)
        defer { workspace.shutdown() }

        workspace.saveSetup(named: "Jane's Home Office Setup")
        let request = try VirtualDisplayRequest(
            name: "Ypsi Virtual Canary", width: 1600, height: 900)
        await workspace.createVirtualDisplay(request)
        XCTAssertNotNil(workspace.virtualDisplay.displayID)

        let env = SupportReport.Environment(
            appBuildLabel: "Ypsi 1.0\nINJECTED-APP",
            osVersion: "Version 26.0\nINJECTED-OS",
            architecture: "arm64"
        )
        let text = workspace.supportReport(environment: env).formattedText

        XCTAssertTrue(text.contains("Displays: 3 connected"), text)
        XCTAssertTrue(text.contains("Custom / monitor profile"), text)
        XCTAssertTrue(text.contains("Virtual (Ypsi)"), text)
        XCTAssertTrue(text.contains("Monitor controls: not applicable (virtual)"), text)
        XCTAssertTrue(text.contains("Monitor controls: not applicable (built-in)"), text)

        let canaries = [
            "987654",
            "444555",
            "777888",
            "SERIAL-SECRET-ALPHA-001",
            "SERIAL-SECRET-BETA-002",
            "VIRTUAL-SECRET-GAMMA-003",
            "Jane's Private Monitor",
            "Secret Laptop Name",
            "Jane's Home Office Setup",
            "Ypsi Virtual Canary",
            "SN9988",
            "INJECTED-COLOR",
        ]
        for canary in canaries {
            XCTAssertFalse(text.contains(canary), "Leaked \(canary) in:\n\(text)")
        }
        let user = NSUserName()
        if user.count >= 3 {
            XCTAssertFalse(text.contains(user), "Leaked username in:\n\(text)")
        }
        let home = NSHomeDirectory()
        if !home.isEmpty {
            XCTAssertFalse(text.contains(home), "Leaked home directory in:\n\(text)")
        }
        XCTAssertFalse(text.contains("\nINJECTED-APP"))
        XCTAssertFalse(text.contains("\nINJECTED-OS"))
    }

    func test_SupportReportDoesNotProbeHardwareOrMutateWorkspace() async throws {
        let desk = ReportDesk()
        let spy = SpyDDCTransport(failing: [.volume, .mute])
        let workspace = makeWorkspace(desk: desk, transport: spy)
        defer { workspace.shutdown() }

        let env = SupportReport.Environment(
            appBuildLabel: "Ypsi 1.2.0 (build 10)",
            osVersion: "Version 26.1",
            architecture: "arm64"
        )
        let setupsBefore = workspace.setups
        let appearancesBefore = workspace.appearances

        let initialText = workspace.supportReport(environment: env).formattedText
        let initialCounts = await spy.counts()
        XCTAssertEqual(initialCounts.reads, 0)
        XCTAssertEqual(initialCounts.writes, 0)
        XCTAssertTrue(initialText.contains("Monitor controls: not checked"), initialText)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertNil(workspace.statusMessage)
        XCTAssertEqual(workspace.setups, setupsBefore)
        XCTAssertEqual(workspace.appearances, appearancesBefore)

        let hardware = try XCTUnwrap(workspace.hardwareController(for: desk.displays[0]))
        await hardware.refresh()
        let afterProbe = await spy.counts()
        XCTAssertGreaterThan(afterProbe.reads, 0)

        let probedText = workspace.supportReport(environment: env).formattedText
        let afterReport = await spy.counts()
        XCTAssertEqual(afterReport.reads, afterProbe.reads)
        XCTAssertEqual(afterReport.writes, 0)
        let expectedControls =
            "Monitor controls: probed (backlight: available, contrast: available, "
            + "volume: unavailable, mute: unavailable, input: available)"
        XCTAssertTrue(probedText.contains(expectedControls), probedText)
        XCTAssertTrue(probedText.contains("Monitor controls: not applicable (built-in)"))
    }

    func test_SupportReportHandlesEmptyInventoryAndUnstableIdentity() {
        let desk = ReportDesk(displays: [])
        let workspace = makeWorkspace(desk: desk)
        defer { workspace.shutdown() }

        let env = SupportReport.Environment(
            appBuildLabel: "Ypsi 1.2.0 (build 10)",
            osVersion: "Version 26.1",
            architecture: "x86_64"
        )
        let emptyText = workspace.supportReport(environment: env).formattedText
        XCTAssertTrue(emptyText.contains("Displays: 0 connected"), emptyText)
        XCTAssertFalse(emptyText.contains("Display 1"))

        desk.displays = [
            DisplayInfo(
                displayID: 301,
                name: "Unknown Monitor",
                resolution: CGSize(width: 1920, height: 1080),
                currentPointSize: CGSize(width: 1920, height: 1080),
                refreshRate: nil,
                colorSpaceName: nil,
                isMainDisplay: true,
                isBuiltIn: false,
                brightness: 1,
                persistentID: "",
                bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
            )
        ]
        workspace.refresh()
        let unstableText = workspace.supportReport(environment: env).formattedText
        XCTAssertTrue(unstableText.contains("Identity: stable (no)"), unstableText)
        XCTAssertTrue(unstableText.contains("Refresh: Not reported"), unstableText)
        XCTAssertTrue(unstableText.contains("Color space: Not reported"), unstableText)
        XCTAssertTrue(unstableText.contains("Monitor controls: unavailable"), unstableText)
        XCTAssertFalse(unstableText.contains("session-"), unstableText)

        desk.displays = [
            DisplayInfo(
                displayID: 301,
                name: "First Dup",
                resolution: CGSize(width: 1920, height: 1080),
                currentPointSize: CGSize(width: 1920, height: 1080),
                refreshRate: 60,
                colorSpaceName: "sRGB",
                isMainDisplay: true,
                isBuiltIn: false,
                brightness: 1,
                persistentID: "DUP-SECRET",
                bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
            ),
            DisplayInfo(
                displayID: 302,
                name: "Second Dup",
                resolution: CGSize(width: 1920, height: 1080),
                currentPointSize: CGSize(width: 1920, height: 1080),
                refreshRate: 60,
                colorSpaceName: "sRGB",
                isMainDisplay: false,
                isBuiltIn: false,
                brightness: 1,
                persistentID: "DUP-SECRET",
                bounds: CGRect(x: 1920, y: 0, width: 1920, height: 1080),
                mirrorSourceID: 999
            ),
        ]
        workspace.refresh()
        let dupText = workspace.supportReport(environment: env).formattedText
        XCTAssertFalse(dupText.contains("DUP-SECRET"), dupText)
        XCTAssertTrue(dupText.contains("Display 2 (External, mirrored)"), dupText)
        XCTAssertEqual(dupText.components(separatedBy: "Identity: stable (no)").count - 1, 2)

        let nonFiniteSnapshot = SupportReport.Snapshot(
            environment: env,
            savedSetupCount: 0,
            virtualDisplayActive: false,
            linkAppearance: false,
            brightnessShortcutsEnabled: false,
            previewShortcutsEnabled: false,
            hasPendingChange: false,
            hasInterruptedPreview: false,
            displays: [
                SupportReport.DisplayEntry(
                    index: 1,
                    kind: .external,
                    role: .mirrored(sourceIndex: nil),
                    pointWidth: 1920,
                    pointHeight: 1080,
                    pixelWidth: 1920,
                    pixelHeight: 1080,
                    uiScale: .nan,
                    refreshRate: .infinity,
                    availableModeCount: nil,
                    colorSpace: "Not reported",
                    potentialHDRHeadroom: -.infinity,
                    hasStableIdentity: false,
                    restoreOnConnect: false,
                    appearance: DisplayAppearance(),
                    hardwareControls: .unavailable
                )
            ]
        )
        let nonFiniteText = SupportReport(snapshot: nonFiniteSnapshot).formattedText
        XCTAssertTrue(nonFiniteText.contains("1.0×"), nonFiniteText)
        XCTAssertTrue(nonFiniteText.contains("Refresh: Not reported"), nonFiniteText)
        XCTAssertTrue(nonFiniteText.contains("Available modes: unavailable"), nonFiniteText)
        XCTAssertFalse(nonFiniteText.lowercased().contains("nan"), nonFiniteText)
        XCTAssertFalse(nonFiniteText.lowercased().contains("inf"), nonFiniteText)
    }
}

private actor SpyDDCTransport: DDCTransport {
    private let failing: Set<DDCControl>
    private var readCount = 0
    private var writeCount = 0

    init(failing: Set<DDCControl> = []) {
        self.failing = failing
    }

    func read(_ control: DDCControl, target: DDCDisplayTarget) async throws -> DDCReading {
        readCount += 1
        if failing.contains(control) { throw DDCError.unsupportedControl }
        return control == .mute
            ? DDCReading(current: 2, maximum: 2)
            : DDCReading(current: 50, maximum: 100)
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
private final class ReportVirtualDriver: NSObject, NativeVirtualScreen {
    static weak var desk: ReportDesk?
    static var isAvailable: Bool { desk != nil }
    private var active = false

    static func screen(named name: String, width: UInt32, height: UInt32, refreshRate: UInt32)
        -> Self?
    {
        guard let desk else { return nil }
        let driver = Self()
        driver.active = true
        desk.displays.append(
            DisplayInfo(
                displayID: 777_888,
                name: name,
                resolution: CGSize(width: Int(width) * 2, height: Int(height) * 2),
                currentPointSize: CGSize(width: Int(width), height: Int(height)),
                refreshRate: Double(refreshRate),
                colorSpaceName: "sRGB",
                isMainDisplay: false,
                isBuiltIn: false,
                brightness: 1,
                persistentID: "VIRTUAL-SECRET-GAMMA-003",
                bounds: CGRect(x: 4288, y: 0, width: Int(width), height: Int(height))
            )
        )
        return driver
    }

    var displayID: CGDirectDisplayID { 777_888 }
    var isOnline: Bool {
        active && Self.desk?.displays.contains(where: { $0.id == 777_888 }) == true
    }

    func invalidate() {
        active = false
        Self.desk?.displays.removeAll { $0.id == 777_888 }
    }
}

@MainActor
private final class ReportDesk: DisplayInventoryProviding, DisplayModeProviding,
    DisplayModeSwitching, DisplayConfigurationApplying, DisplayAppearanceManaging
{
    var displays: [DisplayInfo]

    init(displays: [DisplayInfo]? = nil) {
        self.displays =
            displays ?? [
                DisplayInfo(
                    displayID: 601,
                    name: "External Panel",
                    resolution: CGSize(width: 5120, height: 2880),
                    currentPointSize: CGSize(width: 2560, height: 1440),
                    refreshRate: 60,
                    colorSpaceName: "Display P3",
                    isMainDisplay: true,
                    isBuiltIn: false,
                    brightness: 1,
                    persistentID: "ext-panel",
                    bounds: CGRect(x: 0, y: 0, width: 2560, height: 1440)
                ),
                DisplayInfo(
                    displayID: 602,
                    name: "Built-in Panel",
                    resolution: CGSize(width: 3456, height: 2234),
                    currentPointSize: CGSize(width: 1728, height: 1117),
                    refreshRate: 120,
                    colorSpaceName: "Color LCD",
                    isMainDisplay: false,
                    isBuiltIn: true,
                    brightness: 1,
                    persistentID: "builtin-panel",
                    bounds: CGRect(x: 2560, y: 0, width: 1728, height: 1117)
                ),
            ]
    }

    func fetchDisplays() -> [DisplayInfo] { displays }
    func validatedDisplays() throws -> [DisplayInfo] { displays }

    func fetchModes(for displayID: CGDirectDisplayID) -> [DisplayMode] {
        guard let display = displays.first(where: { $0.id == displayID }) else { return [] }
        return [
            DisplayMode(
                displayID: displayID,
                pointSize: display.currentPointSize,
                pixelSize: display.resolution,
                refreshRate: display.refreshRate,
                isHiDPI: display.uiScale > 1
            )
        ]
    }

    func currentMode(for displayID: CGDirectDisplayID) -> DisplayMode? {
        fetchModes(for: displayID).first
    }

    func apply(mode: DisplayMode) throws { XCTFail("Unexpected mode write") }
    func apply(_ configuration: [DisplayConfiguration]) throws {}
    func apply(_ appearance: DisplayAppearance, to displayID: CGDirectDisplayID) {}
    func reconcile(connectedIDs: Set<CGDirectDisplayID>) {}
    func reset() {}
}
