import Combine
import Foundation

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
    private var active = true

    init(target: DDCDisplayTarget, transport: any DDCTransport) {
        self.target = target
        self.transport = transport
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
        guard active, !isBusy, control != .input, let reading = readings[control] else { return }
        guard expected == nil || reading == expected else {
            message = DDCError.controlChanged.localizedDescription
            return
        }
        do { await write(try reading.rawValue(for: fraction), for: control) } catch {
            message = error.localizedDescription
        }
    }

    func inputChange(for text: String) -> DDCInputChange? {
        guard active, !isBusy, let input = readings[.input], let value = DDCPacket.inputValue(text),
            input.current != value
        else { return nil }
        return DDCInputChange(target: target, from: input, to: value)
    }

    func setInput(_ change: DDCInputChange) async {
        guard active, !isBusy, change.target == target, change.to != 0 else { return }
        guard readings[.input] == change.from else {
            message = DDCError.controlChanged.localizedDescription
            return
        }
        await write(change.to, for: .input)
    }

    private func write(_ value: UInt16, for control: DDCControl) async {
        guard active, !isBusy, !Task.isCancelled, let current = readings[control] else { return }
        guard canWrite() else {
            message = "Finish the pending display preview before changing monitor controls."
            return
        }
        guard current.current != value else { return }
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            let observed = try validate(
                await transport.write(control, value: value, expected: current, target: target),
                for: control)
            guard active else { return }
            guard control == .input || observed.maximum == current.maximum else {
                throw DDCError.controlChanged
            }
            readings[control] = observed
            failures[control] = nil
            if observed.current == value {
                message = "\(control.title) verified on the monitor."
            } else if control == .input {
                message = String(
                    format: "The monitor reported input 0x%04X after a request for 0x%04X.",
                    observed.current, value)
            } else {
                message =
                    "\(control.title) returned \(observed.current) of \(observed.maximum). You requested \(value)."
            }
        } catch {
            guard active else { return }
            // Do not display a requested or stale value as a successful hardware change.
            readings[control] = nil
            failures[control] = error.localizedDescription
            message = error.localizedDescription
        }
    }

    private func validate(_ reading: DDCReading, for control: DDCControl) throws -> DDCReading {
        guard control == .input ? reading.current != 0 : reading.hasContinuousRange
        else { throw DDCError.invalidReply }
        return reading
    }

    func invalidate() {
        active = false
        readings.removeAll()
        failures.removeAll()
        message = nil
        hasProbed = false
    }
}
