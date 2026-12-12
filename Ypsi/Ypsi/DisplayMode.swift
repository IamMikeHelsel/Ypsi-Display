import CoreGraphics
import Foundation

/// A model representing a specific display resolution and scaling configuration.
///
/// `DisplayMode` captures the physical and logical characteristics of a display setting,
/// including its pixel dimensions, effective point size (scaling), and refresh rate.
struct DisplayMode: Identifiable, Hashable {
    /// A unique identifier for the mode, derived from its characteristics.
    let id: String

    /// The ID of the display this mode belongs to.
    let displayID: CGDirectDisplayID

    /// The effective size of the mode in logical points.
    let pointSize: CGSize

    /// The actual resolution of the mode in physical pixels.
    let pixelSize: CGSize

    /// The refresh rate of the mode in Hertz, if available.
    let refreshRate: Double?

    /// A boolean indicating whether this is a HiDPI (Retina) mode.
    let isHiDPI: Bool

    /// The scaling factor applied to this mode (e.g., 2.0 for Retina).
    let backingScale: Double

    /// The pixel encoding format used by the mode.
    let pixelEncoding: String?

    /// Input/Output flags associated with the mode.
    let ioFlags: UInt32

    /// The underlying CoreGraphics mode object, if applicable.
    let rawMode: CGDisplayMode?

    init?(displayID: CGDirectDisplayID, cgMode: CGDisplayMode) {
        let points = CGSize(width: cgMode.width, height: cgMode.height)
        let pixels = CGSize(width: cgMode.pixelWidth, height: cgMode.pixelHeight)

        guard points.width > 0, points.height > 0 else {
            return nil
        }

        let hiDPI = pixels != points
        let refresh = cgMode.refreshRate > 0 ? cgMode.refreshRate : nil
        let scale = Double(pixels.width) / Double(points.width)
        let encoding = cgMode.pixelEncoding as String?

        self.displayID = displayID
        self.pointSize = points
        self.pixelSize = pixels
        self.refreshRate = refresh
        self.isHiDPI = hiDPI
        self.backingScale = scale
        self.pixelEncoding = encoding
        self.ioFlags = cgMode.ioFlags
        self.rawMode = cgMode
        self.id = Self.makeIdentifier(
            displayID: displayID,
            points: points,
            pixels: pixels,
            refreshRate: refresh,
            isHiDPI: hiDPI,
            pixelEncoding: encoding,
            flags: cgMode.ioFlags
        )
    }

    /// A human-readable description of the physical resolution.
    var resolutionDescription: String {
        "\(Int(pixelSize.width)) × \(Int(pixelSize.height))"
    }

    /// A human-readable description of the effective logical resolution.
    var looksLikeDescription: String? {
        guard isHiDPI else { return nil }
        return String(
            format: NSLocalizedString(
                "Looks like %d × %d", comment: "Label for logical resolution scaling"),
            Int(pointSize.width), Int(pointSize.height))
    }

    /// A human-readable label for the refresh rate.
    var refreshLabel: String? {
        guard let refreshRate else { return nil }
        return Self.formatRefreshRate(refreshRate)
    }

    static func formatRefreshRate(_ rate: Double) -> String {
        String(format: abs(rate - rate.rounded()) < 0.005 ? "%.0f Hz" : "%.2f Hz", rate)
    }

    // swiftlint:disable:next function_parameter_count
    private static func makeIdentifier(
        displayID: CGDirectDisplayID,
        points: CGSize,
        pixels: CGSize,
        refreshRate: Double?,
        isHiDPI: Bool,
        pixelEncoding: String?,
        flags: UInt32
    ) -> String {
        let refreshComponent: String
        if let refreshRate {
            refreshComponent = String(format: "%.2f", refreshRate)
        } else {
            refreshComponent = "none"
        }

        let encodingComponent = pixelEncoding ?? "none"
        return [
            "\(Int(points.width))x\(Int(points.height))",
            "\(Int(pixels.width))x\(Int(pixels.height))",
            refreshComponent,
            isHiDPI ? "hidpi" : "standard",
            encodingComponent,
            String(flags),
        ].joined(separator: "_")
    }

    init(
        displayID: CGDirectDisplayID,
        pointSize: CGSize,
        pixelSize: CGSize,
        refreshRate: Double?,
        isHiDPI: Bool,
        backingScale: Double? = nil,
        pixelEncoding: String? = nil,
        ioFlags: UInt32 = 0,
        rawMode: CGDisplayMode? = nil
    ) {
        self.displayID = displayID
        self.pointSize = pointSize
        self.pixelSize = pixelSize
        self.refreshRate = refreshRate
        self.isHiDPI = isHiDPI
        self.backingScale = backingScale ?? Double(pixelSize.width) / Double(pointSize.width)
        self.pixelEncoding = pixelEncoding
        self.ioFlags = ioFlags
        self.rawMode = rawMode
        self.id = Self.makeIdentifier(
            displayID: displayID,
            points: pointSize,
            pixels: pixelSize,
            refreshRate: refreshRate,
            isHiDPI: isHiDPI,
            pixelEncoding: pixelEncoding,
            flags: ioFlags
        )
    }
}

/// A protocol defining the interface for fetching available display modes.
@MainActor
protocol DisplayModeProviding {
    /// Fetches all available modes for a specific display.
    func fetchModes(for displayID: CGDirectDisplayID) -> [DisplayMode]
    /// Retrieves the current active mode for a specific display.
    func currentMode(for displayID: CGDirectDisplayID) -> DisplayMode?
}

/// A protocol defining the interface for switching display modes.
protocol DisplayModeSwitching {
    /// Applies the specified display mode to its associated display.
    func apply(mode: DisplayMode) throws
    func apply(mode: DisplayMode, matching identity: String) throws
}

extension DisplayModeSwitching {
    func apply(mode: DisplayMode, matching identity: String) throws {
        try apply(mode: mode)
    }
}

/// A protocol defining the interface for persisting display preferences.
protocol DisplayFavoriteStoring {
    /// Returns the set of favorite mode IDs for a specific display.
    func favorites(for displayID: CGDirectDisplayID) -> Set<String>
    /// Updates the favorite status of a specific mode.
    func setFavorite(_ modeID: String, isFavorite: Bool, for displayID: CGDirectDisplayID)
    /// Returns the ID of the last mode successfully applied to a display.
    func lastUsedModeID(for displayID: CGDirectDisplayID) -> String?
    /// Sets the ID of the last mode successfully applied to a display.
    func setLastUsedModeID(_ modeID: String?, for displayID: CGDirectDisplayID)
}
