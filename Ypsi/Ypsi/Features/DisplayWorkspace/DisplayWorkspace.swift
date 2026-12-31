import AppKit
import Combine
import CoreGraphics
import Foundation

@MainActor
final class DisplayWorkspace: ObservableObject, DisplayMonitorDelegate {
    @Published private(set) var displays: [DisplayInfo] = []
    @Published var selectedDisplayID: CGDirectDisplayID?
    @Published private(set) var appearances: [CGDirectDisplayID: DisplayAppearance] = [:]
    @Published private(set) var preferences: WorkspacePreferences
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    @Published private(set) var previewName: String?
    @Published private(set) var secondsRemaining = 0
    @Published private(set) var shortcutError: String?

    let virtualDisplay: VirtualDisplayStore
    private var virtualSubscription: AnyCancellable?
    private let provider: DisplayInventoryProviding
    private let modes: DisplayModeProviding
    private let switcher: DisplayModeSwitching
    private let configurationService: DisplayConfigurationApplying
    private let appearanceService: DisplayAppearanceManaging
    private let preferenceStore: WorkspacePreferenceStore
    private let favoritesStore: DisplayFavoriteStoring
    private var controllers: [CGDirectDisplayID: ModePickerViewModel] = [:]
    private var hardwareControllers: [CGDirectDisplayID: HardwareControlStore] = [:]
    private let hardwareTransport: any DDCTransport
    private let hardwareWrites = HardwareWriteCoordinator()
    private var hardwareSubscription: AnyCancellable?
    private var subscriptions: [CGDirectDisplayID: AnyCancellable] = [:]
    private var monitor: DisplayMonitor?
    private var refreshTask: Task<Void, Never>?
    private var appearanceSave: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?
    private var sleeping = false
    private var timer: Timer?
    private var pending: PendingConfiguration?
    private let recoveryStore: PreviewRecoveryStore?
    @Published private(set) var hasInterruptedPreview = false
    var canRestoreInterruptedPreview: Bool { recoveryStore?.canRestore == true }
    var onShortcutPreview: (() -> Void)?
    private let hotkeys: (any DisplayHotkeyRegistering)?
    private let identifier = DisplayIdentifier()

    private struct PendingConfiguration {
        let original: [DisplayConfiguration]
        let identities: [CGDirectDisplayID: String]
        var originalAppearance: [CGDirectDisplayID: DisplayAppearance]
        let deadline: Date
        var readyToKeep = false

        func matches(_ displays: [DisplayInfo]) -> Bool {
            displays.count == identities.count
                && displays.allSatisfy { identities[$0.id] == $0.settingsKey }
        }
    }

    init(
        provider: DisplayInventoryProviding? = nil, modes: DisplayModeProviding? = nil,
        switcher: DisplayModeSwitching? = nil,
        configurationService: DisplayConfigurationApplying? = nil,
        appearanceService: DisplayAppearanceManaging? = nil,
        preferenceStore: WorkspacePreferenceStore? = nil,
        favoritesStore: DisplayFavoriteStoring? = nil,
        virtualDriver: NativeVirtualScreen.Type? = VirtualDisplayStore.nativeDriver,
        hardwareTransport: any DDCTransport = AppleSiliconDDCTransport(),
        hotkeys: (any DisplayHotkeyRegistering)? = nil,
        recoveryStore: PreviewRecoveryStore? = nil,
        enableIntegrations: Bool = true,
        loadDisplays: Bool = true
    ) {
        self.provider = provider ?? CoreGraphicsDisplayInventoryProvider()
        self.recoveryStore = recoveryStore ?? (enableIntegrations ? .local() : nil)
        self.hardwareTransport = hardwareTransport
        self.modes = modes ?? CoreGraphicsDisplayModeProvider()
        self.switcher = switcher ?? CoreGraphicsDisplayModeSwitcher()
        self.configurationService =
            configurationService ?? CoreGraphicsDisplayConfigurationService()
        virtualDisplay = VirtualDisplayStore(
            provider: self.provider, modes: self.modes,
            configurationService: self.configurationService, driver: virtualDriver)
        self.appearanceService = appearanceService ?? SoftwareBrightnessManager()
        let persistence = preferenceStore ?? WorkspacePreferenceStore()
        self.preferenceStore = persistence
        self.favoritesStore = favoritesStore ?? UserDefaultsDisplayFavoriteStore()
        self.hotkeys = hotkeys ?? (enableIntegrations ? DisplayHotkeys() : nil)
        preferences = persistence.load()
        errorMessage = persistence.loadError
        hasInterruptedPreview = self.recoveryStore?.needsAttention == true
        if let key = self.recoveryStore?.interruptedReconnect {
            preferences.displays[key]?.restoreOnConnect = false
            persist()
        }
        virtualDisplay.beforeCreate = { [weak self] original in
            guard let self else { throw WorkspaceError.invalidLayout }
            try self.beginRecovery(.virtual, original: original)
        }
        virtualDisplay.onRelease = { [weak self] verified in
            guard let self else { return }
            self.endRecovery(.virtual, verified: verified && !self.hasLivePreview)
        }
        virtualSubscription = virtualDisplay.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }
        hardwareSubscription = hardwareWrites.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }
        if loadDisplays { refresh() }
        if enableIntegrations {
            monitor = DisplayMonitor(delegate: self) { [weak self] flags in
                self?.observeDisplayChange(flags)
            }
            sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.prepareForSleep() }
            }
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.didWake() }
            }
        }
        updateHotkeys()
    }

    deinit {
        timer?.invalidate()
        refreshTask?.cancel()
        appearanceSave?.cancel()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
    }

    var selectedDisplay: DisplayInfo? {
        displays.first { $0.id == selectedDisplayID } ?? displays.first
    }
    var setups: [DisplaySetup] { preferences.setups }
    var hasPendingChange: Bool {
        hasInterruptedPreview || virtualDisplay.isBusy || hardwareWrites.isWriting || hasLivePreview
    }
    private var hasLivePreview: Bool {
        pending != nil || controllers.values.contains { $0.showingConfirmation }
    }

    func controller(for display: DisplayInfo) -> ModePickerViewModel? {
        guard let controller = controllers[display.id],
            controller.display.settingsKey == display.settingsKey
        else { return nil }
        return controller
    }
    func hardwareController(for display: DisplayInfo) -> HardwareControlStore? {
        guard controller(for: display) != nil,
            hardwareControllers[display.id]?.generation == hardwareWrites.gate.generation
        else { return nil }
        return hardwareControllers[display.id]
    }
    func appearance(for id: CGDirectDisplayID) -> DisplayAppearance {
        appearances[id] ?? DisplayAppearance()
    }
    func preference(for display: DisplayInfo) -> DisplayPreference {
        preferences.displays[display.settingsKey] ?? DisplayPreference()
    }

    func canRestore(_ display: DisplayInfo) -> Bool {
        virtualDisplay.displayID == nil && hasStableIdentity(display)
            && !isMirrored(display, in: displays)
    }

    private func hasStableIdentity(_ display: DisplayInfo) -> Bool {
        !display.settingsKey.hasPrefix("session-") && !virtualDisplay.owns(display)
            && displays.filter { $0.settingsKey == display.settingsKey }.map(\.id) == [display.id]
    }

    func refresh() {
        do {
            try refreshInventory()
            if errorMessage == WorkspaceError.inventoryUnavailable.localizedDescription {
                errorMessage = nil
            }
        } catch {
            // Never tear down controllers, rollback snapshots or overlays on a partial read.
            errorMessage = error.localizedDescription
        }
    }

    private func liveInventory() throws -> [DisplayInfo] {
        let live = try provider.validatedDisplays()
        // ColorSync can briefly stop reporting a known UUID during a switch.
        // A runtime ID alone cannot prove either continuity or replacement.
        for display in live where display.settingsKey.hasPrefix("session-") {
            let expected =
                pending?.identities[display.id]
                ?? controllers[display.id].flatMap {
                    $0.showingConfirmation ? $0.display.settingsKey : nil
                }
            if let expected, !expected.hasPrefix("session-") {
                throw WorkspaceError.inventoryUnavailable
            }
        }
        return live
    }

    private func refreshInventory() throws {
        let generation = hardwareWrites.gate.generation
        let previous = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, $0.settingsKey) })
        var live = try liveInventory()
        if let pending, secondsRemaining > 0, !pending.matches(live) {
            recoverConfiguration()
            live = try liveInventory()
        }
        displays = live
        let ids = Set(displays.map(\.id))
        for id in Array(controllers.keys)
        where !ids.contains(id)
            || displays.first(where: { $0.id == id })?.settingsKey != previous[id]
        {
            controllers.removeValue(forKey: id)?.disconnected()
            hardwareControllers.removeValue(forKey: id)?.invalidate()
            subscriptions.removeValue(forKey: id)
            appearances.removeValue(forKey: id)
            appearanceService.apply(DisplayAppearance(), to: id)
        }
        virtualDisplay.reconcile(displays: displays)
        for display in displays {
            if controllers[display.id] == nil {
                let controller = ModePickerViewModel(
                    display: display, provider: modes,
                    switcher: switcher, favoritesStore: favoritesStore)
                controller.isDisplayConnected = { [weak self, weak controller] requireIndependent in
                    guard let self, let controller, self.controllers[display.id] === controller
                    else {
                        return false
                    }
                    let current = try self.liveInventory()
                    guard
                        let target = current.first(where: {
                            $0.id == display.id && $0.settingsKey == display.settingsKey
                        })
                    else { return false }
                    if requireIndependent && self.isMirrored(target, in: current) {
                        throw WorkspaceError.changedMirroring
                    }
                    return true
                }
                controller.canApply = { [weak self] in
                    guard let self else { return false }
                    return !self.hasInterruptedPreview && self.pending == nil
                        && !self.virtualDisplay.isBusy
                        && !self.hardwareWrites.isWriting
                        && !self.controllers.contains {
                            $0.key != display.id && $0.value.showingConfirmation
                        }
                }
                controller.canPersistConfirmedMode = { [weak self] in
                    self?.canRestore(display) == true
                }
                controller.beforeModeChange = { [weak self] original, automatic in
                    guard let self else { throw WorkspaceError.invalidLayout }
                    try self.beginRecovery(
                        .mode,
                        original: [
                            DisplayConfiguration(
                                displayID: display.id, mode: original,
                                origin: .zero, identity: display.settingsKey)
                        ], automatic: automatic)
                }
                controller.onModeFinished = { [weak self] verified in
                    self?.endRecovery(.mode, verified: verified)
                }
                controller.previewMirroredMode = { [weak self] mode in
                    guard let self else { throw WorkspaceError.invalidLayout }
                    return try self.previewMirroredMode(mode, on: display)
                }
                controller.onConfirmed = { [weak self] mode in
                    guard let self else { return }
                    self.preferences.displays[display.settingsKey, default: DisplayPreference()]
                        .preferredMode = SavedDisplayMode(mode)
                    self.persist()
                }
                controllers[display.id] = controller
                subscriptions[display.id] = controller.objectWillChange.sink { [weak self] in
                    self?.objectWillChange.send()
                }
                controller.loadIfNeeded()
                let saved = preference(for: display)
                if saved.restoreOnConnect && hasStableIdentity(display) && !hasInterruptedPreview {
                    if hasPendingChange || virtualDisplay.displayID != nil {
                        controller.errorMessage =
                            "Skipped reconnect settings while another change or a virtual display was active."
                    } else if isMirrored(display, in: displays) {
                        controller.errorMessage =
                            "Skipped reconnect settings because this display is mirrored."
                    } else {
                        if let mode = saved.preferredMode { controller.restoreConfirmedMode(mode) }
                        if controller.showingConfirmation {
                            preferences.displays[display.settingsKey]?.restoreOnConnect = false
                            persist()
                        } else if controller.errorMessage == nil {
                            applyAppearance(saved.appearance, to: display.id)
                        }
                    }
                }
            } else {
                controllers[display.id]?.reload()
            }
            if hardwareControllers[display.id]?.generation != generation {
                hardwareControllers.removeValue(forKey: display.id)?.invalidate()
            }
            if display.isBuiltIn || !hasStableIdentity(display) {
                hardwareControllers.removeValue(forKey: display.id)?.invalidate()
            } else if hardwareControllers[display.id] == nil,
                hardwareWrites.gate.generation == generation
            {
                let hardware = HardwareControlStore(
                    target: DDCDisplayTarget(displayID: display.id, identity: display.settingsKey),
                    transport: hardwareTransport, coordinator: hardwareWrites)
                guard hardware.generation == generation else { continue }
                hardware.canWrite = { [weak self] in self?.hasPendingChange == false }
                hardwareControllers[display.id] = hardware
            }
        }
        if !ids.contains(selectedDisplayID ?? 0) { selectedDisplayID = displays.first?.id }
        appearanceService.reconcile(connectedIDs: ids)
        if !sleeping { hardwareWrites.gate.resume(ifGeneration: generation) }
    }

    nonisolated func observeDisplayChange(_ flags: CGDisplayChangeSummaryFlags) {
        if !flags.intersection([.beginConfigurationFlag, .removeFlag, .disabledFlag]).isEmpty {
            hardwareWrites.gate.suspend()
        }
    }

    func prepareForSleep() {
        hardwareWrites.gate.suspend()
        sleeping = true
        refreshTask?.cancel()
    }

    func didWake() {
        sleeping = false
        displayConfigurationChanged()
    }

    func displayConfigurationChanged() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    func setBrightness(_ value: Double, for id: CGDirectDisplayID) {
        updateAppearance(for: id) { $0.brightness = value }
    }

    func setWarmth(_ value: Double, for id: CGDirectDisplayID) {
        updateAppearance(for: id) { $0.warmth = value }
    }

    func setAppearance(_ value: DisplayAppearance, for id: CGDirectDisplayID) {
        let target = value.normalized
        updateAppearance(for: id) { $0 = target }
    }

    func applyAppearancePreset(_ preset: AppearancePreset, for id: CGDirectDisplayID) {
        setAppearance(preset.appearance, for: id)
    }

    private func updateAppearance(
        for id: CGDirectDisplayID, update: (inout DisplayAppearance) -> Void
    ) {
        guard pending == nil, displays.contains(where: { $0.id == id }) else { return }
        let targets = preferences.linkAppearance ? displays : displays.filter { $0.id == id }
        guard let live = try? liveInventory(),
            targets.allSatisfy({ target in
                live.contains { $0.id == target.id && $0.settingsKey == target.settingsKey }
            })
        else {
            errorMessage = "The connected displays changed. Refresh before adjusting them."
            return
        }
        for display in targets {
            var value = appearance(for: display.id)
            update(&value)
            applyAppearance(value, to: display.id)
            guard hasStableIdentity(display) else { continue }
            preferences.displays[display.settingsKey, default: DisplayPreference()].appearance =
                value.normalized
        }
        // Draw each frame immediately, but avoid encoding the setup library
        // on the main thread for every slider event.
        appearanceSave?.cancel()
        appearanceSave = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.persist()
        }
    }

    private func applyAppearance(_ value: DisplayAppearance, to id: CGDirectDisplayID) {
        appearances[id] = value.normalized
        appearanceService.apply(value.normalized, to: id)
    }

    func setLinked(_ enabled: Bool) {
        preferences.linkAppearance = enabled
        persist()
    }

    func setRestoreOnConnect(_ enabled: Bool, for display: DisplayInfo) {
        guard !hasPendingChange else {
            errorMessage = WorkspaceError.pendingChange.localizedDescription
            return
        }
        guard canRestore(display), let live = try? liveInventory(),
            live.filter({ $0.settingsKey == display.settingsKey }).map(\.id) == [display.id],
            !isMirrored(display, in: live)
        else {
            errorMessage = "The connected display changed. Refresh before saving its settings."
            return
        }
        var saved = preference(for: display)
        saved.restoreOnConnect = enabled
        if enabled {
            saved.appearance = appearance(for: display.id)
            guard let current = modes.currentMode(for: display.id) else {
                errorMessage = "Could not read this display’s current mode. Refresh and try again."
                return
            }
            saved.preferredMode = SavedDisplayMode(current)
        }
        preferences.displays[display.settingsKey] = saved
        persist()
    }

    func resetAppearance() {
        preferences.appearanceResetForSnapshot = recoveryStore?.snapshotID
        // A later retry of a failed layout rollback must respect an explicit reset.
        pending?.originalAppearance.removeAll()
        if pending != nil { revertConfiguration() }
        for controller in controllers.values where controller.showingConfirmation {
            controller.revertModeChange()
        }
        appearanceService.reset()
        appearances.removeAll()
        for key in Array(preferences.displays.keys) {
            preferences.displays[key]?.appearance = DisplayAppearance()
        }
        persist()
        statusMessage = "Dimming and warmth reset on every display."
    }

    func saveSetup(named name: String) {
        perform {
            guard setups.count < 50 else { throw WorkspaceError.tooManySetups }
            let setup = try captureSetup(name: name)
            try replaceSetups(setups + [setup])
            statusMessage = "Saved “\(setup.name)”."
        }
    }

    private func captureSetup(name: String, id: UUID = UUID()) throws -> DisplaySetup {
        guard !hasPendingChange else { throw WorkspaceError.pendingChange }
        guard virtualDisplay.displayID == nil else { throw VirtualDisplayError.transientSetup }
        let title = try DisplaySetup.title(name)
        if let unknown = displays.first(where: { !hasStableIdentity($0) }) {
            throw WorkspaceError.unstableIdentity(unknown.name)
        }
        let snapshot = try currentConfiguration()
        try DisplayLayout.validate(snapshot)
        let settings = try displays.map { display -> SavedDisplaySetting in
            guard let configuration = snapshot.first(where: { $0.displayID == display.id })
            else { throw WorkspaceError.missingMode(display.name) }
            return SavedDisplaySetting(
                identity: display.settingsKey, name: display.name,
                mode: SavedDisplayMode(configuration.mode),
                appearance: appearance(for: display.id),
                x: configuration.origin.x, y: configuration.origin.y,
                mirrorSource: displays.first(where: { $0.id == configuration.mirrorSourceID })?
                    .settingsKey)
        }
        let setup = DisplaySetup(id: id, name: title, displays: settings)
        try setup.validate()
        return setup
    }

    func renameSetup(_ setup: DisplaySetup, to name: String) {
        perform {
            let renamed = try DisplaySetup(
                id: setup.id, name: DisplaySetup.title(name), displays: setup.displays)
            try editSetup(setup, replacingWith: renamed)
            statusMessage = "Renamed setup to “\(renamed.name)”."
        }
    }

    func updateSetup(_ setup: DisplaySetup) {
        perform {
            let updated = try captureSetup(name: setup.name, id: setup.id)
            try editSetup(setup, replacingWith: updated)
            statusMessage = "Updated “\(updated.name)” with the current display settings."
        }
    }

    func removeSetup(_ setup: DisplaySetup) {
        perform {
            try editSetup(setup, replacingWith: nil)
            statusMessage = "Deleted “\(setup.name)”."
        }
    }

    func moveSetup(_ setup: DisplaySetup, direction: SetupMoveDirection) {
        perform {
            guard let index = setups.firstIndex(of: setup) else {
                throw WorkspaceError.changedSetup
            }
            let target = index + (direction == .up ? -1 : 1)
            guard setups.indices.contains(target) else { return }
            var result = setups
            result.swapAt(index, target)
            try replaceSetups(result)
            statusMessage = "Moved “\(setup.name)” \(direction == .up ? "up" : "down")."
        }
    }

    func setupStatus(for setup: DisplaySetup) -> SetupStatus {
        if virtualDisplay.displayID != nil { return .blockedByVirtualDisplay }
        if hasPendingChange { return .blockedByPendingChange }
        var identityCounts: [String: Int] = [:]
        for display in displays where !display.settingsKey.hasPrefix("session-") {
            identityCounts[display.settingsKey, default: 0] += 1
        }
        var connectedByID: [String: DisplayInfo] = [:]
        for display in displays where identityCounts[display.settingsKey] == 1 {
            connectedByID[display.settingsKey] = display
        }
        let missing = setup.displays.filter { connectedByID[$0.identity] == nil }
        if !missing.isEmpty { return .missingDisplays(missing.map(\.name)) }
        if setup.displays.count != displays.count { return .extraDisplaysConnected }
        let allMatch = setup.displays.allSatisfy { saved in
            guard let live = connectedByID[saved.identity],
                let controller = controller(for: live),
                let currentMode = controller.currentMode,
                saved.mode.matches(currentMode)
            else { return false }
            let mirrorMatches: Bool
            if let sourceIdentity = saved.mirrorSource {
                guard let sourceLive = connectedByID[sourceIdentity] else { return false }
                mirrorMatches = live.mirrorSourceID == sourceLive.id
            } else {
                mirrorMatches =
                    live.mirrorSourceID == 0
                    && live.bounds.origin.x.rounded() == saved.x
                    && live.bounds.origin.y.rounded() == saved.y
            }
            return mirrorMatches && appearance(for: live.id).matchesRounded(saved.appearance)
        }
        return allMatch ? .active : .ready
    }

    func supportReport(environment: SupportReport.Environment? = nil) -> SupportReport {
        let resolvedEnvironment = environment ?? .current
        let entries = displays.enumerated().map { offset, display -> SupportReport.DisplayEntry in
            let kind: SupportReport.DisplayKind
            if virtualDisplay.displayID == display.id {
                kind = .virtual
            } else if display.isBuiltIn {
                kind = .builtIn
            } else {
                kind = .external
            }
            let role: SupportReport.DisplayRole
            if display.mirrorSourceID != 0 {
                let sourceIndex = displays.firstIndex { $0.id == display.mirrorSourceID }.map {
                    $0 + 1
                }
                role = .mirrored(sourceIndex: sourceIndex)
            } else if display.isMainDisplay {
                role = .main
            } else {
                role = .extended
            }
            let hardwareControls: SupportReport.HardwareControlReport
            switch kind {
            case .virtual:
                hardwareControls = .notApplicableVirtual
            case .builtIn:
                hardwareControls = .notApplicableBuiltIn
            case .external:
                if let hardware = hardwareController(for: display) {
                    if hardware.hasProbed {
                        let status = Dictionary(
                            uniqueKeysWithValues: DDCControl.allCases.map {
                                ($0, hardware.readings[$0] != nil)
                            })
                        hardwareControls = .probed(status)
                    } else {
                        hardwareControls = .notChecked
                    }
                } else {
                    hardwareControls = .unavailable
                }
            }
            let pointWidth =
                display.currentPointSize.width.isFinite
                ? Int(display.currentPointSize.width.rounded()) : 0
            let pointHeight =
                display.currentPointSize.height.isFinite
                ? Int(display.currentPointSize.height.rounded()) : 0
            let pixelWidth =
                display.resolution.width.isFinite ? Int(display.resolution.width.rounded()) : 0
            let pixelHeight =
                display.resolution.height.isFinite ? Int(display.resolution.height.rounded()) : 0
            return SupportReport.DisplayEntry(
                index: offset + 1,
                kind: kind,
                role: role,
                pointWidth: pointWidth,
                pointHeight: pointHeight,
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight,
                uiScale: display.uiScale,
                refreshRate: display.refreshRate,
                availableModeCount: controller(for: display)?.allModes.count,
                colorSpace: SupportReport.sanitizeColorSpace(display.colorSpaceName),
                potentialHDRHeadroom: display.potentialHDRHeadroom,
                hasStableIdentity: hasStableIdentity(display),
                restoreOnConnect: preference(for: display).restoreOnConnect,
                appearance: appearance(for: display.id),
                hardwareControls: hardwareControls
            )
        }
        let snapshot = SupportReport.Snapshot(
            environment: resolvedEnvironment,
            savedSetupCount: setups.count,
            virtualDisplayActive: virtualDisplay.displayID != nil,
            linkAppearance: preferences.linkAppearance,
            brightnessShortcutsEnabled: preferences.shortcutsEnabled,
            previewShortcutsEnabled: preferences.previewShortcutsEnabled,
            hasPendingChange: hasPendingChange,
            hasInterruptedPreview: hasInterruptedPreview,
            displays: entries
        )
        return SupportReport(snapshot: snapshot)
    }

    private func editSetup(_ original: DisplaySetup, replacingWith updated: DisplaySetup?) throws {
        // A confirmation shown before an import cannot overwrite a newer snapshot.
        guard let index = setups.firstIndex(of: original) else { throw WorkspaceError.changedSetup }
        var result = setups
        if let updated {
            result[index] = updated
        } else {
            result.remove(at: index)
        }
        try replaceSetups(result)
    }

    func importSetups(_ data: Data) {
        perform {
            let imported = try SetupBackup.decode(data)
            var result = preferences.setups
            for setup in imported.setups {
                if let index = result.firstIndex(where: { $0.id == setup.id }) {
                    result[index] = setup
                } else {
                    result.append(setup)
                }
            }
            try replaceSetups(result)
            let count = imported.setups.count
            statusMessage = "Imported \(count) setup\(count == 1 ? "" : "s")."
        }
    }

    private func replaceSetups(_ result: [DisplaySetup]) throws {
        guard result.count <= 50 else { throw WorkspaceError.tooManySetups }
        // Two valid imports can combine into a library too large to export.
        _ = try SetupBackup(setups: result).encoded()
        var updated = preferences
        updated.setups = result
        try preferenceStore.save(updated)
        appearanceSave?.cancel()
        appearanceSave = nil
        let slots = DisplayHotkeys.Action.setupKeys.count
        let changedSlots = min(slots, setups.count) != min(slots, result.count)
        preferences = updated
        if changedSlots && preferences.previewShortcutsEnabled { updateHotkeys() }
    }

    func exportSetups() throws -> Data { try SetupBackup(setups: setups).encoded() }

    func applySetup(_ setup: DisplaySetup) {
        perform {
            guard !hasPendingChange else { throw WorkspaceError.pendingChange }
            guard virtualDisplay.displayID == nil else { throw VirtualDisplayError.transientSetup }
            try setup.validate()
            var proposed = try currentConfiguration()
            var appearance = appearances
            for saved in setup.displays {
                guard let display = displays.first(where: { $0.settingsKey == saved.identity })
                else {
                    throw WorkspaceError.missingDisplay(saved.name)
                }
                guard let mode = saved.mode.resolve(in: modes.fetchModes(for: display.id))
                else {
                    throw WorkspaceError.missingMode(saved.name)
                }
                guard let index = proposed.firstIndex(where: { $0.displayID == display.id }) else {
                    throw WorkspaceError.invalidLayout
                }
                proposed[index].mode = mode
                proposed[index].origin = CGPoint(x: saved.x, y: saved.y)
                proposed[index].mirrorSourceID =
                    displays.first(where: { $0.settingsKey == saved.mirrorSource })?.id ?? 0
                appearance[display.id] = saved.appearance
            }
            guard setup.displays.count == displays.count else { throw WorkspaceError.invalidLayout }
            try preview(proposed, appearance: appearance, name: setup.name)
        }
    }

    func place(
        _ id: CGDirectDisplayID, relativeTo reference: CGDirectDisplayID,
        at placement: DisplayPlacement
    ) {
        perform {
            let layout = try DisplayLayout.placing(
                id, relativeTo: reference, at: placement, in: currentConfiguration())
            try preview(layout, appearance: appearances, name: "Display arrangement")
        }
    }

    func makeMain(_ id: CGDirectDisplayID) {
        perform {
            let layout = try DisplayLayout.makingMain(id, in: currentConfiguration())
            try preview(layout, appearance: appearances, name: "Main display")
        }
    }

    func mirror(_ id: CGDirectDisplayID, source: CGDirectDisplayID?) {
        perform {
            var layout = try currentConfiguration()
            guard let index = layout.firstIndex(where: { $0.displayID == id }) else {
                throw WorkspaceError.invalidLayout
            }
            if let source {
                let wasMain = layout[index].origin == .zero && layout[index].mirrorSourceID == 0
                layout[index].mirrorSourceID = source
                if wasMain { layout = try DisplayLayout.makingMain(source, in: layout) }
            } else {
                DisplayLayout.extend(index, in: &layout)
            }
            try preview(
                layout, appearance: appearances,
                name: source == nil ? "Extended desktop" : "Display mirroring")
        }
    }

    private func isMirrored(_ display: DisplayInfo, in live: [DisplayInfo]) -> Bool {
        live.contains {
            ($0.id == display.id && $0.mirrorSourceID != 0) || $0.mirrorSourceID == display.id
        }
    }

    private func previewMirroredMode(_ mode: DisplayMode, on display: DisplayInfo) throws -> Bool {
        let live = try liveInventory()
        guard
            let target = live.first(where: {
                $0.id == display.id && $0.settingsKey == display.settingsKey
            })
        else { throw WorkspaceError.invalidLayout }
        guard isMirrored(target, in: live) else { return false }
        // Quartz can change the modes of other members in a mirror set. Capture
        // the entire desktop so every affected screen participates in recovery.
        var layout = try currentConfiguration()
        guard let index = layout.firstIndex(where: { $0.displayID == mode.displayID }) else {
            throw WorkspaceError.invalidLayout
        }
        layout[index].mode = mode
        try preview(layout, appearance: appearances, name: "Mirrored resolution")
        return true
    }

    private func currentConfiguration() throws -> [DisplayConfiguration] {
        let live = try liveInventory()
        guard !live.isEmpty, live.count == displays.count,
            Set(live.map(\.settingsKey)).count == live.count,
            live.allSatisfy({ screen in
                displays.contains { $0.id == screen.id && $0.settingsKey == screen.settingsKey }
            })
        else { throw WorkspaceError.invalidLayout }
        return try live.map {
            guard let mode = modes.currentMode(for: $0.id) else {
                throw WorkspaceError.missingMode($0.name)
            }
            return DisplayConfiguration(
                displayID: $0.id, mode: mode, origin: $0.bounds.origin,
                mirrorSourceID: $0.mirrorSourceID, identity: $0.settingsKey)
        }
    }

    private func beginRecovery(
        _ scope: PreviewRecoveryStore.Scope,
        original: [DisplayConfiguration], automatic: Bool = false
    ) throws {
        guard let recoveryStore else { return }
        do {
            try recoveryStore.begin(
                scope, original: original, displays: displays, appearances: appearances,
                virtualID: virtualDisplay.displayID, automatic: automatic)
        } catch let error as WorkspaceError {
            throw error
        } catch {
            throw WorkspaceError.recoveryUnavailable
        }
    }

    private func endRecovery(_ scope: PreviewRecoveryStore.Scope, verified: Bool = true) {
        guard let recoveryStore else { return }
        do { try recoveryStore.finish(scope, verified: verified) } catch {
            errorMessage = error.localizedDescription
        }
        // If the temporary desktop disappears mid-preview, let the live
        // rollback finish before showing the separate recovery prompt.
        hasInterruptedPreview =
            recoveryStore.needsAttention && !(scope == .virtual && hasLivePreview)
    }

    func restoreInterruptedPreview() {
        guard hasInterruptedPreview, let recoveryStore, !sleeping else { return }
        perform {
            // Refresh while the recovery flag still suppresses all automatic reconnect writes.
            try refreshInventory()
            try recoveryStore.restore(
                provider: provider, modes: modes, switcher: switcher,
                configuration: configurationService
            ) { original, id in
                let reset = preferences.appearanceResetForSnapshot == recoveryStore.snapshotID
                applyAppearance(reset ? DisplayAppearance() : original, to: id)
            }
            hasInterruptedPreview = false
            refresh()
            statusMessage = "Original display settings restored."
        }
    }

    func discardInterruptedPreview() {
        guard hasInterruptedPreview, let recoveryStore else { return }
        perform {
            try recoveryStore.discard()
            hasInterruptedPreview = false
            statusMessage = "Recovery copy discarded. Current settings kept."
        }
    }

    private func preview(
        _ proposed: [DisplayConfiguration], appearance: [CGDirectDisplayID: DisplayAppearance],
        name: String
    ) throws {
        guard !hasPendingChange else { throw WorkspaceError.pendingChange }
        let original = try currentConfiguration()
        try DisplayLayout.validate(original)
        try DisplayLayout.validate(proposed)
        try beginRecovery(.layout, original: original)
        do {
            try configurationService.apply(proposed)
        } catch {
            let live = (try? liveInventory()) ?? []
            let unchanged = original.allSatisfy { entry in
                live.contains { entry.matches($0, mode: modes.currentMode(for: $0.id)) }
            }
            endRecovery(.layout, verified: unchanged)
            throw error
        }
        pending = PendingConfiguration(
            original: original,
            identities: Dictionary(uniqueKeysWithValues: displays.map { ($0.id, $0.settingsKey) }),
            originalAppearance: appearances, deadline: Date().addingTimeInterval(15))
        previewName = name
        secondsRemaining = 15
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.advancePreview() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        try refreshInventory()
        // A transaction can trigger hotplug before it returns. Reconcile the live
        // identities before applying any of the proposed software overlays.
        guard let pending, pending.matches(displays) else { return }
        for display in displays {
            applyAppearance(appearance[display.id] ?? DisplayAppearance(), to: display.id)
        }
        self.pending?.readyToKeep = true
    }

    func confirmConfiguration() {
        guard let pending else { return }
        guard pending.readyToKeep, pending.matches(displays) else {
            errorMessage = "The displays changed during the preview. Revert to finish recovery."
            return
        }
        let actual: [DisplayConfiguration]
        do { actual = try currentConfiguration() } catch {
            errorMessage = error.localizedDescription
            return
        }
        for current in actual {
            guard let identity = pending.identities[current.displayID],
                let display = displays.first(where: { $0.id == current.displayID }),
                canRestore(display), current.mirrorSourceID == 0,
                !actual.contains(where: { $0.mirrorSourceID == current.displayID })
            else { continue }
            preferences.displays[identity, default: DisplayPreference()].preferredMode =
                SavedDisplayMode(current.mode)
            preferences.displays[identity, default: DisplayPreference()].appearance = appearance(
                for: current.displayID)
        }
        finishPreview()
        errorMessage = nil
        persist()
        refresh()
        statusMessage = "Display settings kept."
    }

    func revertConfiguration() {
        guard pending != nil else { return }
        recoverConfiguration()
        if pending == nil { refresh() }
    }

    /// A separate, explicitly confirmed escape after a failed rollback.
    /// Never save a partially restored layout as a reconnect preference.
    func acceptCurrentLayoutAfterFailure() {
        guard pending != nil, secondsRemaining == 0 else { return }
        perform {
            try DisplayLayout.validate(currentConfiguration())
            finishPreview()
            refresh()
            statusMessage = "Current layout kept for this session."
        }
    }

    private func recoverConfiguration() {
        guard let pending else { return }
        timer?.invalidate()
        timer = nil
        secondsRemaining = 0
        guard let live = try? liveInventory() else {
            errorMessage = "Could not restore the display setup. Refresh and try Revert again."
            return
        }
        let connected = Set(
            live.filter { pending.identities[$0.id] == $0.settingsKey }.map(\.id))
        var original = pending.original.filter { connected.contains($0.displayID) }
        for index in original.indices
        where original[index].mirrorSourceID != 0
            && !connected.contains(original[index].mirrorSourceID)
        {
            DisplayLayout.extend(index, in: &original)
        }
        do {
            // An empty inventory can also mean a transient CoreGraphics failure on wake.
            guard !live.isEmpty else { throw WorkspaceError.restoreUnverified }
            if !original.isEmpty {
                if !original.contains(where: { $0.origin == .zero && $0.mirrorSourceID == 0 }),
                    let first = original.first(where: { $0.mirrorSourceID == 0 })
                {
                    original = try DisplayLayout.makingMain(first.displayID, in: original)
                }
                try DisplayLayout.validate(original)
                try configurationService.apply(original)
                let observed = try liveInventory()
                for entry in original {
                    guard let screen = observed.first(where: { $0.id == entry.displayID }),
                        entry.matches(screen, mode: modes.currentMode(for: entry.displayID))
                    else { throw WorkspaceError.restoreUnverified }
                }
            }
            for id in connected {
                applyAppearance(pending.originalAppearance[id] ?? DisplayAppearance(), to: id)
            }
            finishPreview(verified: original.count == pending.original.count)
            errorMessage = nil
            statusMessage =
                original.count == pending.original.count
                ? "Previous display settings restored."
                : "Displays changed. Restored \(original.count) of \(pending.original.count) displays."
        } catch {
            errorMessage =
                "Could not restore the display setup. Try Revert again. \(error.localizedDescription)"
        }
    }

    func advancePreview(now: Date = Date()) {
        guard let pending else { return }
        secondsRemaining = max(0, Int(ceil(pending.deadline.timeIntervalSince(now))))
        if secondsRemaining == 0 { revertConfiguration() }
    }

    private func finishPreview(verified: Bool = true) {
        endRecovery(.layout, verified: verified)
        timer?.invalidate()
        timer = nil
        pending = nil
        previewName = nil
        secondsRemaining = 0
    }

    func setShortcutsEnabled(_ enabled: Bool) {
        preferences.shortcutsEnabled = enabled
        updateHotkeys()
        persist()
    }

    func setPreviewShortcutsEnabled(_ enabled: Bool) {
        preferences.previewShortcutsEnabled = enabled
        updateHotkeys()
        persist()
    }

    func setupShortcut(for setup: DisplaySetup) -> String? {
        guard preferences.previewShortcutsEnabled,
            let index = setups.firstIndex(where: { $0.id == setup.id }),
            DisplayHotkeys.Action.setupKeys.indices.contains(index)
        else { return nil }
        return DisplayHotkeys.Action.setupKeys[index].chord
    }

    private func updateHotkeys() {
        guard let hotkeys else { return }
        hotkeys.stop()
        shortcutError = nil
        guard preferences.shortcutsEnabled || preferences.previewShortcutsEnabled else { return }
        do {
            try hotkeys.start { [weak self] action, pointerID in
                self?.handleShortcut(action, pointerID: pointerID)
            }
        } catch {
            shortcutError = error.localizedDescription
            preferences.shortcutsEnabled = false
            preferences.previewShortcutsEnabled = false
            persist()
            return
        }
        var errors: [String] = []
        if preferences.shortcutsEnabled {
            do {
                try hotkeys.register(DisplayHotkeys.Action.brightness)
            } catch {
                preferences.shortcutsEnabled = false
                errors.append("Brightness shortcuts are off. \(error.localizedDescription)")
            }
        }
        if preferences.previewShortcutsEnabled {
            do {
                let slots = DisplayHotkeys.Action.setupKeys.prefix(setups.count)
                try hotkeys.register([.previousFavorite, .nextFavorite] + slots)
            } catch {
                preferences.previewShortcutsEnabled = false
                errors.append("Preview shortcuts are off. \(error.localizedDescription)")
            }
        }
        if !errors.isEmpty {
            if !preferences.shortcutsEnabled && !preferences.previewShortcutsEnabled {
                hotkeys.stop()
            }
            shortcutError = errors.joined(separator: "\n")
            persist()
        }
    }

    private func handleShortcut(_ action: DisplayHotkeys.Action, pointerID: CGDirectDisplayID?) {
        let targetID = pointerID ?? selectedDisplay?.id
        if DisplayHotkeys.Action.brightness.contains(action) {
            guard preferences.shortcutsEnabled else { return }
            if action == .reset {
                resetAppearance()
            } else if let targetID {
                let delta = action == .increase ? 0.05 : -0.05
                setBrightness(appearance(for: targetID).brightness + delta, for: targetID)
            }
            return
        }
        guard preferences.previewShortcutsEnabled else { return }
        if let index = DisplayHotkeys.Action.setupKeys.firstIndex(of: action) {
            guard setups.indices.contains(index) else { return }
            applySetup(setups[index])
        } else {
            previewFavorite(on: targetID, previous: action == .previousFavorite)
        }
        // Surface Keep/Revert or the reason the shortcut could not start a preview.
        onShortcutPreview?()
    }

    private func previewFavorite(on id: CGDirectDisplayID?, previous: Bool) {
        guard let id, let controller = controllers[id] else {
            errorMessage = "The display under your pointer changed. Refresh and try again."
            return
        }
        guard !hasPendingChange || controller.showingConfirmation else {
            errorMessage = WorkspaceError.pendingChange.localizedDescription
            return
        }
        errorMessage = nil
        statusMessage = nil
        selectedDisplayID = id
        let favorites = controller.favorites
        guard !favorites.isEmpty else {
            errorMessage = "Star a resolution on \(controller.display.name) to use this shortcut."
            return
        }
        let next: Int
        if let index = favorites.firstIndex(where: { $0.id == controller.currentMode?.id }) {
            next = (index + (previous ? -1 : 1) + favorites.count) % favorites.count
        } else {
            next = previous ? favorites.count - 1 : 0
        }
        guard favorites[next].id != controller.currentMode?.id else {
            statusMessage = "This display is already using its only starred resolution."
            return
        }
        controller.applyFavorite(favorites[next])
    }

    func identifyDisplays() { identifier.show(displays) }

    func prepareForTermination() -> Bool {
        guard !hardwareWrites.isWriting else {
            errorMessage = "Wait for the monitor change to finish, then quit again."
            return false
        }
        if pending != nil { recoverConfiguration() }
        guard pending == nil else { return false }
        for controller in controllers.values where controller.showingConfirmation {
            controller.revertModeChange()
            if controller.showingConfirmation {
                errorMessage =
                    controller.errorMessage
                    ?? "Revert the active display preview before quitting."
                return false
            }
        }
        guard !virtualDisplay.isBusy else {
            errorMessage = "Wait for the virtual display to finish connecting, then quit again."
            return false
        }
        do {
            try virtualDisplay.remove()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func shutdown() {
        refreshTask?.cancel()
        _ = prepareForTermination()
        if appearanceSave != nil { persist() }
        for controller in hardwareControllers.values { controller.invalidate() }
        appearanceService.reset()
        hotkeys?.stop()
        identifier.dismiss()
    }

    private func persist() {
        appearanceSave?.cancel()
        appearanceSave = nil
        do { try preferenceStore.save(preferences) } catch {
            errorMessage = "Could not save preferences: \(error.localizedDescription)"
        }
    }

    private func perform(_ action: () throws -> Void) {
        errorMessage = nil
        statusMessage = nil
        do { try action() } catch { errorMessage = error.localizedDescription }
    }
}
