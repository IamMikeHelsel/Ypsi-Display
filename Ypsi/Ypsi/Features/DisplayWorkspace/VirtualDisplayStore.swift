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

    nonisolated static var nativeDriver: NativeVirtualScreen.Type? {
        NSClassFromString("YPVirtualDisplayDriver") as? NativeVirtualScreen.Type
    }

    private let provider: DisplayInventoryProviding
    private let modes: DisplayModeProviding
    private let configurationService: DisplayConfigurationApplying
    private let driver: NativeVirtualScreen.Type?
    private var handle: NativeVirtualScreen?
    private var baseline: [DisplayConfiguration] = []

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
        if let screen { return screen.settingsKey == display.settingsKey }
        return isBusy
    }

    func create(_ request: VirtualDisplayRequest) async throws {
        guard !isBusy, handle == nil else { throw VirtualDisplayError.alreadyActive }
        guard let driver, driver.isAvailable else { throw VirtualDisplayError.unavailable }
        notice = nil
        let original = try snapshot()
        isBusy = true
        defer { isBusy = false }
        guard
            let newScreen = driver.screen(
                named: request.name, width: UInt32(request.width), height: UInt32(request.height),
                refreshRate: UInt32(request.refreshRate))
        else { throw VirtualDisplayError.rejected }
        guard newScreen.displayID != 0,
            !original.contains(where: { $0.displayID == newScreen.displayID })
        else {
            newScreen.invalidate()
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
                    let observed = provider.fetchDisplays().first(where: {
                        $0.id == newScreen.displayID
                    }),
                    request.matches(observed)
                {
                    screen = observed
                    return
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            throw VirtualDisplayError.readback
        } catch {
            invalidate()
            throw error
        }
    }

    func reconcile(displays: [DisplayInfo]) {
        guard !isBusy, let handle else { return }
        if !handle.isOnline {
            invalidate()
            notice = "macOS disconnected the virtual display."
        } else if let current = displays.first(where: owns) {
            screen = current
            notice = nil
        } else {
            notice = "Waiting for macOS to report the virtual display. Refresh to check again."
        }
    }

    func remove() throws {
        guard !isBusy else { throw WorkspaceError.pendingChange }
        guard let handle else { return }
        if handle.isOnline {
            let live = provider.fetchDisplays()
            guard let virtual = live.first(where: owns) else { throw VirtualDisplayError.restore }
            if virtual.isMainDisplay || virtual.mirrorSourceID != 0
                || live.contains(where: { $0.mirrorSourceID == virtual.id })
            {
                try restore(virtual, live: live)
            }
        }
        invalidate()
    }

    private func invalidate() {
        handle?.invalidate()
        handle = nil
        baseline = []
        screen = nil
        notice = nil
    }

    private func snapshot() throws -> [DisplayConfiguration] {
        let displays = provider.fetchDisplays()
        guard !displays.isEmpty, displays.count < 16,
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
                let available = modes.fetchModes(for: original.displayID).first(where: {
                    SavedDisplayMode(original.mode).matches($0)
                })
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
        let observed = provider.fetchDisplays()
        guard
            observed.contains(where: {
                owns($0) && !$0.isMainDisplay && $0.mirrorSourceID == 0
            }),
            baseline.allSatisfy({ expected in
                observed.contains { display in
                    expected.matches(display, mode: modes.currentMode(for: display.id))
                }
            })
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

    func removeVirtualDisplay() {
        guard !hasPendingChange else {
            errorMessage = WorkspaceError.pendingChange.localizedDescription
            return
        }
        errorMessage = nil
        statusMessage = nil
        do { try virtualDisplay.remove() } catch {
            errorMessage = error.localizedDescription
        }
        refresh()
    }
}
