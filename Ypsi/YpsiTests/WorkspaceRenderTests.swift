import AppKit
import SwiftUI
import Vision
import XCTest

@testable import Ypsi

/// Render real SwiftUI/AppKit controls in an offscreen window. Only the hosted
/// view is captured. No desktop capture permissions or real display writes.
@MainActor
final class WorkspaceRenderTests: XCTestCase {
    private let suite = "Ypsi.RenderTests.\(UUID().uuidString)"
    private var workspace: DisplayWorkspace!

    override func setUp() async throws {
        let desk = RenderDesk()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        workspace = DisplayWorkspace(
            provider: desk, modes: desk, switcher: desk,
            configurationService: desk, appearanceService: desk,
            preferenceStore: WorkspacePreferenceStore(defaults: defaults),
            favoritesStore: UserDefaultsDisplayFavoriteStore(
                defaults: defaults, identity: { "synthetic-\($0)" }),
            virtualDriver: nil, enableIntegrations: false)
        workspace.setBrightness(0.78, for: 701)
        workspace.setWarmth(0.24, for: 701)
        let selected = try XCTUnwrap(workspace.selectedDisplay)
        let controller = try XCTUnwrap(workspace.controller(for: selected))
        controller.toggleFavorite(mode: try XCTUnwrap(controller.currentMode))
    }

    override func tearDown() async throws {
        workspace.shutdown()
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    func test_QuickControlsFitAndExposeCurrentDisplay() async throws {
        for dark in [false, true] {
            let view = QuickControls(workspace: workspace, page: .constant(.display))
            let result = try await snapshot(view, named: "QuickControls", dark: dark)
            XCTAssertEqual(result.size.width, 368, accuracy: 1)
            XCTAssertTrue((240...480).contains(result.size.height))
            XCTAssertTrue(result.labels.contains("Studio Display"), result.labels)
            XCTAssertTrue(result.labels.contains("Brightness"), result.labels)
            XCTAssertFalse(result.labels.contains("Setups"), result.labels)
            XCTAssertFalse(result.labels.contains("Refresh rate"), result.labels)
            XCTAssertTrue(result.labels.contains("Open workspace"), result.labels)
        }
    }

    func test_WorkspaceDisplaysBothScreensAndAppearanceControls() async throws {
        let size = CGSize(width: 854, height: 720)
        let view = ContentView(workspace: workspace, page: .constant(.display))
            .frame(width: size.width, height: size.height)
        let result = try await snapshot(view, named: "Workspace", dark: false)
        XCTAssertEqual(result.size, size)
        XCTAssertTrue(result.labels.contains("Studio Display"), result.labels)
        XCTAssertTrue(result.labels.contains("MacBook Pro"), result.labels)
        XCTAssertTrue(result.labels.contains("Warmth"), result.labels)
        XCTAssertTrue(result.labels.contains("Resolution"), result.labels)
        XCTAssertFalse(result.labels.contains("Check controls"), result.labels)
    }

    func test_SettingsRenderShowsCopySupportReportAndNoRawIdentity() async throws {
        let size = CGSize(width: 854, height: 1200)
        let view = ContentView(workspace: workspace, page: .constant(.settings))
            .frame(width: size.width, height: size.height)
        let result = try await snapshot(view, named: "Settings", dark: false)
        XCTAssertEqual(result.size, size)
        XCTAssertTrue(result.labels.contains("Copy support report"), result.labels)
        XCTAssertFalse(result.labels.contains("studio"), result.labels)
        XCTAssertFalse(result.labels.contains("laptop"), result.labels)
    }

    private func snapshot<V: View>(_ view: V, named name: String, dark: Bool) async throws
        -> (size: CGSize, labels: String)
    {
        let content = view.background(Color(nsColor: .windowBackgroundColor))
            .environment(\.appearsActive, true)
            .environment(\.colorScheme, dark ? .dark : .light)
        let root = NSHostingView(rootView: content)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: root.fittingSize),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = root
        defer { window.contentView = nil }
        root.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
        root.layoutSubtreeIfNeeded()
        // The glass sidebar needs WindowServer to composite its selection.
        // Use the opaque AppKit highlight for this offscreen rendering only.
        useOpaqueSelection(in: root)
        let rep = try XCTUnwrap(root.bitmapImageRepForCachingDisplay(in: root.bounds))
        root.cacheDisplay(in: root.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name + (dark ? "-Dark.png" : "-Light.png")
        attachment.lifetime = .keepAlways
        add(attachment)
        // Read visible labels from the rendered pixels, including SwiftUI text
        // that does not appear as an individual NSTextField in the view tree.
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage: XCTUnwrap(rep.cgImage)).perform([request])
        let labels =
            request.results?.compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: " ") ?? ""
        return (root.bounds.size, labels)
    }

    private func useOpaqueSelection(in view: NSView) {
        if let row = view as? NSTableRowView, row.isSelected {
            row.selectionHighlightStyle = .regular
            for effect in row.subviews where effect is NSVisualEffectView { effect.isHidden = true }
        }
        for child in view.subviews { useOpaqueSelection(in: child) }
    }
}

@MainActor
private final class RenderDesk: DisplayInventoryProviding, DisplayModeProviding,
    DisplayModeSwitching, DisplayConfigurationApplying, DisplayAppearanceManaging
{
    func fetchDisplays() -> [DisplayInfo] {
        [
            DisplayInfo(
                displayID: 701, name: "Studio Display",
                resolution: CGSize(width: 5120, height: 2880),
                currentPointSize: CGSize(width: 2560, height: 1440), refreshRate: 60,
                colorSpaceName: "Display P3", isMainDisplay: true, isBuiltIn: false,
                brightness: 1, persistentID: "studio",
                bounds: CGRect(x: 0, y: 0, width: 2560, height: 1440)),
            DisplayInfo(
                displayID: 702, name: "MacBook Pro", resolution: CGSize(width: 3456, height: 2234),
                currentPointSize: CGSize(width: 1728, height: 1117), refreshRate: 120,
                colorSpaceName: "Display P3", isMainDisplay: false, isBuiltIn: true,
                brightness: 1, persistentID: "laptop",
                bounds: CGRect(x: 2560, y: 323, width: 1728, height: 1117)),
        ]
    }

    func fetchModes(for displayID: CGDirectDisplayID) -> [DisplayMode] {
        let sizes =
            displayID == 701
            ? [(1920, 1080), (2240, 1260), (2560, 1440), (2880, 1620), (3200, 1800)]
            : [(1728, 1117)]
        return sizes.map { width, height in
            DisplayMode(
                displayID: displayID, pointSize: CGSize(width: width, height: height),
                pixelSize: CGSize(width: width * 2, height: height * 2),
                refreshRate: displayID == 701 ? 60 : 120, isHiDPI: true)
        }
    }

    func currentMode(for displayID: CGDirectDisplayID) -> DisplayMode? {
        fetchModes(for: displayID).first { $0.pointSize.width == (displayID == 701 ? 2560 : 1728) }
    }

    func apply(_ configuration: [DisplayConfiguration]) throws {
        XCTFail("Unexpected configuration")
    }
    func apply(mode: DisplayMode) throws { XCTFail("Unexpected mode write") }
    func apply(_ appearance: DisplayAppearance, to displayID: CGDirectDisplayID) {}
    func reconcile(connectedIDs: Set<CGDirectDisplayID>) {}
    func reset() {}
}
