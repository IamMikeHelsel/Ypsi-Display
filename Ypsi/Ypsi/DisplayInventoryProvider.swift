import AppKit
import ColorSync
import CoreGraphics
import Foundation

/// An implementation of `DisplayInventoryProviding` that uses CoreGraphics and AppKit
/// to discover connected displays.
@MainActor
final class CoreGraphicsDisplayInventoryProvider: DisplayInventoryProviding {

    // MARK: - Public Methods

    /// Fetches all online displays and maps them to `DisplayInfo` models.
    ///
    /// This method uses `CGGetOnlineDisplayList` to get raw display IDs and then
    /// enriches them with data from `CGDisplayMode` and `NSScreen`.
    ///
    /// - Returns: An array of `DisplayInfo` objects representing the connected displays.
    func fetchDisplays() -> [DisplayInfo] {
        (try? validatedDisplays()) ?? []
    }

    func validatedDisplays() throws -> [DisplayInfo] {
        // Reserve a slot past the supported limit to detect a truncated inventory.
        let maxDisplays: UInt32 = 17
        var activeDisplays = [CGDirectDisplayID](repeating: 0, count: Int(maxDisplays))
        var displayCount: UInt32 = 0

        let error = CGGetOnlineDisplayList(maxDisplays, &activeDisplays, &displayCount)
        guard error == .success, displayCount > 0, displayCount < maxDisplays else {
            throw WorkspaceError.inventoryUnavailable
        }

        prune(displays: &activeDisplays, count: displayCount)

        let screens = NSScreen.screens
        let screenNumberKey = NSDeviceDescriptionKey("NSScreenNumber")

        return try activeDisplays.map { displayID -> DisplayInfo in
            guard let mode = CGDisplayCopyDisplayMode(displayID), mode.width > 0, mode.height > 0
            else {
                throw WorkspaceError.inventoryUnavailable
            }

            let pixelSize = CGSize(width: mode.pixelWidth, height: mode.pixelHeight)
            let pointSize = CGSize(width: mode.width, height: mode.height)
            let refreshRate = mode.refreshRate > 0 ? mode.refreshRate : nil
            let screen = screens.first {
                $0.deviceDescription[screenNumberKey] as? CGDirectDisplayID == displayID
            }
            let name = screen?.localizedName ?? "Display \(displayID)"
            let colorSpaceName = screen?.colorSpace?.localizedName

            let isMainDisplay = CGDisplayIsMain(displayID) == 1
            let isBuiltIn = CGDisplayIsBuiltin(displayID) == 1

            return DisplayInfo(
                displayID: displayID,
                name: name,
                resolution: pixelSize,
                currentPointSize: pointSize,
                refreshRate: refreshRate,
                colorSpaceName: colorSpaceName,
                isMainDisplay: isMainDisplay,
                isBuiltIn: isBuiltIn,
                brightness: 1.0,
                persistentID: DisplayIdentity.key(for: displayID),
                bounds: CGDisplayBounds(displayID),
                mirrorSourceID: CGDisplayMirrorsDisplay(displayID),
                potentialHDRHeadroom: Double(
                    screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1)
            )
        }
        .sorted(by: displaySort)
    }

    // MARK: - Helper Methods

    /// Truncates the display ID array to the actual number of displays found.
    ///
    /// - Parameters:
    ///   - displays: The array of display IDs to prune.
    ///   - count: The number of active displays.
    func prune(displays: inout [CGDirectDisplayID], count: UInt32) {
        if count < UInt32(displays.count) {
            displays.removeSubrange(Int(count)..<displays.count)
        }
    }

    /// A sorting closure to order displays in the UI.
    ///
    /// Prioritizes the main display first, then built-in displays, then alphabetically by name.
    private func displaySort(lhs: DisplayInfo, rhs: DisplayInfo) -> Bool {
        if lhs.isMainDisplay != rhs.isMainDisplay {
            return lhs.isMainDisplay
        }

        if lhs.isBuiltIn != rhs.isBuiltIn {
            return lhs.isBuiltIn
        }

        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}
