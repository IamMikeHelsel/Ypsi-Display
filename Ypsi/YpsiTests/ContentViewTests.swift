import AppKit
import ServiceManagement
import XCTest

@testable import Ypsi

final class ContentViewTests: XCTestCase {
    @MainActor
    func test_DisplayOverlaysStayVisibleWhenYpsiLosesFocusOrIsHidden() {
        let frame = NSRect(x: 0, y: 0, width: 320, height: 120)
        // Construct the real panels without ordering them onto a user's desktop.
        for panel in [AppearancePanel(frame: frame), NSPanel(displayOverlayFrame: frame)] {
            defer { panel.close() }
            XCTAssertFalse(panel.isVisible)
            XCTAssertFalse(panel.hidesOnDeactivate)
            XCTAssertFalse(panel.canHide)
            XCTAssertTrue(panel.ignoresMouseEvents)
            XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        }
    }

    @MainActor
    func test_LoginApprovalRefreshesOnActivationWithoutRegisteringTwice() {
        let service = TestLoginItem()
        let notifications = NotificationCenter()
        let login = LoginLaunchSettings(service: service, notifications: notifications)
        XCTAssertFalse(login.registered)
        XCTAssertTrue(service.requests.isEmpty)
        login.setRegistered(true)
        XCTAssertTrue(login.registered)
        XCTAssertTrue(login.needsApproval)
        login.setRegistered(true)
        XCTAssertEqual(service.requests, [true])

        service.status = .enabled
        notifications.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        XCTAssertTrue(login.registered)
        XCTAssertFalse(login.needsApproval)
        service.status = .requiresApproval
        notifications.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        XCTAssertTrue(login.needsApproval)
        login.setRegistered(false)
        XCTAssertFalse(login.registered)
        XCTAssertFalse(login.needsApproval)
        XCTAssertEqual(service.requests, [true, false])
    }

    @MainActor
    func test_FailedLoginUpdateReflectsActualStateAndRetryClearsError() {
        let service = TestLoginItem()
        let login = LoginLaunchSettings(service: service, notifications: NotificationCenter())
        service.rejectRegistration = true
        login.setRegistered(true)
        XCTAssertFalse(login.registered)
        XCTAssertFalse(login.needsApproval)
        XCTAssertNotNil(login.errorMessage)
        service.rejectRegistration = false
        login.setRegistered(true)
        XCTAssertTrue(login.needsApproval)
        XCTAssertNil(login.errorMessage)
        XCTAssertEqual(service.requests, [true, true])
    }

    func test_SettingsIdentifyTheInstalledBuildAndPublicReleaseHistory() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        let version = try XCTUnwrap(info["CFBundleShortVersionString"] as? String)
        let build = try XCTUnwrap(info["CFBundleVersion"] as? String)
        XCTAssertEqual(AppConfiguration.buildLabel(), "Ypsi \(version) (build \(build))")
        XCTAssertEqual(
            AppConfiguration.releaseHistoryURL?.absoluteString,
            "https://github.com/IamMikeHelsel/Ypsi-Display/releases")
    }

    func test_BuildLabelKeepsAvailableMetadataAndOmitsEmptyValues() {
        XCTAssertEqual(
            AppConfiguration.buildLabel(info: [
                "CFBundleShortVersionString": " 2.1.0 ", "CFBundleVersion": " 37\n",
            ]), "Ypsi 2.1.0 (build 37)")
        XCTAssertEqual(
            AppConfiguration.buildLabel(info: [
                "CFBundleShortVersionString": "2.1.0", "CFBundleVersion": " ",
            ]), "Ypsi 2.1.0")
        XCTAssertEqual(
            AppConfiguration.buildLabel(info: ["CFBundleVersion": "37"]), "Ypsi build 37")
        XCTAssertEqual(AppConfiguration.buildLabel(info: [:]), "Ypsi · Version unavailable")
    }

    func testSupportedPlatformIsMac() {
        XCTAssertEqual(AppConfiguration.supportedPlatform, .macOS)
    }

    func testMinimumSupportedOSIsMacOS26() {
        XCTAssertEqual(AppConfiguration.minimumSupportedOS.majorVersion, 26)
        XCTAssertEqual(AppConfiguration.minimumSupportedOS.minorVersion, 0)
    }

    func testIsSupportedRejectsOlderMajorVersions() {
        let legacyVersion = OperatingSystemVersion(
            majorVersion: 25, minorVersion: 6, patchVersion: 0)
        XCTAssertFalse(AppConfiguration.isSupported(legacyVersion))
    }

    func testIsSupportedAcceptsNewerPatchVersions() {
        let newVersion = OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 1)
        XCTAssertTrue(AppConfiguration.isSupported(newVersion))
    }

    private func makeMode(_ width: Int, flags: UInt32 = 0, rate: Double = 60) -> DisplayMode {
        DisplayMode(
            displayID: 1, pointSize: CGSize(width: width, height: width * 9 / 16),
            pixelSize: CGSize(width: width * 2, height: width * 9 / 8),
            refreshRate: rate, isHiDPI: true, ioFlags: flags)
    }

    func test_ScaleDraftCommitsOnlyOnceAndRejectsReplacedModeList() {
        let groups = [1280, 1920, 2560].map { width in
            let mode = makeMode(width)
            return DisplayModeGroup(
                key: .init(pointWidth: width, pointHeight: width * 9 / 16), modes: [mode],
                primaryMode: mode)
        }
        var draft = ScaleDraft()
        draft.update(0.9, in: groups)
        draft.update(1.7, in: groups)
        XCTAssertEqual(draft.finish(in: groups), 2)
        XCTAssertNil(draft.finish(in: groups))
        draft.update(1.0, in: groups)
        XCTAssertNil(draft.finish(in: Array(groups.dropFirst())))
    }

    func test_ModeSearchAcceptsPlainTextPixelAndRefreshQueries() {
        let mode = makeMode(1920)
        for term in ["1920x1080", "1920 × 1080", "3840 X 2160", "60Hz", "hidpi", "4K"] {
            XCTAssertTrue(mode.matchesSearch(term), term)
        }
        XCTAssertFalse(mode.matchesSearch("59.94 Hz"))
        XCTAssertFalse(mode.matchesSearch("2560x1440"))
    }

    func test_IdenticalModesPreferActiveOrFavoriteAndKeepFractionalRates() {
        let first = makeMode(1920)
        let saved = makeMode(1920, flags: 1)
        let active = makeMode(1920, flags: 2)
        let fractional = makeMode(1920, rate: 59.94)
        let modes = [first, saved, active, fractional]
        XCTAssertEqual(
            DisplayMode.distinctChoices(modes, currentID: active.id, favoriteIDs: [saved.id]),
            [active, fractional])
        XCTAssertEqual(
            DisplayMode.distinctChoices(modes, currentID: nil, favoriteIDs: [saved.id]),
            [saved, fractional])
    }

    @MainActor
    func test_OfflineNoticesMatchProjectFilesExactly() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for (file, notice) in [
            ("EULA.txt", NoticeDisclosure.hardware), ("LICENSE", NoticeDisclosure.license),
        ] {
            let text = try XCTUnwrap(notice.text, file)
            XCTAssertFalse(text.isEmpty, file)
            XCTAssertEqual(
                Data(text.utf8), try Data(contentsOf: root.appendingPathComponent(file)), file)
        }
    }

    @MainActor
    func test_WorkspaceArtworkShipsInHostBundle() throws {
        let image = try XCTUnwrap(TwilightArtwork.source)
        XCTAssertGreaterThan(image.size.width, image.size.height)
    }
}

@MainActor
private final class TestLoginItem: LoginItemService {
    var status = SMAppService.Status.notRegistered
    var rejectRegistration = false
    var requests: [Bool] = []

    func register() throws {
        requests.append(true)
        if rejectRegistration { throw CocoaError(.fileWriteNoPermission) }
        status = .requiresApproval
    }

    func unregister() throws {
        requests.append(false)
        status = .notRegistered
    }
}
