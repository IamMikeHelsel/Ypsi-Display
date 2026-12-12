import Combine
import CoreGraphics
import Foundation

/// The only bridge to the optional Objective-C runtime adapter.
@objc(YPNativeScreen)
public protocol NativeVirtualScreen: AnyObject {
    static var isAvailable: Bool { get }
    @objc(screenNamed:width:height:refreshRate:)
    static func screen(named name: String, width: UInt32, height: UInt32, refreshRate: UInt32)
        -> Self?
    var displayID: CGDirectDisplayID { get }
    var isOnline: Bool { get }
    func invalidate()
}

struct VirtualDisplayRequest: Equatable {
    static let refreshRates = [30, 60]
    let name: String
    let width: Int
    let height: Int
    let refreshRate: Int

    init(name: String, width: Int, height: Int, refreshRate: Int = 60) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...40).contains(trimmed.count), trimmed.utf8.count <= 160,
            trimmed.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw VirtualDisplayError.invalidName }
        guard (800...2560).contains(width), (600...1600).contains(height) else {
            throw VirtualDisplayError.invalidSize
        }
        guard Self.refreshRates.contains(refreshRate) else {
            throw VirtualDisplayError.invalidRefreshRate
        }
        self.refreshRate = refreshRate
        self.name = trimmed
        self.width = width
        self.height = height
    }

    func matches(_ display: DisplayInfo) -> Bool {
        display.currentPointSize == CGSize(width: width, height: height)
            && display.resolution == CGSize(width: width * 2, height: height * 2)
            && SavedDisplayMode.sameRefresh(display.refreshRate, Double(refreshRate))
    }
}

enum VirtualDisplayError: LocalizedError {
    case unavailable
    case invalidName
    case invalidSize
    case invalidRefreshRate
    case alreadyActive
    case rejected
    case readback
    case restore
    case transientSetup

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "This version of macOS doesn’t provide compatible virtual display controls."
        case .invalidName:
            return "Use a single line of 1 to 40 characters for the display name."
        case .invalidSize:
            return "Choose a width of 800–2560 and a height of 600–1600 points."
        case .invalidRefreshRate:
            return "Choose a refresh rate of 30 or 60 Hz."
        case .alreadyActive:
            return "Remove the current virtual display before adding another."
        case .rejected:
            return "macOS couldn’t create that display. Try a smaller size."
        case .readback:
            return
                "macOS didn’t confirm the requested HiDPI size and refresh rate. Try another combination."
        case .restore:
            return
                "Couldn’t verify the original layout. In Display Settings, stop mirroring and choose a physical main display, then try again."
        case .transientSetup:
            return
                "Virtual displays are temporary. Remove the virtual display before saving or applying a setup."
        }
    }
}

@MainActor
final class VirtualDisplayStore: ObservableObject {
    @Published private(set) var screen: DisplayInfo?
    @Published private(set) var isBusy = false
    @Published private(set) var notice: String?
    @Published private(set) var repairedLayout: [DisplayInfo]?
    var beforeCreate: (([DisplayConfiguration]) throws -> Void)?
    var onRelease: ((_ verified: Bool) -> Void)?

    nonisolated static var nativeDriver: NativeVirtualScreen.Type? {
        NSClassFromString("YPVirtualDisplayDriver") as? NativeVirtualScreen.Type
    }

    private let provider: DisplayInventoryProviding
    private let modes: DisplayModeProviding
    private let configurationService: DisplayConfigurationApplying
    private let driver: NativeVirtualScreen.Type?
    private var handle: NativeVirtualScreen?
    private var identity: String?
    private var baseline: [DisplayConfiguration] = []
    // A partial restore may have detached the virtual display before failing.
    // Do not infer that the physical desktops are safe from its role alone.
    @Published private(set) var restorationPending = false

    init(
        provider: DisplayInventoryProviding, modes: DisplayModeProviding,
        configurationService: DisplayConfigurationApplying,
        driver: NativeVirtualScreen.Type? = VirtualDisplayStore.nativeDriver
    ) {
        self.provider = provider
        self.modes = modes
        self.configurationService = configurationService
        self.driver = driver
    }

    var isAvailable: Bool { driver?.isAvailable == true }
    var displayID: CGDirectDisplayID? { handle?.displayID }

    func owns(_ display: DisplayInfo) -> Bool {
        guard display.id == handle?.displayID else { return false }
        if let identity { return identity == display.settingsKey }
        // Reserve the ID until we can identify or safely release a failed creation.
        return true
    }

    func create(_ request: VirtualDisplayRequest) async throws {
        guard !isBusy, handle == nil else { throw VirtualDisplayError.alreadyActive }
        guard let driver, driver.isAvailable else { throw VirtualDisplayError.unavailable }
        notice = nil
        let original = try snapshot(provider.validatedDisplays())
        guard original.count < 16 else { throw WorkspaceError.invalidLayout }
        isBusy = true
        defer { isBusy = false }
        try beforeCreate?(original)
        guard
            let newScreen = driver.screen(
                named: request.name, width: UInt32(request.width), height: UInt32(request.height),
                refreshRate: UInt32(request.refreshRate))
        else {
            onRelease?(true)
            throw VirtualDisplayError.rejected
        }
        guard newScreen.displayID != 0,
            !original.contains(where: { $0.displayID == newScreen.displayID })
        else {
            newScreen.invalidate()
            onRelease?(true)
            throw VirtualDisplayError.rejected
        }
        handle = newScreen
        baseline = original
        do {
            // WindowServer publishes the display ID before the mode. Keep the main
            // run loop free to process display notifications during this interval.
            for _ in 0..<30 {
                try Task.checkCancellation()
                if newScreen.isOnline,
                    let observed = (try? provider.validatedDisplays())?.first(where: {
                        $0.id == newScreen.displayID
                    }),
                    !observed.settingsKey.hasPrefix("session-"), request.matches(observed)
                {
                    identity = observed.settingsKey
                    screen = observed
                    return
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            throw VirtualDisplayError.readback
        } catch {
            // Even an unconfirmed display may already be main or mirrored.
            try restoreAndRelease()
            throw error
        }
    }

    func reconcile(displays: [DisplayInfo]) {
        guard !isBusy, let handle else { return }
        repairedLayout = nil
        if !handle.isOnline {
            screen = nil
            // The driver checks serial, vendor and model too. Losing that metadata
            // temporarily doesn't prove the desktop has gone away.
            if !confirmedAbsent(from: displays) {
                notice = "Couldn’t verify the virtual display. Refresh before retrying removal."
            } else if restorationPending {
                notice =
                    "The virtual display disconnected. Check the layout of your remaining displays."
                if independentPhysicalLayout(displays) { repairedLayout = displays }
            } else {
                invalidate(verified: baselineMatches(displays))
                notice = "macOS disconnected the virtual display."
            }
        } else if let current = displays.first(where: owns) {
            guard !current.settingsKey.hasPrefix("session-") else {
                screen = nil
                notice = WorkspaceError.inventoryUnavailable.localizedDescription
                return
            }
            identity = current.settingsKey
            screen = current
            if restorationPending && independent(current, in: displays) {
                repairedLayout = displays
                notice = "Check the current layout before removing the virtual display."
            } else {
                notice = restorationPending ? VirtualDisplayError.restore.localizedDescription : nil
            }
        } else {
            screen = nil
            notice = "Waiting for macOS to report the virtual display. Refresh to check again."
        }
    }

    func remove(keeping confirmed: [DisplayInfo]? = nil) throws {
        guard !isBusy else { throw WorkspaceError.pendingChange }
        guard let confirmed else {
            do { try restoreAndRelease() } catch {
                // A failed quit does not trigger a workspace refresh.
                if restorationPending {
                    reconcile(displays: (try? provider.validatedDisplays()) ?? [])
                }
                throw error
            }
            return
        }
        // A dialog may stay open through a hotplug or a change in Display Settings.
        // Only the exact layout the user reviewed may bypass a failed restore.
        let live = try provider.validatedDisplays()
        guard restorationPending, let handle, confirmed == repairedLayout, confirmed == live
        else { throw VirtualDisplayError.restore }
        if handle.isOnline {
            guard let virtual = live.first(where: owns), independent(virtual, in: live)
            else { throw VirtualDisplayError.restore }
        } else {
            guard confirmedAbsent(from: live), independentPhysicalLayout(live)
            else { throw VirtualDisplayError.restore }
        }
        invalidate(verified: true)
    }

    private func restoreAndRelease() throws {
        guard let handle else { return }
        repairedLayout = nil
        let live = try provider.validatedDisplays()
        if handle.isOnline {
            guard let virtual = live.first(where: owns),
                !virtual.settingsKey.hasPrefix("session-")
            else { throw VirtualDisplayError.restore }
            identity = virtual.settingsKey
            screen = virtual
            if restorationPending || virtual.isMainDisplay || virtual.mirrorSourceID != 0
                || live.contains(where: { $0.mirrorSourceID == virtual.id })
            {
                restorationPending = true
                if !independent(virtual, in: live) || !baselineMatches(live) {
                    try restore(virtual, live: live)
                }
            } else if !independent(virtual, in: live) {
                throw VirtualDisplayError.restore
            }
            invalidate(verified: true)
        } else {
            guard confirmedAbsent(from: live) else { throw VirtualDisplayError.restore }
            let verified = baselineMatches(live)
            guard !restorationPending || verified else { throw VirtualDisplayError.restore }
            invalidate(verified: verified)
        }
    }

    private func confirmedAbsent(from live: [DisplayInfo]) -> Bool {
        guard let displayID, !live.isEmpty else { return false }
        return !live.contains {
            $0.id == displayID || $0.mirrorSourceID == displayID
                || $0.settingsKey == identity || $0.settingsKey.hasPrefix("session-")
        }
    }

    private func independent(_ virtual: DisplayInfo, in live: [DisplayInfo]) -> Bool {
        return owns(virtual) && !virtual.isMainDisplay && virtual.mirrorSourceID == 0
            && !live.contains { $0.mirrorSourceID == virtual.id }
            && hasMainDesktop(live)
    }

    private func independentPhysicalLayout(_ live: [DisplayInfo]) -> Bool {
        hasMainDesktop(live) && live.allSatisfy { $0.mirrorSourceID == 0 }
            && (try? snapshot(live)) != nil
    }

    private func hasMainDesktop(_ live: [DisplayInfo]) -> Bool {
        let main = live.filter(\.isMainDisplay)
        return main.count == 1 && main[0].mirrorSourceID == 0 && main[0].bounds.origin == .zero
            && Set(live.map(\.id)).count == live.count
            && Set(live.map(\.settingsKey)).count == live.count
            && !live.contains { $0.settingsKey.hasPrefix("session-") }
    }

    private func baselineMatches(_ live: [DisplayInfo]) -> Bool {
        let others = live.filter { !owns($0) }
        return others.count == baseline.count
            && baseline.allSatisfy { expected in
                guard let display = others.first(where: { $0.id == expected.displayID }) else {
                    return false
                }
                return expected.matches(display, mode: modes.currentMode(for: display.id))
            }
    }

    private func invalidate(verified: Bool) {
        handle?.invalidate()
        handle = nil
        identity = nil
        baseline = []
        restorationPending = false
        repairedLayout = nil
        screen = nil
        notice = nil
        onRelease?(verified)
    }

    private func snapshot(_ displays: [DisplayInfo]) throws -> [DisplayConfiguration] {
        guard !displays.isEmpty, displays.count <= 16,
            Set(displays.map(\.settingsKey)).count == displays.count
        else { throw WorkspaceError.invalidLayout }
        let snapshot = try displays.map { display in
            guard !display.settingsKey.hasPrefix("session-") else {
                throw WorkspaceError.unstableIdentity(display.name)
            }
            guard let mode = modes.currentMode(for: display.id) else {
                throw WorkspaceError.missingMode(display.name)
            }
            return DisplayConfiguration(
                displayID: display.id, mode: mode, origin: display.bounds.origin,
                mirrorSourceID: display.mirrorSourceID, identity: display.settingsKey)
        }
        try DisplayLayout.validate(snapshot)
        return snapshot
    }

    /// Restore physical desktops while the virtual desktop is still usable. Never
    /// target a replacement panel, or release the handle on an unverified rollback.
    private func restore(_ virtual: DisplayInfo, live: [DisplayInfo]) throws {
        guard live.count == baseline.count + 1, let mode = modes.currentMode(for: virtual.id)
        else { throw VirtualDisplayError.restore }
        var plan = try baseline.map { original in
            guard
                live.contains(where: {
                    $0.id == original.displayID && $0.settingsKey == original.identity
                }),
                let available = SavedDisplayMode(original.mode).resolve(
                    in: modes.fetchModes(for: original.displayID))
            else { throw VirtualDisplayError.restore }
            var current = original
            current.mode = available
            return current
        }
        plan.append(
            DisplayConfiguration(
                displayID: virtual.id, mode: mode, origin: .zero, identity: virtual.settingsKey))
        DisplayLayout.extend(plan.count - 1, in: &plan)
        try DisplayLayout.validate(plan)
        guard handle?.isOnline == true else { throw VirtualDisplayError.restore }
        try configurationService.apply(plan)
        let observed = try provider.validatedDisplays()
        guard handle?.isOnline == true, let current = observed.first(where: owns),
            independent(current, in: observed), baselineMatches(observed)
        else { throw VirtualDisplayError.restore }
    }
}

extension DisplayWorkspace {
    func createVirtualDisplay(_ request: VirtualDisplayRequest) async {
        guard !hasPendingChange else {
            errorMessage = WorkspaceError.pendingChange.localizedDescription
            return
        }
        errorMessage = nil
        statusMessage = nil
        do {
            try await virtualDisplay.create(request)
        } catch {
            errorMessage = error.localizedDescription
        }
        refresh()
    }

    func removeVirtualDisplay(keeping confirmed: [DisplayInfo]? = nil) {
        guard !hasPendingChange else {
            errorMessage = WorkspaceError.pendingChange.localizedDescription
            return
        }
        errorMessage = nil
        statusMessage = nil
        do { try virtualDisplay.remove(keeping: confirmed) } catch {
            errorMessage = error.localizedDescription
        }
        refresh()
    }
}
