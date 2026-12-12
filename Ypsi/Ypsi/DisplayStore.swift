import Combine
import CoreGraphics
import SwiftUI

/// A protocol for receiving display reconfiguration events.
@MainActor
protocol DisplayMonitorDelegate: AnyObject {
    func displayConfigurationChanged()
}

/// A monitor that listens for system-level display reconfiguration events.
final class DisplayMonitor {
    private weak var delegate: DisplayMonitorDelegate?
    nonisolated private let onChange: @Sendable (CGDisplayChangeSummaryFlags) -> Void
    private let callback: CGDisplayReconfigurationCallBack = { displayID, flags, userInfo in
        guard let userInfo = userInfo else { return }
        let monitor = Unmanaged<DisplayMonitor>.fromOpaque(userInfo).takeUnretainedValue()

        // Revoke stale hardware requests on the callback thread. UI reconciliation
        // still waits for completed configurations on the main actor.
        monitor.onChange(flags)
        if !flags.contains(.beginConfigurationFlag) {
            Task { @MainActor in
                monitor.delegate?.displayConfigurationChanged()
            }
        }
    }

    init(
        delegate: DisplayMonitorDelegate,
        onChange: @escaping @Sendable (CGDisplayChangeSummaryFlags) -> Void = { _ in }
    ) {
        self.delegate = delegate
        self.onChange = onChange
        let context = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRegisterReconfigurationCallback(callback, context)
    }

    deinit {
        let context = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRemoveReconfigurationCallback(callback, context)
    }
}

/// A centralized store that manages the inventory of connected displays.
///
/// `DisplayStore` acts as a single source of truth for the display information
/// across the application, providing updates whenever the display configuration changes.
@MainActor
final class DisplayStore: ObservableObject, DisplayMonitorDelegate {
    /// The current list of detected displays.
    @Published private(set) var displays: [DisplayInfo] = []

    /// The provider used to fetch display information.
    private let provider: DisplayInventoryProviding

    /// The monitor responsible for hardware change callbacks.
    private var monitor: DisplayMonitor?

    /// Initializes a new `DisplayStore` with the specified inventory provider.
    ///
    /// - Parameter provider: The provider to use for fetching displays.
    ///   Defaults to `CoreGraphicsDisplayInventoryProvider` if nil.
    init(provider: DisplayInventoryProviding? = nil) {
        self.provider = provider ?? CoreGraphicsDisplayInventoryProvider()
        refresh()
        self.monitor = DisplayMonitor(delegate: self)
    }

    /// Triggers a refresh of the display inventory.
    ///
    /// This method queries the provider for the latest display information
    /// and updates the `displays` property.
    func refresh() {
        displays = provider.fetchDisplays()
    }

    // MARK: - DisplayMonitorDelegate

    func displayConfigurationChanged() {
        refresh()
    }
}
