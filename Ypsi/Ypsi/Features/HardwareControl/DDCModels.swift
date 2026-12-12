import CoreGraphics
import Foundation
import Synchronization

nonisolated enum DDCControl: UInt8, CaseIterable, Identifiable, Sendable {
    case brightness = 0x10
    case contrast = 0x12
    case volume = 0x62
    case input = 0x60

    var id: UInt8 { rawValue }
    var title: String {
        switch self {
        case .brightness: "Hardware brightness"
        case .contrast: "Contrast"
        case .volume: "Monitor volume"
        case .input: "Input source"
        }
    }
}

nonisolated struct DDCDisplayTarget: Hashable, Sendable {
    let displayID: CGDirectDisplayID
    let identity: String

    func validate(among monitors: [DDCLiveMonitor]) throws {
        guard !identity.isEmpty,
            let selected = monitors.first(where: { $0.target.displayID == displayID }),
            selected.target.identity.caseInsensitiveCompare(identity) == .orderedSame
        else { throw DDCError.displayChanged }
        // A unique runtime ID alone cannot distinguish two endpoints with the same EDID.
        guard
            !monitors.contains(where: {
                $0.target.displayID != displayID
                    && ($0.target.identity.caseInsensitiveCompare(identity) == .orderedSame
                        || ($0.vendor == selected.vendor && $0.model == selected.model
                            && $0.serial == selected.serial))
            })
        else { throw DDCError.ambiguousConnection }
    }
}

nonisolated struct DDCLiveMonitor: Sendable {
    let target: DDCDisplayTarget
    let vendor: UInt32
    let model: UInt32
    let serial: UInt32
}

nonisolated struct DDCInputChange: Equatable, Sendable {
    let target: DDCDisplayTarget
    let generation: UInt64
    let from: DDCReading
    let to: UInt16
}

nonisolated struct DDCReading: Equatable, Sendable {
    let current: UInt16
    let maximum: UInt16

    var hasContinuousRange: Bool { maximum > 0 && current <= maximum }

    func adjustedFraction(increasing: Bool) -> Double? {
        let next = Int(current) + (increasing ? 1 : -1)
        guard hasContinuousRange, (0...Int(maximum)).contains(next) else { return nil }
        return Double(next) / Double(maximum)
    }

    func rawValue(for fraction: Double) throws -> UInt16 {
        guard fraction.isFinite, (0...1).contains(fraction), hasContinuousRange else {
            throw DDCError.invalidValue
        }
        return UInt16((fraction * Double(maximum)).rounded())
    }

    func validateWrite(_ value: UInt16, for control: DDCControl, expected: DDCReading) throws {
        guard self == expected else { throw DDCError.controlChanged }
        if control == .input {
            guard value != 0, current != 0 else { throw DDCError.invalidValue }
        } else {
            guard hasContinuousRange, value <= maximum else { throw DDCError.invalidValue }
        }
    }
}

nonisolated enum DDCPacket {
    static func read(_ control: DDCControl) -> [UInt8] {
        checksum([0x82, 0x01, control.rawValue])
    }

    static func write(_ control: DDCControl, value: UInt16) -> [UInt8] {
        checksum([0x84, 0x03, control.rawValue, UInt8(value >> 8), UInt8(value & 0xff)])
    }

    private static func checksum(_ payload: [UInt8]) -> [UInt8] {
        payload + [payload.reduce(0x6e ^ 0x51, ^)]
    }

    static func decode(_ bytes: [UInt8], for control: DDCControl) throws -> DDCReading {
        guard bytes.count >= 11,
            bytes[0] == 0x6e, bytes[1] == 0x88, bytes[2] == 0x02,
            bytes[4] == control.rawValue,
            bytes.prefix(10).reduce(UInt8(0x50), ^) == bytes[10]
        else { throw DDCError.invalidReply }
        guard bytes[3] != 1 else { throw DDCError.unsupportedControl }
        guard bytes[3] == 0 else { throw DDCError.invalidReply }
        // Only set parameters are safe to treat as absolute values. Momentary
        // controls cannot be read back or repeated as an absolute assignment.
        guard bytes[5] != 1 else { throw DDCError.unsupportedControl }
        guard bytes[5] == 0 else { throw DDCError.invalidReply }
        return DDCReading(
            current: UInt16(bytes[8]) << 8 | UInt16(bytes[9]),
            maximum: UInt16(bytes[6]) << 8 | UInt16(bytes[7]))
    }

    static func inputValue(_ text: String) -> UInt16? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hex = value.lowercased().hasPrefix("0x")
        let digits = value.dropFirst(hex ? 2 : 0)
        guard digits.first != "+", let code = UInt16(digits, radix: hex ? 16 : 10), code != 0
        else { return nil }
        return code
    }
}

/// A one-use write generation, shared by the main actor and the serial bus.
/// Reconnecting the same panel never reactivates an old request.
nonisolated final class HardwareWritePermit: Sendable {
    private struct State {
        var revoked = false
        var transferStarted = false
    }
    private let state = Mutex(State())
    // ContinuousClock includes time asleep. A suspended request must not
    // change a monitor on wake before its queued timeout callback runs.
    private let expires: ContinuousClock.Instant

    init(expires: ContinuousClock.Instant = .now.advanced(by: .seconds(3))) {
        self.expires = expires
    }

    func check() throws {
        if state.withLock({ $0.revoked }) { throw CancellationError() }
        guard ContinuousClock.now < expires else { throw DDCError.timedOut }
    }

    /// The point of no return for a single Set VCP transfer. Never hold a lock
    /// across an IOKit call, which can block on a disconnected peripheral.
    func beginTransfer() throws {
        try state.withLock {
            guard !$0.revoked else { throw CancellationError() }
            guard ContinuousClock.now < expires else { throw DDCError.timedOut }
            $0.transferStarted = true
        }
    }

    func revoke() { state.withLock { $0.revoked = true } }

    func expire() -> DDCError {
        state.withLock {
            $0.revoked = true
            return $0.transferStarted ? .readbackUnavailable : .timedOut
        }
    }
}

nonisolated protocol DDCTransport: Sendable {
    func read(_ control: DDCControl, target: DDCDisplayTarget) async throws -> DDCReading
    func write(
        _ control: DDCControl, value: UInt16, expected: DDCReading, target: DDCDisplayTarget,
        permit: HardwareWritePermit
    ) async throws -> DDCReading
}

nonisolated enum DDCError: LocalizedError, Equatable {
    case unavailable
    case displayChanged
    case controlChanged
    case ambiguousConnection
    case unsupportedControl
    case invalidValue
    case invalidReply
    case transport(Int32)
    case readbackUnavailable
    case timedOut

    var errorDescription: String? {
        switch self {
        case .unavailable:
            "Hardware control is unavailable on this Mac or connection. Software dimming remains available."
        case .displayChanged:
            "The connected monitor changed. Refresh hardware controls before trying again."
        case .controlChanged:
            "The monitor setting changed. Refresh the controls before trying again."
        case .ambiguousConnection:
            "Ypsi could not identify a unique monitor connection. Check the displays and refresh."
        case .unsupportedControl:
            "The monitor reports that this control is unsupported."
        case .invalidValue:
            "This value is outside the range reported by the monitor."
        case .invalidReply:
            "The monitor did not return a valid DDC reply. Check DDC/CI in its on-screen menu and try again."
        case .transport(let status):
            "The monitor connection rejected DDC communication (\(status))."
        case .readbackUnavailable:
            "The monitor may have changed, but Ypsi could not confirm the result. Refresh to check again. If the input changed, use the monitor’s buttons."
        case .timedOut:
            "The monitor took too long to respond. Check the connection and refresh the controls."
        }
    }
}
