import CoreGraphics
import Foundation

/// One local, write-ahead record per distribution. A runtime display ID never
/// survives a launch. Rebuild the plan from stable keys and live mode objects.
@MainActor
final class PreviewRecoveryStore {
    enum Scope: String, Codable { case mode, layout, virtual }
    private struct Record: Codable {
        let version: Int
        let scope: Scope
        let automatic: Bool
        let original: DisplaySetup

        func validate() throws {
            guard version == 1, scope != .mode || original.displays.count == 1 else {
                throw WorkspaceError.invalidBackup
            }
            try original.validate()
        }
    }

    private let file: URL
    private var record: Record?
    private var bytes: Data?
    private var originalFile: FileStamp?
    private struct FileStamp: Equatable {
        let inode: UInt64
        let size: UInt64
        let modified: Date
        init?(_ file: URL) {
            guard let info = try? FileManager.default.attributesOfItem(atPath: file.path),
                info[.type] as? FileAttributeType == .typeRegular,
                let inode = info[.systemFileNumber] as? NSNumber,
                let size = info[.size] as? NSNumber,
                let modified = info[.modificationDate] as? Date
            else { return nil }
            self.inode = inode.uint64Value
            self.size = size.uint64Value
            self.modified = modified
        }
    }
    private(set) var needsAttention = false
    var canRestore: Bool { needsAttention && record != nil }
    var snapshotID: UUID? { record?.original.id }
    var interruptedReconnect: String? {
        guard needsAttention, record?.automatic == true else { return nil }
        return record?.original.displays.first?.identity
    }

    static func local() -> PreviewRecoveryStore {
        let folder = URL.applicationSupportDirectory
            .appendingPathComponent(
                Bundle.main.bundleIdentifier ?? "dev.lab44.ypsi", isDirectory: true)
        return PreviewRecoveryStore(file: folder.appendingPathComponent("UnfinishedPreview.json"))
    }

    init(file: URL) {
        self.file = file
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        needsAttention = true
        originalFile = FileStamp(file)
        do {
            let data = try read()
            bytes = data
            let saved = try JSONDecoder().decode(Record.self, from: data)
            try saved.validate()
            record = saved
        } catch {
            // Keep an unreadable record until the user explicitly discards it.
        }
    }

    private func read() throws -> Data {
        let attributes = try file.resourceValues(forKeys: [
            .isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey,
        ])
        guard attributes.isRegularFile == true, attributes.isSymbolicLink == false,
            let count = attributes.fileSize, count <= SetupBackup.maximumBytes
        else { throw WorkspaceError.invalidBackup }
        return try Data(contentsOf: file)
    }

    func begin(
        _ scope: Scope, original: [DisplayConfiguration],
        displays: [DisplayInfo], appearances: [CGDirectDisplayID: DisplayAppearance],
        virtualID: CGDirectDisplayID? = nil, automatic: Bool = false
    ) throws {
        guard !needsAttention else { throw WorkspaceError.pendingChange }
        // Nested previews on a temporary desktop use its pre-creation physical baseline.
        if let record, record.scope == .virtual {
            let physical = displays.filter { $0.id != virtualID }
            let keys = Set(record.original.displays.map(\.identity))
            guard let virtualID, displays.contains(where: { $0.id == virtualID }),
                physical.count == keys.count, Set(physical.map(\.settingsKey)) == keys,
                original.allSatisfy({ item in
                    displays.contains { $0.id == item.displayID && $0.settingsKey == item.identity }
                }), try read() == bytes
            else { throw WorkspaceError.recoveryUnavailable }
            return
        }
        if scope == .mode, let record, record.scope == .mode,
            let target = original.first, let saved = record.original.displays.first,
            saved.identity == target.identity, saved.mode.matches(target.mode),
            try read() == bytes
        {
            return
        }
        guard record == nil else { throw WorkspaceError.pendingChange }
        let settings = try original.map { item -> SavedDisplaySetting in
            guard let key = item.identity, !key.hasPrefix("session-"),
                let target = displays.first(where: { $0.id == item.displayID }),
                displays.filter({ $0.settingsKey == key }).map(\.id) == [item.displayID]
            else { throw WorkspaceError.unstableIdentity("this display") }
            let source = original.first { $0.displayID == item.mirrorSourceID }?.identity
            guard item.mirrorSourceID == 0 || source != nil else {
                throw WorkspaceError.invalidLayout
            }
            return SavedDisplaySetting(
                identity: key, name: target.name,
                mode: SavedDisplayMode(item.mode),
                appearance: appearances[item.displayID] ?? DisplayAppearance(),
                x: item.origin.x, y: item.origin.y, mirrorSource: source)
        }
        let saved = Record(
            version: 1, scope: scope, automatic: automatic,
            original: DisplaySetup(name: "Original settings", displays: settings))
        try saved.validate()
        let data = try JSONEncoder().encode(saved)
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        let temporary = folder.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        // Link a complete, synchronized file into place without replacing an older record.
        guard
            FileManager.default.createFile(
                atPath: temporary.path, contents: data,
                attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteUnknown) }
        let handle = try FileHandle(forWritingTo: temporary)
        defer { try? handle.close() }
        try handle.synchronize()
        try FileManager.default.linkItem(at: temporary, to: file)
        originalFile = FileStamp(file)
        bytes = data
        record = saved
    }

    func finish(_ scope: Scope, verified: Bool) throws {
        guard record?.scope == scope, !needsAttention else { return }
        needsAttention = true
        if verified { try discard() }
    }

    func discard() throws {
        guard needsAttention else { return }
        if FileManager.default.fileExists(atPath: file.path) {
            let attributes = try file.resourceValues(forKeys: [
                .isRegularFileKey, .isSymbolicLinkKey,
            ])
            guard attributes.isRegularFile == true, attributes.isSymbolicLink == false else {
                throw WorkspaceError.invalidBackup
            }
            guard let originalFile, FileStamp(file) == originalFile else {
                throw WorkspaceError.changedSetup
            }
            if let bytes, try read() != bytes { throw WorkspaceError.changedSetup }
            try FileManager.default.removeItem(at: file)
        }
        record = nil
        originalFile = nil
        bytes = nil
        needsAttention = false
    }

    /// Explicit recovery only. Never replay physical controls, try a nearest timing,
    /// or write an old layout to an extra or replacement screen.
    func restore(
        provider: DisplayInventoryProviding, modes: DisplayModeProviding,
        switcher: DisplayModeSwitching, configuration: DisplayConfigurationApplying,
        applyAppearance: (DisplayAppearance, CGDirectDisplayID) -> Void
    ) throws {
        guard needsAttention, let record, try read() == bytes else {
            throw WorkspaceError.invalidBackup
        }
        let settings = record.original.displays
        func inventory() throws -> [DisplayInfo] {
            let live = try provider.validatedDisplays()
            guard Set(live.map(\.settingsKey)).count == live.count,
                Set(live.map(\.id)).count == live.count,
                record.scope == .mode || live.count == settings.count
            else { throw WorkspaceError.invalidLayout }
            for entry in settings {
                guard let target = live.first(where: { $0.settingsKey == entry.identity }) else {
                    throw WorkspaceError.missingDisplay(entry.name)
                }
                if record.scope == .mode
                    && (target.mirrorSourceID != 0
                        || live.contains(where: { $0.mirrorSourceID == target.id }))
                {
                    throw WorkspaceError.changedMirroring
                }
            }
            return live
        }
        let live = try inventory()
        let plan = try settings.map { entry -> DisplayConfiguration in
            guard let target = live.first(where: { $0.settingsKey == entry.identity }),
                let mode = entry.mode.resolve(in: modes.fetchModes(for: target.id)),
                mode.displayID == target.id
            else { throw WorkspaceError.missingMode(entry.name) }
            return DisplayConfiguration(
                displayID: target.id, mode: mode,
                origin: CGPoint(x: entry.x, y: entry.y),
                mirrorSourceID: live.first { $0.settingsKey == entry.mirrorSource }?.id ?? 0,
                identity: entry.identity)
        }
        try DisplayLayout.validate(plan)
        func restored(_ observed: [DisplayInfo]) -> Bool {
            plan.allSatisfy { item in
                guard
                    let screen = observed.first(where: {
                        $0.id == item.displayID && $0.settingsKey == item.identity
                    }),
                    let mode = modes.currentMode(for: screen.id), mode.displayID == screen.id
                else { return false }
                return record.scope == .mode
                    ? SavedDisplayMode(item.mode).matches(mode) : item.matches(screen, mode: mode)
            }
        }
        if !restored(live) {
            let current = try inventory()
            guard
                plan.allSatisfy({ item in
                    current.contains { $0.id == item.displayID && $0.settingsKey == item.identity }
                })
            else { throw WorkspaceError.invalidLayout }
            if record.scope == .mode {
                try switcher.apply(mode: plan[0].mode, matching: settings[0].identity)
            } else {
                try configuration.apply(plan)
            }
        }
        guard try restored(inventory()) else { throw WorkspaceError.restoreUnverified }
        for (item, setting) in zip(plan, settings) {
            applyAppearance(setting.appearance, item.displayID)
        }
        try discard()
    }
}
