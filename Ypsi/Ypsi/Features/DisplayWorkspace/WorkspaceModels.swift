import CoreGraphics
import Foundation

nonisolated struct DisplayAppearance: Codable, Equatable, Sendable {
    var brightness: Double = 1
    var warmth: Double = 0

    var normalized: Self {
        Self(
            brightness: brightness.isFinite ? min(1, max(0.15, brightness)) : 1,
            warmth: warmth.isFinite ? min(1, max(0, warmth)) : 0)
    }

    var isValid: Bool {
        brightness.isFinite && warmth.isFinite
            && (0.15...1).contains(brightness) && (0...1).contains(warmth)
    }

    func matchesRounded(_ other: Self) -> Bool {
        let lhs = normalized
        let rhs = other.normalized
        return Int((lhs.brightness * 100).rounded()) == Int((rhs.brightness * 100).rounded())
            && Int((lhs.warmth * 100).rounded()) == Int((rhs.warmth * 100).rounded())
    }
}

nonisolated enum AppearancePreset: String, CaseIterable, Identifiable, Sendable {
    case daylight = "Daylight"
    case evening = "Evening"
    case dim = "Dim"

    var id: String { rawValue }

    var appearance: DisplayAppearance {
        switch self {
        case .daylight: return DisplayAppearance(brightness: 1.0, warmth: 0.0)
        case .evening: return DisplayAppearance(brightness: 0.75, warmth: 0.55)
        case .dim: return DisplayAppearance(brightness: 0.40, warmth: 0.70)
        }
    }

    var symbol: String {
        switch self {
        case .daylight: return "sun.max"
        case .evening: return "sun.haze"
        case .dim: return "moon"
        }
    }

    var summary: String {
        switch self {
        case .daylight: return "100% brightness, 0% warmth"
        case .evening: return "75% brightness, 55% warmth"
        case .dim: return "40% brightness, 70% warmth"
        }
    }

    func matches(_ value: DisplayAppearance) -> Bool { appearance.matchesRounded(value) }
}

nonisolated enum SetupMoveDirection: Equatable, Sendable {
    case up
    case down
}

nonisolated enum SetupStatus: Equatable, Sendable {
    case active
    case ready
    case missingDisplays([String])
    case extraDisplaysConnected
    case blockedByVirtualDisplay
    case blockedByPendingChange

    var canPreview: Bool {
        switch self {
        case .active, .ready: return true
        case .missingDisplays, .extraDisplaysConnected, .blockedByVirtualDisplay,
            .blockedByPendingChange:
            return false
        }
    }

    var unavailableReason: String? {
        switch self {
        case .active, .ready:
            return nil
        case .missingDisplays(let names):
            return "Connect \(names.joined(separator: ", ")) to preview."
        case .extraDisplaysConnected:
            return "Disconnect extra displays to preview."
        case .blockedByVirtualDisplay:
            return "Remove the virtual display to preview."
        case .blockedByPendingChange:
            return "Finish the current change to preview."
        }
    }
}

/// Portable characteristics, deliberately independent of runtime IDs and CGDisplayMode objects.
struct SavedDisplayMode: Codable, Equatable {
    let pointWidth: Int
    let pointHeight: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let refreshRate: Double?
    let isHiDPI: Bool
    // Older backups lack both fields. Only resolve those when there is one timing variant.
    let ioFlags: UInt32?
    let pixelEncoding: String?

    init(_ mode: DisplayMode) {
        pointWidth = Int(mode.pointSize.width)
        pointHeight = Int(mode.pointSize.height)
        pixelWidth = Int(mode.pixelSize.width)
        pixelHeight = Int(mode.pixelSize.height)
        refreshRate = mode.refreshRate
        isHiDPI = mode.isHiDPI
        ioFlags = mode.ioFlags
        pixelEncoding = mode.pixelEncoding
    }

    func matches(_ mode: DisplayMode) -> Bool {
        pointWidth == Int(mode.pointSize.width) && pointHeight == Int(mode.pointSize.height)
            && pixelWidth == Int(mode.pixelSize.width) && pixelHeight == Int(mode.pixelSize.height)
            && isHiDPI == mode.isHiDPI
            && Self.sameRefresh(refreshRate, mode.refreshRate)
            && (ioFlags == nil || (mode.ioFlags == ioFlags && mode.pixelEncoding == pixelEncoding))
    }

    func resolve(in modes: [DisplayMode]) -> DisplayMode? {
        let candidates = modes.filter(matches)
        guard let first = candidates.first, candidates.allSatisfy({ $0.id == first.id }) else {
            return nil
        }
        return first
    }

    static func sameRefresh(_ lhs: Double?, _ rhs: Double?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case (.some(let lhs), .some(let rhs)):
            // Match the precision of the portable mode ID, preserving 23.976 vs 24 Hz.
            return (lhs * 100).rounded() == (rhs * 100).rounded()
        default: return false
        }
    }

    var isValid: Bool {
        [pointWidth, pointHeight, pixelWidth, pixelHeight].allSatisfy { (1...32768).contains($0) }
            && (pixelEncoding == nil || ioFlags != nil)
            && (refreshRate == nil || (refreshRate!.isFinite && (1...1000).contains(refreshRate!)))
    }
}

struct DisplayPreference: Codable, Equatable {
    var appearance = DisplayAppearance()
    var restoreOnConnect = false
    var preferredMode: SavedDisplayMode?
}

struct SavedDisplaySetting: Codable, Equatable {
    let identity: String
    let name: String
    let mode: SavedDisplayMode
    let appearance: DisplayAppearance
    let x: Double
    let y: Double
    let mirrorSource: String?
}

struct DisplaySetup: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    let name: String
    let displays: [SavedDisplaySetting]

    static func title(_ name: String) throws -> String {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(title.count),
            title.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw WorkspaceError.invalidSetupName }
        return title
    }

    func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            name.count <= 80, (1...32).contains(displays.count),
            Set(displays.map(\.identity)).count == displays.count
        else { throw WorkspaceError.invalidBackup }
        let identities = Set(displays.map(\.identity))
        var origins = Set<CGPoint>()
        for display in displays {
            guard !display.identity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                !display.identity.hasPrefix("session-"), display.identity.count <= 200,
                display.name.count <= 200, display.mode.isValid, display.appearance.isValid,
                display.x.isFinite, display.y.isFinite,
                display.x.rounded() == display.x, display.y.rounded() == display.y,
                abs(display.x) <= 1_000_000, abs(display.y) <= 1_000_000
            else { throw WorkspaceError.invalidBackup }
            if let source = display.mirrorSource {
                guard source != display.identity, identities.contains(source),
                    displays.first(where: { $0.identity == source })?.mirrorSource == nil
                else { throw WorkspaceError.invalidBackup }
            } else if !origins.insert(CGPoint(x: display.x, y: display.y)).inserted {
                throw WorkspaceError.invalidBackup
            }
        }
        guard origins.contains(.zero) else { throw WorkspaceError.invalidBackup }
    }
}

struct SetupBackup: Codable {
    static let maximumBytes = 1_048_576
    var version = 1
    var setups: [DisplaySetup]

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw WorkspaceError.backupTooLarge }
        let backup: Self
        do { backup = try JSONDecoder().decode(Self.self, from: data) } catch {
            throw WorkspaceError.invalidBackup
        }
        try backup.validate()
        return backup
    }

    func validate() throws {
        guard version == 1 else { throw WorkspaceError.unsupportedBackupVersion }
        guard setups.count <= 50, Set(setups.map(\.id)).count == setups.count
        else { throw WorkspaceError.invalidBackup }
        for setup in setups { try setup.validate() }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let pretty = try encoder.encode(self)
        guard pretty.count > Self.maximumBytes else { return pretty }
        // Large collections can fit in a portable backup without extra indentation.
        encoder.outputFormatting = [.sortedKeys]
        let compact = try encoder.encode(self)
        guard compact.count <= Self.maximumBytes else { throw WorkspaceError.backupTooLarge }
        return compact
    }
}

struct WorkspacePreferences: Codable {
    var appearanceResetForSnapshot: UUID?
    var displays: [String: DisplayPreference] = [:]
    var setups: [DisplaySetup] = []
    var linkAppearance = false
    var shortcutsEnabled = false
    // Existing brightness shortcut consent never authorizes a display mode change.
    private var previewShortcutsOptIn: Bool?
    var previewShortcutsEnabled: Bool {
        get { previewShortcutsOptIn == true }
        set { previewShortcutsOptIn = newValue }
    }
}

@MainActor
final class WorkspacePreferenceStore {
    private let defaults: UserDefaults
    private let key = "display.workspace.v1"
    private(set) var loadError: String?

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func load() -> WorkspacePreferences {
        guard let data = defaults.data(forKey: key) else { return WorkspacePreferences() }
        do {
            let preferences = try JSONDecoder().decode(WorkspacePreferences.self, from: data)
            guard
                preferences.displays.values.allSatisfy({
                    $0.appearance.isValid && ($0.preferredMode?.isValid ?? true)
                })
            else { throw WorkspaceError.invalidBackup }
            try SetupBackup(setups: preferences.setups).validate()
            return preferences
        } catch {
            loadError = "Saved preferences could not be read. Defaults are in use."
            return WorkspacePreferences()
        }
    }

    func save(_ preferences: WorkspacePreferences) throws {
        defaults.set(try JSONEncoder().encode(preferences), forKey: key)
    }
}

enum WorkspaceError: LocalizedError {
    case recoveryUnavailable
    case invalidBackup
    case backupTooLarge
    case unsupportedBackupVersion
    case missingDisplay(String)
    case missingMode(String)
    case invalidLayout
    case configurationFailed(CGError)
    case restoreUnverified
    case inventoryUnavailable
    case changedMirroring
    case pendingChange
    case tooManySetups
    case invalidSetupName
    case changedSetup
    case unstableIdentity(String)

    var errorDescription: String? {
        switch self {
        case .recoveryUnavailable:
            return
                "Couldn’t save the original settings on this Mac. Check available storage and try again."
        case .invalidBackup: return "This is not a valid Ypsi setup backup. Nothing was imported."
        case .backupTooLarge: return "The setup library would exceed the 1 MB backup limit."
        case .unsupportedBackupVersion: return "This backup needs a different version of Ypsi."
        case .missingDisplay(let name): return "Connect \(name) before applying this setup."
        case .missingMode(let name):
            return "The saved resolution or refresh rate is unavailable on \(name)."
        case .invalidLayout:
            return "This display arrangement is unavailable. Refresh the displays and try again."
        case .configurationFailed(let error):
            return "macOS could not apply the display configuration (\(error.rawValue))."
        case .restoreUnverified:
            return "macOS did not report the original display settings."
        case .inventoryUnavailable:
            return "macOS couldn’t read all connected displays. Refresh and try again."
        case .changedMirroring:
            return
                "Mirroring changed during the preview. Stop mirroring in Display Settings, then try Revert again."
        case .pendingChange:
            return "Keep or revert the current preview before making another configuration change."
        case .tooManySetups:
            return "You can save up to 50 setups. Remove one before adding another."
        case .invalidSetupName: return "Enter a single line with 1 to 80 characters."
        case .changedSetup: return "That setup changed. Open its menu again."
        case .unstableIdentity(let name):
            return "macOS has not supplied a unique, permanent identity for \(name)."
        }
    }
}
