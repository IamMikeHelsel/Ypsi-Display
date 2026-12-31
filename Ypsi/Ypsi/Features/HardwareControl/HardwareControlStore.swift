import Combine
import Foundation
import Synchronization

/// Display callbacks can run while the main actor is busy. Revoke on the
/// callback thread and reopen only after a complete, current inventory.
nonisolated final class HardwareWriteGate: Sendable {
    private struct State {
        var generation: UInt64 = 0
        var suspended = false
        var permit: HardwareWritePermit?
    }
    private let state = Mutex(State())

    var generation: UInt64 { state.withLock { $0.generation } }

    func suspend() {
        state.withLock {
            $0.permit?.revoke()
            $0.suspended = true
            $0.generation &+= 1
        }
    }

    @discardableResult
    func resume(ifGeneration generation: UInt64) -> Bool {
        state.withLock {
            guard $0.generation == generation else { return false }
            $0.suspended = false
            return true
        }
    }

    fileprivate func acquire(ifGeneration generation: UInt64) -> HardwareWritePermit? {
        state.withLock {
            guard !$0.suspended, $0.generation == generation, $0.permit == nil else { return nil }
            let permit = HardwareWritePermit()
            $0.permit = permit
            return permit
        }
    }

    fileprivate func release(_ permit: HardwareWritePermit) {
        state.withLock {
            permit.revoke()
            if $0.permit === permit { $0.permit = nil }
        }
    }
}

/// Held across queueing, the physical change and verification. The workspace
/// also observes this lease, even when its original monitor disappears.
@MainActor
final class HardwareWriteCoordinator: ObservableObject {
    @Published private(set) var isWriting = false
    nonisolated let gate = HardwareWriteGate()

    fileprivate func acquire(ifGeneration generation: UInt64) -> HardwareWritePermit? {
        guard !isWriting, let permit = gate.acquire(ifGeneration: generation) else { return nil }
        isWriting = true
        return permit
    }

    fileprivate func release(_ permit: HardwareWritePermit) {
        gate.release(permit)
        isWriting = false
    }
}

@MainActor
final class HardwareControlStore: ObservableObject {
    @Published private(set) var readings: [DDCControl: DDCReading] = [:]
    @Published private(set) var failures: [DDCControl: String] = [:]
    @Published private(set) var isBusy = false
    @Published private(set) var hasProbed = false
    @Published private(set) var message: String?
    let target: DDCDisplayTarget
    var canWrite: () -> Bool = { true }
    private let transport: any DDCTransport
    private let coordinator: HardwareWriteCoordinator
    let generation: UInt64
    private var activePermit: HardwareWritePermit?
    private var active = true

    init(
        target: DDCDisplayTarget, transport: any DDCTransport,
        coordinator: HardwareWriteCoordinator? = nil
    ) {
        self.target = target
        self.transport = transport
        self.coordinator = coordinator ?? HardwareWriteCoordinator()
        generation = self.coordinator.gate.generation
    }

    func refresh() async {
        guard active, !isBusy else { return }
        isBusy = true
        message = nil
        defer { isBusy = false }
        for control in DDCControl.allCases {
            do {
                let value = try validate(
                    await transport.read(control, target: target), for: control)
                guard active, !Task.isCancelled else { return }
                readings[control] = value
                failures[control] = nil
            } catch {
                guard active, !Task.isCancelled else { return }
                readings[control] = nil
                failures[control] = error.localizedDescription
            }
        }
        hasProbed = true
    }

    func setFraction(_ fraction: Double, for control: DDCControl, expected: DDCReading? = nil) async
    {
        guard active, !isBusy, control.kind == .continuous, let reading = readings[control] else {
            return
        }
        guard expected == nil || reading == expected else {
            message = DDCError.controlChanged.localizedDescription
            return
        }
        do { await write(try reading.rawValue(for: fraction), for: control) } catch {
            message = error.localizedDescription
        }
    }

    func setMuted(_ muted: Bool, expected: DDCReading? = nil) async {
        guard active, !isBusy, let reading = readings[.mute], reading.muteState != nil else {
            return
        }
        guard expected == nil || reading == expected else {
            message = DDCError.controlChanged.localizedDescription
            return
        }
        let desired: DDCMuteState = muted ? .muted : .unmuted
        await write(desired.rawValue, for: .mute)
    }

    func inputChange(to value: UInt16) -> DDCInputChange? {
        guard active, !isBusy, value != 0, let input = readings[.input], input.current != value
        else { return nil }
        return DDCInputChange(target: target, generation: generation, from: input, to: value)
    }

    func inputChange(for text: String) -> DDCInputChange? {
        guard let value = DDCPacket.inputValue(text) else { return nil }
        return inputChange(to: value)
    }

    func setInput(_ change: DDCInputChange) async {
        guard active, !isBusy, change.target == target, change.to != 0 else { return }
        guard change.generation == generation else {
            message = DDCError.displayChanged.localizedDescription
            return
        }
        guard readings[.input] == change.from else {
            message = DDCError.controlChanged.localizedDescription
            return
        }
        await write(change.to, for: .input)
    }

    private func write(_ value: UInt16, for control: DDCControl) async {
        guard active, !isBusy, !Task.isCancelled, let current = readings[control] else { return }
        guard current.current != value else { return }
        guard !coordinator.isWriting else {
            message = "Wait for the pending monitor change to finish."
            return
        }
        guard canWrite() else {
            message = "Finish the pending display preview before changing monitor controls."
            return
        }
        guard let permit = coordinator.acquire(ifGeneration: generation) else {
            message = DDCError.displayChanged.localizedDescription
            return
        }
        activePermit = permit
        isBusy = true
        message = nil
        defer {
            activePermit = nil
            coordinator.release(permit)
            isBusy = false
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await transport.write(
                    control, value: value, expected: current, target: target, permit: permit)
            } onCancel: {
                permit.revoke()
            }
            guard active else { return }
            let observed = try validate(result, for: control)
            guard control.kind == .input || observed.maximum == current.maximum else {
                throw DDCError.controlChanged
            }
            readings[control] = observed
            failures[control] = nil
            if observed.current == value {
                message = "\(control.title) verified on the monitor."
            } else {
                switch control.kind {
                case .input:
                    message = String(
                        format: "The monitor reported input 0x%04X after a request for 0x%04X.",
                        observed.current, value)
                case .mute:
                    if let state = observed.muteState {
                        message = "Monitor mute stayed \(state.label.lowercased()) on the monitor."
                    } else {
                        message = "\(control.title) returned an unexpected value."
                    }
                case .continuous:
                    message =
                        "\(control.title) returned \(observed.current) of \(observed.maximum). "
                        + "You requested \(value)."
                }
            }
        } catch is CancellationError {
            // Cancellation before the first transfer leaves the known value intact.
            return
        } catch {
            guard active else { return }
            // Do not display a requested or stale value as a successful hardware change.
            readings[control] = nil
            failures[control] = error.localizedDescription
            message = error.localizedDescription
        }
    }

    private func validate(_ reading: DDCReading, for control: DDCControl) throws -> DDCReading {
        guard reading.isValid(for: control) else { throw DDCError.invalidReply }
        return reading
    }

    func invalidate() {
        active = false
        activePermit?.revoke()
        readings.removeAll()
        failures.removeAll()
        message = nil
        hasProbed = false
    }
}
