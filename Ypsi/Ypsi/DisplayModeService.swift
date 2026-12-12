import ColorSync
import CoreGraphics
import Foundation

/// A provider that fetches display modes using CoreGraphics.
///
/// `CoreGraphicsDisplayModeProvider` is responsible for enumerating available
/// display modes and retrieving the current active mode for a given display.
@MainActor
final class CoreGraphicsDisplayModeProvider: DisplayModeProviding {
    /// Options to use when fetching display modes.
    private let options: CFDictionary?

    /// Initializes a new `CoreGraphicsDisplayModeProvider`.
    ///
    /// - Parameter includeDuplicateLowResolution: Whether to include duplicate
    ///   low-resolution modes in the fetched results. Defaults to `true`.
    init(includeDuplicateLowResolution: Bool = true) {
        if includeDuplicateLowResolution {
            let value = kCFBooleanTrue
            options = [kCGDisplayShowDuplicateLowResolutionModes as CFString: value] as CFDictionary
        } else {
            options = nil
        }
    }

    /// Fetches all available display modes for a specified display.
    ///
    /// - Parameter displayID: The ID of the display to fetch modes for.
    /// - Returns: An array of `DisplayMode` objects sorted for optimal selection.
    func fetchModes(for displayID: CGDirectDisplayID) -> [DisplayMode] {
        guard
            let cgModes = CGDisplayCopyAllDisplayModes(
                displayID,
                options
            ) as? [CGDisplayMode]
        else {
            return []
        }

        var seen = Set<String>()
        return
            cgModes
            .compactMap { DisplayMode(displayID: displayID, cgMode: $0) }
            .filter { seen.insert($0.id).inserted }
            .sorted(by: DisplayMode.sort)
    }

    /// Retrieves the current active display mode for a specified display.
    ///
    /// - Parameter displayID: The ID of the display to retrieve the mode for.
    /// - Returns: The current `DisplayMode`, or nil if it could not be retrieved.
    func currentMode(for displayID: CGDirectDisplayID) -> DisplayMode? {
        guard let cgMode = CGDisplayCopyDisplayMode(displayID) else {
            return nil
        }

        return DisplayMode(displayID: displayID, cgMode: cgMode)
    }
}

extension DisplayMode {
    /// Sorts display modes based on point size, pixel size, refresh rate, and scale.
    ///
    /// The sorting criteria are applied in order to prioritize user-facing dimensions
    /// and performance attributes.
    static func sort(lhs: DisplayMode, rhs: DisplayMode) -> Bool {
        if lhs.pointSize != rhs.pointSize {
            return lhs.pointSize.width == rhs.pointSize.width
                ? lhs.pointSize.height < rhs.pointSize.height
                : lhs.pointSize.width < rhs.pointSize.width
        }

        if lhs.pixelSize != rhs.pixelSize {
            return lhs.pixelSize.width < rhs.pixelSize.width
        }

        let lhsRefresh = lhs.refreshRate ?? 0
        let rhsRefresh = rhs.refreshRate ?? 0
        if lhsRefresh != rhsRefresh {
            return lhsRefresh < rhsRefresh
        }

        return lhs.backingScale < rhs.backingScale
    }
}

/// Errors that can occur during a display mode switch operation.
enum DisplayModeSwitchError: Error {
    /// The underlying CoreGraphics mode was missing.
    case missingUnderlyingMode
    /// Failed to capture the current mode before switching.
    case failedToObtainCurrent
    /// The system failed to apply the selected mode.
    case failedToApply(CGError)
    /// The system failed to restore the previous mode after a failed switch.
    case failedToRollback(CGError)
}

extension DisplayModeSwitchError: LocalizedError {
    /// A human-readable description of the error.
    var errorDescription: String? {
        switch self {
        case .missingUnderlyingMode:
            return "Unable to locate the underlying CoreGraphics mode for the selection."
        case .failedToObtainCurrent:
            return "Unable to capture the current display mode."
        case .failedToApply(let error):
            return "Failed to apply the selected mode (\(error))."
        case .failedToRollback(let error):
            return "Failed to restore the previous display mode (\(error))."
        }
    }
}

/// A switcher that applies display modes using CoreGraphics.
struct CoreGraphicsDisplayModeSwitcher: DisplayModeSwitching {
    /// Applies the specified display mode and attempts to roll back if it fails.
    ///
    /// - Parameter mode: The `DisplayMode` to apply.
    /// - Throws: `DisplayModeSwitchError` if the operation fails.
    func apply(mode: DisplayMode) throws {
        guard mode.rawMode != nil else { throw DisplayModeSwitchError.missingUnderlyingMode }
        try apply(mode: mode, matching: DisplayIdentity.key(for: mode.displayID))
    }

    func apply(mode: DisplayMode, matching identity: String) throws {
        guard let cgMode = mode.rawMode else {
            throw DisplayModeSwitchError.missingUnderlyingMode
        }

        guard let current = CGDisplayCopyDisplayMode(mode.displayID) else {
            throw DisplayModeSwitchError.failedToObtainCurrent
        }

        let id = mode.displayID
        try Self.guardedChange(
            isCurrent: {
                CGDisplayIsOnline(id) != 0 && CGDisplayIsInMirrorSet(id) == 0
                    && DisplayIdentity.key(for: id) == identity
            },
            change: { CGDisplaySetDisplayMode(id, cgMode, nil) },
            rollback: { CGDisplaySetDisplayMode(id, current, nil) },
            restored: {
                guard let before = DisplayMode(displayID: id, cgMode: current),
                    let observed = CGDisplayCopyDisplayMode(id),
                    let mode = DisplayMode(displayID: id, cgMode: observed)
                else { return false }
                return SavedDisplayMode(before).matches(mode)
            }
        )
    }

    static func guardedChange(
        isCurrent: () -> Bool, change: () -> CGError, rollback: () -> CGError,
        restored: () -> Bool
    ) throws {
        guard isCurrent() else { throw WorkspaceError.invalidLayout }
        let result = change()
        if result == .success { return }
        // The failed switch may have changed the inventory or joined a mirror set.
        guard isCurrent() else { throw DisplayModeSwitchError.failedToRollback(.failure) }
        let recovery = rollback()
        guard recovery == .success else { throw DisplayModeSwitchError.failedToRollback(recovery) }
        guard isCurrent(), restored() else {
            throw DisplayModeSwitchError.failedToRollback(.failure)
        }
        throw DisplayModeSwitchError.failedToApply(result)
    }
}

/// A store that persists display favorites and last-used modes using `UserDefaults`.
final class UserDefaultsDisplayFavoriteStore: DisplayFavoriteStoring {
    private enum Keys {
        static let favoritesPrefix = "display.favorites."
        static let lastUsedPrefix = "display.lastUsed."
    }

    /// The `UserDefaults` instance used for persistence.
    private let defaults: UserDefaults
    private let identity: (CGDirectDisplayID) -> String

    /// Initializes a new `UserDefaultsDisplayFavoriteStore`.
    ///
    /// - Parameter defaults: The `UserDefaults` instance to use. Defaults to `.standard`.
    init(
        defaults: UserDefaults = .standard,
        identity: @escaping (CGDirectDisplayID) -> String = { DisplayIdentity.key(for: $0) }
    ) {
        self.defaults = defaults
        self.identity = identity
    }

    /// Retrieves the favorite mode IDs for a specified display.
    ///
    /// - Parameter displayID: The ID of the display.
    /// - Returns: A set of favorite mode IDs.
    func favorites(for displayID: CGDirectDisplayID) -> Set<String> {
        let key = favoritesKey(for: displayID)
        if defaults.object(forKey: key) == nil {
            let legacy = defaults.stringArray(forKey: "\(Keys.favoritesPrefix)\(displayID)") ?? []
            defaults.set(legacy.map { Self.migrate($0, displayID: displayID) }, forKey: key)
        }
        return Set(defaults.stringArray(forKey: key) ?? [])
    }

    /// Updates the favorite status of a display mode.
    ///
    /// - Parameters:
    ///   - modeID: The ID of the mode.
    ///   - isFavorite: The new favorite status.
    ///   - displayID: The ID of the display.
    func setFavorite(_ modeID: String, isFavorite: Bool, for displayID: CGDirectDisplayID) {
        let key = favoritesKey(for: displayID)
        var favorites = favorites(for: displayID)

        if isFavorite {
            favorites.insert(modeID)
        } else {
            favorites.remove(modeID)
        }

        defaults.set(Array(favorites), forKey: key)
    }

    /// Retrieves the ID of the last-used mode for a specified display.
    ///
    /// - Parameter displayID: The ID of the display.
    /// - Returns: The last-used mode ID, or nil if none is set.
    func lastUsedModeID(for displayID: CGDirectDisplayID) -> String? {
        let key = lastUsedKey(for: displayID)
        if let current = defaults.string(forKey: key) { return current }
        guard let legacy = defaults.string(forKey: "\(Keys.lastUsedPrefix)\(displayID)") else {
            return nil
        }
        let migrated = Self.migrate(legacy, displayID: displayID)
        defaults.set(migrated, forKey: key)
        return migrated
    }

    /// Sets the last-used mode ID for a specified display.
    ///
    /// - Parameters:
    ///   - modeID: The ID of the mode.
    ///   - displayID: The ID of the display.
    func setLastUsedModeID(_ modeID: String?, for displayID: CGDirectDisplayID) {
        let key = lastUsedKey(for: displayID)
        defaults.set(modeID, forKey: key)
    }

    /// Generates the key for favorite modes for a specified display.
    private func favoritesKey(for displayID: CGDirectDisplayID) -> String {
        "\(Keys.favoritesPrefix)v2.\(identity(displayID))"
    }

    /// Generates the key for the last-used mode for a specified display.
    private func lastUsedKey(for displayID: CGDirectDisplayID) -> String {
        "\(Keys.lastUsedPrefix)v2.\(identity(displayID))"
    }

    private static func migrate(_ value: String, displayID: CGDirectDisplayID) -> String {
        let prefix = "\(displayID)_"
        return value.hasPrefix(prefix) ? String(value.dropFirst(prefix.count)) : value
    }
}

enum DisplayIdentity {
    private static let sessionID = UUID().uuidString

    static func key(for displayID: CGDirectDisplayID) -> String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return "session-\(sessionID)-\(displayID)"
        }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
