import CoreGraphics
import Foundation

/// A model representing a physical display connected to the system.
///
/// `DisplayInfo` encapsulates all relevant metadata about a display,
/// including its identification, resolution, and physical characteristics.
struct DisplayInfo: Identifiable, Equatable {
    /// The unique identifier for the display provided by CoreGraphics.
    let displayID: CGDirectDisplayID

    /// The localized name of the display.
    let name: String

    /// The native pixel resolution of the display.
    let resolution: CGSize

    /// The current effective point resolution (scaling).
    let currentPointSize: CGSize

    /// The current refresh rate in Hertz, if available.
    let refreshRate: Double?

    /// The name of the current color space profile.
    let colorSpaceName: String?

    /// A boolean indicating whether this is the system's primary display.
    let isMainDisplay: Bool

    /// A boolean indicating whether this is a built-in display (e.g., a MacBook screen).
    let isBuiltIn: Bool

    /// The current brightness level (0.0 to 1.0).
    var brightness: Double

    /// Persistent identity supplied by ColorSync. Runtime display IDs can change on reconnect.
    var persistentID: String = ""
    var bounds: CGRect = .zero
    var mirrorSourceID: CGDirectDisplayID = kCGNullDirectDisplay
    var potentialHDRHeadroom: Double = 1

    var settingsKey: String { persistentID.isEmpty ? "session-\(displayID)" : persistentID }

    /// A stable identifier for use in SwiftUI collections.
    var id: CGDirectDisplayID { displayID }

    /// A human-readable description of the current resolution (e.g., "1920 × 1080").
    var resolutionDescription: String {
        "\(Int(resolution.width)) × \(Int(resolution.height))"
    }

    /// A human-readable description of the current effective resolution.
    var currentPointSizeDescription: String {
        "\(Int(currentPointSize.width)) × \(Int(currentPointSize.height))"
    }

    /// The current UI scale factor (pixel width / point width).
    var uiScale: Double {
        currentPointSize.width > 0 ? resolution.width / currentPointSize.width : 1
    }

    /// A human-readable label for the refresh rate (e.g., "60 Hz").
    var refreshRateLabel: String? {
        guard let refreshRate else { return nil }
        return DisplayMode.formatRefreshRate(refreshRate)
    }
}

/// A protocol defining the interface for fetching the current display inventory.
@MainActor
protocol DisplayInventoryProviding {
    /// Fetches all online and active displays.
    ///
    /// - Returns: An array of `DisplayInfo` objects representing connected displays.
    func fetchDisplays() -> [DisplayInfo]

    /// Distinguish a verified disconnect from an incomplete snapshot during a mode switch or wake.
    func validatedDisplays() throws -> [DisplayInfo]
}

extension DisplayInventoryProviding {
    func validatedDisplays() throws -> [DisplayInfo] {
        let live = fetchDisplays()
        guard !live.isEmpty else { throw WorkspaceError.inventoryUnavailable }
        return live
    }
}
