import AppKit
import Carbon
import Combine
import CoreGraphics
import ServiceManagement
import SwiftUI

@MainActor
protocol DisplayHotkeyRegistering: AnyObject {
    func start(action: @escaping (DisplayHotkeys.Action, CGDirectDisplayID?) -> Void) throws
    func register(_ actions: [DisplayHotkeys.Action]) throws
    func stop()
}

@MainActor
final class DisplayHotkeys: DisplayHotkeyRegistering {
    nonisolated enum Action: UInt32 {
        case decrease = 1
        case increase = 2
        case reset = 3
        case previousFavorite
        case nextFavorite
        case firstSetup
        case secondSetup
        case thirdSetup

        static let brightness: [Self] = [.decrease, .increase, .reset]
        static let setupKeys: [Self] = [.firstSetup, .secondSetup, .thirdSetup]

        private var key: (symbol: String, code: Int) {
            switch self {
            case .decrease: return ("↓", kVK_DownArrow)
            case .increase: return ("↑", kVK_UpArrow)
            case .reset: return ("0", kVK_ANSI_0)
            case .previousFavorite: return ("←", kVK_LeftArrow)
            case .nextFavorite: return ("→", kVK_RightArrow)
            case .firstSetup: return ("1", kVK_ANSI_1)
            case .secondSetup: return ("2", kVK_ANSI_2)
            case .thirdSetup: return ("3", kVK_ANSI_3)
            }
        }

        var chord: String { "⌃⌥⌘ " + key.symbol }
        var keyCode: UInt32 { UInt32(key.code) }
    }
    private var action: ((Action, CGDirectDisplayID?) -> Void)?
    private var references: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?

    deinit {
        for reference in references { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
    }

    func start(action: @escaping (Action, CGDirectDisplayID?) -> Void) throws {
        stop()
        var specification = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil,
                    &id)
                guard status == noErr, id.signature == 0x5950_5349 else {
                    return OSStatus(eventNotHandledErr)
                }
                let owner = Unmanaged<DisplayHotkeys>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated {
                    guard let key = Action(rawValue: id.id) else { return }
                    let pointer = NSEvent.mouseLocation
                    let displayID = NSScreen.screens.first(where: {
                        $0.frame.contains(pointer)
                    })?.displayID
                    owner.action?(key, displayID)
                }
                return noErr
            }, 1, &specification, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { throw HotkeyError.unavailable }
        self.action = action
    }

    /// Each opt-in group registers atomically. A collision in one group leaves
    /// previously registered groups working.
    func register(_ actions: [Action]) throws {
        var added: [EventHotKeyRef] = []
        for action in actions {
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x5950_5349, id: action.rawValue)
            let result = RegisterEventHotKey(
                action.keyCode, UInt32(controlKey | optionKey | cmdKey), id,
                GetEventDispatcherTarget(), 0, &reference)
            guard result == noErr, let reference else {
                for addedKey in added { UnregisterEventHotKey(addedKey) }
                throw HotkeyError.conflict(action)
            }
            added.append(reference)
        }
        references.append(contentsOf: added)
    }

    func stop() {
        for reference in references { UnregisterEventHotKey(reference) }
        references.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        action = nil
    }

    enum HotkeyError: LocalizedError {
        case unavailable
        case conflict(Action)
        var errorDescription: String? {
            switch self {
            case .unavailable: return "macOS could not start global shortcuts."
            case .conflict(let action):
                return "Couldn’t register \(action.chord). Another app may already use it."
            }
        }
    }
}

@MainActor
protocol LoginItemService: AnyObject {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

@MainActor
final class LoginLaunchSettings: ObservableObject {
    @Published private var status: SMAppService.Status
    @Published private(set) var errorMessage: String?
    private let service: any LoginItemService
    private var activation: AnyCancellable?

    // macOS keeps the registration when approval is pending or has been revoked.
    var registered: Bool { status == .enabled || needsApproval }
    var needsApproval: Bool { status == .requiresApproval }

    init(
        service: any LoginItemService = SMAppService.mainApp,
        notifications: NotificationCenter = .default
    ) {
        self.service = service
        status = service.status
        activation = notifications.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        let current = service.status
        guard current != status else { return }
        status = current
        errorMessage = nil
    }

    func setRegistered(_ value: Bool) {
        refresh()
        errorMessage = nil
        guard value != registered else { return }
        do {
            if value {
                try service.register()
            } else {
                try service.unregister()
            }
            refresh()
        } catch {
            refresh()
            if value != registered {
                errorMessage = "Could not update launch at login: \(error.localizedDescription)"
            }
        }
    }

    func openApprovalSettings() { SMAppService.openSystemSettingsLoginItems() }
}

@MainActor
final class DisplayIdentifier {
    private var panels: [NSPanel] = []
    private var timer: Timer?

    func show(_ displays: [DisplayInfo]) {
        dismiss()
        for (index, display) in displays.enumerated() {
            guard let screen = NSScreen.screens.first(where: { $0.displayID == display.id }) else {
                continue
            }
            let frame = NSRect(
                x: screen.frame.midX - 160, y: screen.frame.midY - 60, width: 320, height: 120)
            let panel = NSPanel(displayOverlayFrame: frame)
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
            panel.contentView = NSHostingView(
                rootView:
                    VStack(spacing: 8) {
                        Text("\(index + 1)").font(
                            .system(size: 44, weight: .bold, design: .rounded))
                        Text(display.name).font(.headline).lineLimit(1)
                    }
                    .frame(width: 320, height: 120)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22)))
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        let timer = Timer(timeInterval: 3, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in self?.dismiss() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func dismiss() {
        timer?.invalidate()
        timer = nil
        for panel in panels { panel.close() }
        panels.removeAll()
    }
}
