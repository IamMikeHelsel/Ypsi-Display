import AppKit
import CoreGraphics
import Foundation

@MainActor
protocol DisplayAppearanceManaging {
    func apply(_ appearance: DisplayAppearance, to displayID: CGDirectDisplayID)
    func reconcile(connectedIDs: Set<CGDirectDisplayID>)
    func reset()
}

@MainActor
protocol DisplayOverlay: AnyObject {
    func update(_ appearance: DisplayAppearance, frame: NSRect)
    func close()
}

/// Click-through overlays leave hardware backlight, calibration and Night Shift untouched.
@MainActor
final class SoftwareBrightnessManager: DisplayAppearanceManaging {
    private let visibleFrame: @MainActor (CGDirectDisplayID) -> NSRect?
    private let makeOverlay: @MainActor (NSRect) -> any DisplayOverlay
    private var overlayWindows: [CGDirectDisplayID: any DisplayOverlay] = [:]
    private var appearances: [CGDirectDisplayID: DisplayAppearance] = [:]

    init(
        visibleFrame: @escaping @MainActor (CGDirectDisplayID) -> NSRect? = { id in
            guard CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay else { return nil }
            return NSScreen.screens.first(where: { $0.displayID == id })?.frame
        },
        makeOverlay: @escaping @MainActor (NSRect) -> any DisplayOverlay = {
            AppearancePanel(frame: $0)
        }
    ) {
        self.visibleFrame = visibleFrame
        self.makeOverlay = makeOverlay
    }

    func apply(_ appearance: DisplayAppearance, to displayID: CGDirectDisplayID) {
        let appearance = appearance.normalized
        appearances[displayID] = appearance
        guard appearance != DisplayAppearance() else {
            overlayWindows.removeValue(forKey: displayID)?.close()
            appearances.removeValue(forKey: displayID)
            return
        }
        guard let frame = visibleFrame(displayID) else {
            // A mirror can remain online after losing its own drawable desktop.
            // Close its panel before AppKit moves it onto a different screen.
            overlayWindows.removeValue(forKey: displayID)?.close()
            return
        }
        let window = overlayWindows[displayID] ?? makeOverlay(frame)
        overlayWindows[displayID] = window
        window.update(appearance, frame: frame)
    }

    func reconcile(connectedIDs: Set<CGDirectDisplayID>) {
        for id in Array(appearances.keys) where !connectedIDs.contains(id) {
            overlayWindows.removeValue(forKey: id)?.close()
            appearances.removeValue(forKey: id)
        }
        for (id, appearance) in appearances where connectedIDs.contains(id) {
            apply(appearance, to: id)
        }
    }

    func reset() {
        for window in overlayWindows.values { window.close() }
        overlayWindows.removeAll()
        appearances.removeAll()
    }
}

extension NSPanel {
    convenience init(displayOverlayFrame frame: NSRect) {
        self.init(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        // Overlays belong to the display even when Ypsi is inactive or hidden.
        hidesOnDeactivate = false
        canHide = false
        ignoresMouseEvents = true
        isOpaque = false
        backgroundColor = .clear
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
    }
}

final class AppearancePanel: NSPanel, DisplayOverlay {
    convenience init(frame: NSRect) {
        self.init(displayOverlayFrame: frame)
        hasShadow = false
        level = .screenSaver
        collectionBehavior.insert(.stationary)
        contentView = AppearanceOverlayView()
    }

    func update(_ appearance: DisplayAppearance, frame: NSRect) {
        (contentView as? AppearanceOverlayView)?.adjustment = appearance
        setFrame(frame, display: true)
        orderFrontRegardless()
    }
}

private final class AppearanceOverlayView: NSView {
    var adjustment = DisplayAppearance() { didSet { needsDisplay = true } }
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        bounds.fill(using: .copy)
        NSColor.black.withAlphaComponent(1 - adjustment.brightness).setFill()
        bounds.fill(using: .sourceOver)
        NSColor(
            calibratedRed: 1, green: 0.48, blue: 0.12,
            alpha: adjustment.warmth * 0.24 * adjustment.brightness
        ).setFill()
        bounds.fill(using: .sourceOver)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
