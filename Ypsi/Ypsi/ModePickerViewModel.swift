import Combine
import CoreGraphics
import Foundation

@MainActor
final class ModePickerViewModel: ObservableObject {
    @Published private(set) var groupedModes: [DisplayModeGroup] = []
    @Published private(set) var allModes: [DisplayMode] = []
    @Published private(set) var favorites: [DisplayMode] = []
    @Published private(set) var currentMode: DisplayMode?
    @Published var sliderIndex = 0 {
        didSet {
            guard sliderIndex != oldValue, !suppressSliderSelection,
                groupedModes.indices.contains(sliderIndex)
            else { return }
            applyFavorite(preferredMode(in: groupedModes[sliderIndex].modes))
        }
    }
    @Published private(set) var isApplying = false
    @Published var errorMessage: String?
    @Published private(set) var showingConfirmation = false
    @Published private(set) var confirmationSecondsRemaining = 0

    var onConfirmed: ((DisplayMode) -> Void)?
    var beforeModeChange: ((DisplayMode, _ automatic: Bool) throws -> Void)?
    var onModeFinished: ((_ verified: Bool) -> Void)?
    var canApply: () -> Bool = { true }
    var canPersistConfirmedMode: () -> Bool = { true }
    var previewMirroredMode: ((DisplayMode) throws -> Bool)?
    var isDisplayConnected: (_ requireIndependent: Bool) throws -> Bool = { _ in true }
    let display: DisplayInfo
    private let provider: DisplayModeProviding
    private let switcher: DisplayModeSwitching
    private let favoritesStore: DisplayFavoriteStoring
    private var favoritesSet: Set<String> = []
    private var hasLoaded = false
    private var suppressSliderSelection = false
    private var rollbackMode: DisplayMode?
    private var confirmationTimer: Timer?
    private var deadline: Date?

    init(
        display: DisplayInfo, provider: DisplayModeProviding, switcher: DisplayModeSwitching,
        favoritesStore: DisplayFavoriteStoring
    ) {
        self.display = display
        self.provider = provider
        self.switcher = switcher
        self.favoritesStore = favoritesStore
    }

    deinit { confirmationTimer?.invalidate() }

    var refreshChoices: [DisplayMode] {
        guard let currentMode else { return [] }
        // The system can report several flag/encoding variants at a single rate.
        // Keep the actual mode as the picker's tag even when another variant sorts first.
        var seen: Set<String> = [currentMode.refreshLabel ?? "Automatic"]
        let alternatives = allModes.filter {
            $0.pointSize == currentMode.pointSize && $0.pixelSize == currentMode.pixelSize
                && $0.isHiDPI == currentMode.isHiDPI
        }.filter { seen.insert($0.refreshLabel ?? "Automatic").inserted }
        return ([currentMode] + alternatives).sorted(by: DisplayMode.sort)
    }

    func loadIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true
        reload()
    }

    func reload() {
        var seen = Set<String>()
        allModes = provider.fetchModes(for: display.displayID).filter {
            seen.insert($0.id).inserted
        }
        favoritesSet = favoritesStore.favorites(for: display.displayID)
        favorites = allModes.filter { favoritesSet.contains($0.id) }.sorted(by: DisplayMode.sort)
        // Never replace the original rollback snapshot on a reconfiguration callback.
        if !showingConfirmation {
            currentMode = provider.currentMode(for: display.displayID)
        }
        setSlider(to: currentMode)
    }

    func toggleFavorite(mode: DisplayMode) {
        guard validateConnection() else { return }
        favoritesStore.setFavorite(
            mode.id, isFavorite: !favoritesSet.contains(mode.id), for: display.displayID)
        favoritesSet = favoritesStore.favorites(for: display.displayID)
        favorites = allModes.filter { favoritesSet.contains($0.id) }.sorted(by: DisplayMode.sort)
    }

    func modeIsFavorite(_ mode: DisplayMode) -> Bool { favoritesSet.contains(mode.id) }

    func applyFavorite(_ mode: DisplayMode) {
        guard validateConnection() else { return }
        guard canApply() else {
            errorMessage = WorkspaceError.pendingChange.localizedDescription
            setSlider(to: currentMode)
            return
        }
        guard !isApplying, mode.displayID == display.displayID else { return }
        guard mode.id != currentMode?.id else {
            setSlider(to: currentMode)
            return
        }
        guard
            let available = provider.fetchModes(for: display.id).first(where: {
                $0.displayID == display.id && $0.id == mode.id
            })
        else {
            errorMessage = "That mode is no longer available. Refresh and choose another."
            setSlider(to: currentMode)
            return
        }
        guard let before = rollbackMode ?? provider.currentMode(for: display.displayID) else {
            errorMessage = "Could not capture the current display mode. Refresh and try again."
            setSlider(to: currentMode)
            return
        }
        isApplying = true
        defer { isApplying = false }
        do {
            if try previewMirroredMode?(available) == true {
                errorMessage = nil
                return
            }
            try beforeModeChange?(before, false)
            try switcher.apply(mode: available, matching: display.settingsKey)
            rollbackMode = before
            currentMode = available
            setSlider(to: available)
            errorMessage = nil
            showingConfirmation = true
            startRollbackTimer()
        } catch {
            handleSwitchFailure(error, original: before)
        }
    }

    func confirmModeChange() {
        guard showingConfirmation, validateConnection() else { return }
        guard let observed = provider.currentMode(for: display.displayID) else {
            errorMessage = "Could not read the active mode. Revert or wait for automatic recovery."
            return
        }
        clearPreview()
        currentMode = observed
        setSlider(to: observed)
        errorMessage = nil
        guard canPersistConfirmedMode() else { return }
        favoritesStore.setLastUsedModeID(observed.id, for: display.displayID)
        onConfirmed?(observed)
    }

    func acceptCurrentModeAfterFailure() {
        guard showingConfirmation, confirmationSecondsRemaining == 0 else { return }
        do {
            guard try isDisplayConnected(false),
                let observed = provider.currentMode(for: display.id),
                observed.displayID == display.id
            else { throw WorkspaceError.inventoryUnavailable }
            // The user may have fixed a mirror set outside Ypsi. Never write
            // to that group or save its temporary timing for later reconnect.
            currentMode = observed
            setSlider(to: observed)
            clearPreview()
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    func revertModeChange() {
        guard let original = rollbackMode else { return }
        stopRollbackTimer()
        guard validateConnection() else { return }
        do {
            guard
                let mode = SavedDisplayMode(original).resolve(
                    in: provider.fetchModes(for: display.id)),
                mode.displayID == display.id
            else { throw WorkspaceError.missingMode(display.name) }
            try switcher.apply(mode: mode, matching: display.settingsKey)
            guard validateConnection() else { return }
            let observed = provider.currentMode(for: display.id)
            currentMode = observed
            setSlider(to: observed)
            guard let observed, SavedDisplayMode(original).matches(observed) else {
                throw WorkspaceError.restoreUnverified
            }
            clearPreview()
            errorMessage = nil
        } catch {
            // Keep the snapshot and Revert action available for a retry.
            errorMessage =
                "Could not restore the previous mode. Try Revert again. \(error.localizedDescription)"
        }
    }

    /// Explicitly opted-in reconnect restoration uses only a previously confirmed, available mode.
    func restoreConfirmedMode(_ saved: SavedDisplayMode) {
        guard validateConnection(requireIndependent: true), !showingConfirmation, canApply() else {
            return
        }
        guard let mode = saved.resolve(in: provider.fetchModes(for: display.id)),
            mode.displayID == display.id
        else {
            errorMessage =
                "The saved mode is unavailable. This display's current settings were kept."
            return
        }
        guard let before = provider.currentMode(for: display.id) else {
            errorMessage = "Could not read the current mode. Reconnect settings were skipped."
            return
        }
        guard !saved.matches(before) else { return }
        do {
            try beforeModeChange?(before, true)
            try switcher.apply(mode: mode, matching: display.settingsKey)
            // Keep a recovery snapshot until the opted-in write has verified readback.
            rollbackMode = before
            showingConfirmation = true
            startRollbackTimer()
            guard validateConnection() else { return }
            let observed = provider.currentMode(for: display.id)
            currentMode = observed
            setSlider(to: observed)
            guard let observed, saved.matches(observed) else {
                errorMessage = "macOS did not confirm the saved mode after reconnecting."
                if observed.map({ SavedDisplayMode(before).matches($0) }) == true {
                    clearPreview()
                }
                return
            }
            clearPreview()
            errorMessage = nil
        } catch {
            handleSwitchFailure(error, original: before)
        }
    }

    private func handleSwitchFailure(_ error: Error, original: DisplayMode) {
        errorMessage = userMessage(error)
        if case DisplayModeSwitchError.failedToRollback = error {
            // The switcher could not undo the failed write. Keep recovery available
            // even if this was the user's first selection or an opted-in reconnect.
            rollbackMode = original
            currentMode = provider.currentMode(for: display.id)
            showingConfirmation = true
            startRollbackTimer()
        } else if rollbackMode == nil {
            let observed = provider.currentMode(for: display.id)
            onModeFinished?(observed.map { SavedDisplayMode(original).matches($0) } == true)
        }
        setSlider(to: currentMode)
    }

    func disconnected() {
        clearPreview(verified: false)
    }

    private func clearPreview(verified: Bool = true) {
        if rollbackMode != nil { onModeFinished?(verified) }
        stopRollbackTimer()
        showingConfirmation = false
        rollbackMode = nil
    }

    private func validateConnection(requireIndependent: Bool = false) -> Bool {
        do {
            guard try isDisplayConnected(requireIndependent || showingConfirmation) else {
                disconnected()
                currentMode = nil
                errorMessage = "The connected display changed. Refresh before adjusting it."
                return false
            }
            return true
        } catch {
            // A transient read failure or a newly mirrored peer is not a disconnect.
            errorMessage = error.localizedDescription
            return false
        }
    }

    func advanceConfirmation(now: Date = Date()) {
        guard let deadline else { return }
        confirmationSecondsRemaining = max(0, Int(ceil(deadline.timeIntervalSince(now))))
        if confirmationSecondsRemaining == 0 { revertModeChange() }
    }

    func matchScale(to reference: DisplayInfo) {
        let compatible = scalingModes(relativeTo: currentMode)
        let candidates = compatible.filter(\.isHiDPI)
        let choices = candidates.isEmpty ? compatible : candidates
        if let nearest = choices.min(by: {
            abs($0.pointSize.width - reference.currentPointSize.width)
                < abs($1.pointSize.width - reference.currentPointSize.width)
        }) {
            let peers = choices.filter { $0.pointSize == nearest.pointSize }
            applyFavorite(preferredMode(in: peers))
        }
    }

    private func preferredMode(in modes: [DisplayMode]) -> DisplayMode {
        let hiDPI = modes.filter(\.isHiDPI)
        let choices = hiDPI.isEmpty ? modes : hiDPI
        return choices.first(where: {
            SavedDisplayMode.sameRefresh($0.refreshRate, currentMode?.refreshRate)
        })
            ?? choices.max(by: { ($0.refreshRate ?? 0) < ($1.refreshRate ?? 0) })!
    }

    private func groupModes(_ modes: [DisplayMode]) -> [DisplayModeGroup] {
        Dictionary(grouping: modes) {
            DisplayModeGroup.Key(
                pointWidth: Int($0.pointSize.width), pointHeight: Int($0.pointSize.height))
        }.map { key, modes in
            DisplayModeGroup(
                key: key, modes: modes.sorted(by: DisplayMode.sort),
                primaryMode: preferredMode(in: modes))
        }.sorted {
            $0.key.pointWidth == $1.key.pointWidth
                ? $0.key.pointHeight < $1.key.pointHeight : $0.key.pointWidth < $1.key.pointWidth
        }
    }

    /// Scaling should change text size, not switch a wide monitor to a stretched
    /// 4:3 timing. Accommodate macOS rounding one dimension by a point.
    private func scalingModes(relativeTo current: DisplayMode?) -> [DisplayMode] {
        guard let current, current.pointSize.width > 0, current.pointSize.height > 0 else {
            return []
        }
        let aspect = current.pointSize.width / current.pointSize.height
        return allModes.filter { mode in
            let size = mode.pointSize
            if size == current.pointSize { return true }
            return min(size.width, size.height) >= 600
                && abs(size.width / aspect - size.height) <= max(1, 1 / aspect)
        }
    }

    private func setSlider(to mode: DisplayMode?) {
        groupedModes = groupModes(scalingModes(relativeTo: mode))
        guard let mode,
            let index = groupedModes.firstIndex(where: {
                $0.primaryMode.pointSize == mode.pointSize
            })
        else {
            groupedModes = []
            return
        }
        suppressSliderSelection = true
        sliderIndex = index
        suppressSliderSelection = false
    }

    private func startRollbackTimer() {
        stopRollbackTimer()
        deadline = Date().addingTimeInterval(15)
        confirmationSecondsRemaining = 15
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.advanceConfirmation() }
        }
        confirmationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopRollbackTimer() {
        confirmationTimer?.invalidate()
        confirmationTimer = nil
        deadline = nil
        confirmationSecondsRemaining = 0
    }

    private func userMessage(_ error: Error) -> String {
        if case DisplayModeSwitchError.failedToApply = error {
            return "The system refused to switch to the selected mode."
        }
        return error.localizedDescription
    }
}

struct DisplayModeGroup: Identifiable, Hashable {
    struct Key: Hashable {
        let pointWidth: Int
        let pointHeight: Int
    }
    let key: Key
    let modes: [DisplayMode]
    let primaryMode: DisplayMode
    var id: String { "\(key.pointWidth)x\(key.pointHeight)" }
    func contains(_ mode: DisplayMode) -> Bool { modes.contains { $0.id == mode.id } }
    var label: String { "Looks like \(key.pointWidth) × \(key.pointHeight)" }
}
