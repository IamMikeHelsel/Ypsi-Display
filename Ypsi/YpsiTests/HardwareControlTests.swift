import XCTest

@testable import Ypsi

@MainActor
final class HardwareControlTests: XCTestCase {
    private let target = DDCDisplayTarget(displayID: 41, identity: "panel-a")

    func test_PacketsMatchDDCWireFixturesIncludingZeroBytes() {
        XCTAssertEqual(DDCPacket.read(.brightness), [0x82, 0x01, 0x10, 0xac])
        XCTAssertEqual(DDCPacket.write(.brightness, value: 99), [0x84, 0x03, 0x10, 0, 0x63, 0xcb])
        XCTAssertEqual(DDCPacket.write(.brightness, value: 0).count, 6)
    }

    func test_DecodeValidReplyAndRejectEveryCorruptedByte() throws {
        let fixture: [UInt8] = [0x6e, 0x88, 2, 0, 0x10, 0, 0, 100, 0, 100, 0xa4]
        XCTAssertEqual(
            try DDCPacket.decode(fixture, for: .brightness), DDCReading(current: 100, maximum: 100))
        for index in fixture.indices {
            var corrupted = fixture
            corrupted[index] ^= 1
            XCTAssertThrowsError(try DDCPacket.decode(corrupted, for: .brightness))
        }
        XCTAssertThrowsError(try DDCPacket.decode(Array(fixture.prefix(9)), for: .brightness))
        XCTAssertThrowsError(try DDCPacket.decode(fixture, for: .contrast))
    }

    func test_PreserveFullWidthInputValues() throws {
        let fixture: [UInt8] = [0x6e, 0x88, 2, 0, 0x60, 0, 0, 0, 0x1b, 0x1b, 0xd4]
        XCTAssertEqual(try DDCPacket.decode(fixture, for: .input).current, 0x1b1b)
        XCTAssertEqual(DDCPacket.inputValue("0x1B1B"), 0x1b1b)
        XCTAssertEqual(DDCPacket.inputValue("6939"), 6939)
        XCTAssertNil(DDCPacket.inputValue("65536"))
        XCTAssertNil(DDCPacket.inputValue("-1"))
        XCTAssertNil(DDCPacket.inputValue("0"))
        XCTAssertNil(DDCPacket.inputValue("0x0000"))
        XCTAssertNil(DDCPacket.inputValue("0x+1"))
        XCTAssertEqual(DDCPacket.inputValue("  0XFFFF  "), 65535)
    }

    func test_KeyboardStepsAreOneMonitorUnitAndStopAtTheEnds() throws {
        for limit: UInt16 in [1, 3, 100, 255, 1023, .max] {
            for level in [0, limit / 2, limit - 1, limit] {
                let reading = DDCReading(current: level, maximum: limit)
                for increasing in [false, true] {
                    let next = reading.adjustedFraction(increasing: increasing)
                    if (increasing && level == limit) || (!increasing && level == 0) {
                        XCTAssertNil(next)
                    } else {
                        let result = try reading.rawValue(for: XCTUnwrap(next))
                        XCTAssertEqual(Int(result), Int(level) + (increasing ? 1 : -1))
                    }
                }
            }
        }
        let coarse = DDCReading(current: 1, maximum: 3)
        XCTAssertEqual(try coarse.rawValue(for: 0.4999), 1)
        XCTAssertEqual(try coarse.rawValue(for: 0.5), 2)
    }

    func test_TargetMustRemainUniqueAcrossUUIDAndEDID() throws {
        let original = DDCLiveMonitor(target: target, vendor: 1, model: 2, serial: 3)
        let other = DDCDisplayTarget(displayID: 42, identity: "panel-b")
        let distinct = DDCLiveMonitor(target: other, vendor: 1, model: 2, serial: 4)
        XCTAssertNoThrow(try target.validate(among: [original, distinct]))
        XCTAssertThrowsError(try target.validate(among: [distinct])) {
            XCTAssertEqual($0 as? DDCError, .displayChanged)
        }
        let duplicateID = DDCLiveMonitor(
            target: DDCDisplayTarget(displayID: 42, identity: "PANEL-A"), vendor: 1, model: 2,
            serial: 4)
        let duplicateEDID = DDCLiveMonitor(target: other, vendor: 1, model: 2, serial: 3)
        for ambiguous in [duplicateID, duplicateEDID] {
            XCTAssertThrowsError(try target.validate(among: [original, ambiguous])) {
                XCTAssertEqual($0 as? DDCError, .ambiguousConnection)
            }
        }
    }

    func test_RejectInvalidRangesAndNonFiniteCommands() throws {
        let reading = DDCReading(current: 90, maximum: 120)
        XCTAssertEqual(try reading.rawValue(for: 0.5), 60)
        for value in [Double.nan, .infinity, -0.1, 1.1] {
            XCTAssertThrowsError(try reading.rawValue(for: value))
        }
        XCTAssertThrowsError(try DDCReading(current: 1, maximum: 0).rawValue(for: 0.5))
        XCTAssertThrowsError(try DDCReading(current: 101, maximum: 100).rawValue(for: 0.5))
    }

    func test_ProbePreservesSupportedControlsWhenOneIsUnsupported() async {
        let transport = FakeDDCTransport()
        await transport.setUnsupported(.input)
        let store = HardwareControlStore(target: target, transport: transport)
        await store.refresh()
        XCTAssertEqual(store.readings.count, 3)
        XCTAssertNotNil(store.failures[.input])
        XCTAssertTrue(store.hasProbed)
        XCTAssertFalse(store.isBusy)
    }

    func test_InvalidAndUnchangedValuesProduceNoWrites() async {
        let transport = FakeDDCTransport()
        let store = HardwareControlStore(target: target, transport: transport)
        await store.refresh()
        await store.setFraction(.nan, for: .brightness)
        await store.setFraction(1, for: .brightness)
        XCTAssertNil(store.inputChange(for: "0"))
        XCTAssertNil(store.inputChange(for: "invalid"))
        XCTAssertNil(store.inputChange(for: "100"))
        let writes = await transport.writes
        XCTAssertTrue(writes.isEmpty)
    }

    func test_ConfirmedWriteShowsObservedMonitorValue() async {
        let transport = FakeDDCTransport()
        await transport.setObservedValue(97)
        let store = HardwareControlStore(target: target, transport: transport)
        await store.refresh()
        await store.setFraction(0.99, for: .brightness)
        XCTAssertEqual(store.readings[.brightness]?.current, 97)
        XCTAssertTrue(store.message?.contains("returned 97") == true)
        let writes = await transport.writes
        XCTAssertEqual(writes, [99])
    }

    func test_IgnoredVolumeCommandShowsOriginalReadingAndRecoversOnRetry() async {
        let transport = FakeDDCTransport()
        let original = DDCReading(current: 50, maximum: 100)
        await transport.setReading(original)
        let store = HardwareControlStore(target: target, transport: transport)
        await store.refresh()
        await transport.setObservedValue(50)
        await store.setFraction(0.49, for: .volume)
        XCTAssertEqual(store.readings[.volume], original)
        XCTAssertTrue(store.message?.contains("returned 50") == true)
        XCTAssertFalse(store.message?.contains("verified") == true)
        await transport.setObservedValue(49)
        await store.setFraction(0.49, for: .volume)
        XCTAssertEqual(store.readings[.volume]?.current, 49)
        XCTAssertTrue(store.message?.contains("verified") == true)
    }

    func test_ChangingRangeBeforeOrAfterWritingCannotVerifyAStaleLevel() async {
        let transport = FakeDDCTransport()
        let store = HardwareControlStore(target: target, transport: transport)
        await store.refresh()
        await transport.setReading(DDCReading(current: 100, maximum: 255))
        await store.setFraction(0.5, for: .contrast)
        let writes = await transport.writes
        XCTAssertTrue(writes.isEmpty)
        XCTAssertNil(store.readings[.contrast])
        XCTAssertEqual(store.failures[.contrast], DDCError.controlChanged.localizedDescription)
        await store.refresh()
        await transport.setObservedMaximum(300)
        await store.setFraction(0.5, for: .contrast)
        XCTAssertNil(store.readings[.contrast])
        XCTAssertEqual(store.failures[.contrast], DDCError.controlChanged.localizedDescription)
        XCTAssertNotNil(store.readings[.brightness])
    }

    func test_InputConfirmationBindsOriginalMonitorAndFullWidthCode() async throws {
        let transport = FakeDDCTransport()
        let store = HardwareControlStore(target: target, transport: transport)
        XCTAssertNil(store.inputChange(for: "0x1111"))
        await transport.setReading(DDCReading(current: 0x1b1b, maximum: 0))
        await store.refresh()
        let change = try XCTUnwrap(store.inputChange(for: "0x1111"))
        XCTAssertNil(store.inputChange(for: "0x1B1B"))
        let other = HardwareControlStore(
            target: DDCDisplayTarget(displayID: 42, identity: "panel-b"), transport: transport)
        await other.refresh()
        await other.setInput(change)
        await store.setInput(change)
        XCTAssertEqual(store.readings[.input]?.current, 0x1111)
        await store.setInput(change)
        let writes = await transport.writes
        XCTAssertEqual(writes, [0x1111])
    }

    func test_InputChangeBetweenConfirmationAndTransferIsRejected() async throws {
        let transport = FakeDDCTransport()
        let store = HardwareControlStore(target: target, transport: transport)
        await store.refresh()
        let change = try XCTUnwrap(store.inputChange(for: "0x01"))
        await transport.setReading(DDCReading(current: 0x1b, maximum: 0))
        await store.setInput(change)
        XCTAssertNil(store.readings[.input])
        let writes = await transport.writes
        XCTAssertTrue(writes.isEmpty)
        await transport.setReading(DDCReading(current: 0, maximum: 0))
        await store.refresh()
        XCTAssertNil(store.inputChange(for: "1"))
        XCTAssertEqual(store.failures[.input], DDCError.invalidReply.localizedDescription)
    }

    func test_FailedReadbackDoesNotPresentRequestedValueAsSuccess() async {
        let transport = FakeDDCTransport()
        await transport.setFailure(.readbackUnavailable)
        let store = HardwareControlStore(target: target, transport: transport)
        await store.refresh()
        await store.setFraction(0.5, for: .brightness)
        XCTAssertNil(store.readings[.brightness])
        XCTAssertEqual(
            store.failures[.brightness], DDCError.readbackUnavailable.localizedDescription)
    }

    func test_InvalidContinuousReadbackDisablesTheControl() async {
        let transport = FakeDDCTransport()
        await transport.setObservedValue(101)
        let store = HardwareControlStore(target: target, transport: transport)
        await store.refresh()
        await store.setFraction(0.5, for: .brightness)
        XCTAssertNil(store.readings[.brightness])
        XCTAssertEqual(store.failures[.brightness], DDCError.invalidReply.localizedDescription)
    }

    func test_DisconnectedTargetRejectsHardwareWriteBeforeTransport() async {
        let transport = AppleSiliconDDCTransport()
        do {
            _ = try await transport.write(
                .brightness, value: 50,
                expected: DDCReading(current: 100, maximum: 100),
                target: DDCDisplayTarget(displayID: .max, identity: "disconnected"))
            XCTFail("A disconnected target must reject the write")
        } catch {
            #if arch(arm64)
                XCTAssertEqual(error as? DDCError, .displayChanged)
            #else
                XCTAssertEqual(error as? DDCError, .unavailable)
            #endif
        }
    }

    func test_PendingDisplayPreviewBlocksHardwareWrites() async {
        let transport = FakeDDCTransport()
        let store = HardwareControlStore(target: target, transport: transport)
        store.canWrite = { false }
        await store.refresh()
        await store.setFraction(0.5, for: .brightness)
        let writes = await transport.writes
        XCTAssertTrue(writes.isEmpty)
        XCTAssertTrue(store.message?.contains("pending") == true)
    }

    func test_DisconnectDiscardsInFlightProbeResults() async {
        let started = expectation(description: "Read started")
        let transport = FakeDDCTransport(onPausedRead: { started.fulfill() })
        let store = HardwareControlStore(target: target, transport: transport)
        let operation = Task { await store.refresh() }
        await fulfillment(of: [started], timeout: 2)
        store.invalidate()
        await transport.resumeRead()
        await operation.value
        XCTAssertTrue(store.readings.isEmpty)
        XCTAssertFalse(store.isBusy)
    }
}

private actor FakeDDCTransport: DDCTransport {
    private(set) var writes: [UInt16] = []
    private var unsupported: DDCControl?
    private var failure: DDCError?
    private var observed: UInt16?
    private var observedMaximum: UInt16?
    private var reading = DDCReading(current: 100, maximum: 100)
    private var onPausedRead: (@Sendable () -> Void)?
    private var continuation: CheckedContinuation<Void, Never>?

    init(onPausedRead: (@Sendable () -> Void)? = nil) { self.onPausedRead = onPausedRead }
    func setUnsupported(_ control: DDCControl) { unsupported = control }
    func setFailure(_ error: DDCError) { failure = error }
    func setObservedValue(_ value: UInt16) { observed = value }
    func setObservedMaximum(_ maximum: UInt16) { observedMaximum = maximum }
    func setReading(_ reading: DDCReading) { self.reading = reading }
    func resumeRead() {
        continuation?.resume()
        continuation = nil
    }

    func read(_ control: DDCControl, target: DDCDisplayTarget) async throws -> DDCReading {
        if let callback = onPausedRead {
            onPausedRead = nil
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                callback()
            }
        }
        if control == unsupported { throw DDCError.unsupportedControl }
        return reading
    }

    func write(_ control: DDCControl, value: UInt16, expected: DDCReading, target: DDCDisplayTarget)
        async throws
        -> DDCReading
    {
        try reading.validateWrite(value, for: control, expected: expected)
        writes.append(value)
        if let failure { throw failure }
        return DDCReading(current: observed ?? value, maximum: observedMaximum ?? reading.maximum)
    }
}
