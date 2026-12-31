import Synchronization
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

    func test_ValidChecksumsCannotMakeMomentaryOrReservedControlsWritable() {
        for (type, error): (UInt8, DDCError) in [(1, .unsupportedControl), (255, .invalidReply)] {
            let fixture: [UInt8] = [0x6e, 0x88, 2, 0, 0x10, type, 0, 100, 0, 100, 0xa4 ^ type]
            XCTAssertThrowsError(try DDCPacket.decode(fixture, for: .brightness)) {
                XCTAssertEqual($0 as? DDCError, error)
            }
        }
    }

    func test_IncompleteRegistryScanCannotProveASingleEndpoint() throws {
        XCTAssertEqual(try AppleSiliconDDCTransport.uniqueEndpoint([42], iteratorValid: true), 42)
        for (endpoints, valid, error): ([Int], Bool, DDCError) in [
            ([42], false, .displayChanged), ([], true, .unavailable),
            ([41, 42], true, .ambiguousConnection),
        ] {
            XCTAssertThrowsError(
                try AppleSiliconDDCTransport.uniqueEndpoint(endpoints, iteratorValid: valid)
            ) {
                XCTAssertEqual($0 as? DDCError, error)
            }
        }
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
        XCTAssertEqual(store.readings.count, DDCControl.allCases.count - 1)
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
                target: DDCDisplayTarget(displayID: .max, identity: "disconnected"),
                permit: HardwareWritePermit())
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

    func test_RevokedWriteCannotRunAfterSameMonitorReturns() async {
        let started = expectation(description: "Paused before first Set")
        let gate = DispatchSemaphore(value: 0)
        let bus = SimulatedBus(prepare: { _ in
            started.fulfill()
            _ = gate.wait(timeout: .now() + 5)
        })
        let transport = AppleSiliconDDCTransport { _ in bus }
        let coordinator = HardwareWriteCoordinator()
        let original = HardwareControlStore(
            target: target, transport: transport, coordinator: coordinator)
        await original.refresh()
        let operation = Task { await original.setFraction(0.5, for: .brightness) }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(coordinator.isWriting)
        original.invalidate()
        let replacement = HardwareControlStore(
            target: target, transport: FakeDDCTransport(), coordinator: coordinator)
        await replacement.refresh()
        await replacement.setFraction(0.5, for: .brightness)
        XCTAssertEqual(replacement.readings[.brightness]?.current, 100)
        XCTAssertTrue(coordinator.isWriting)
        gate.signal()
        await operation.value
        XCTAssertFalse(coordinator.isWriting)
        XCTAssertTrue(bus.packets.isEmpty)
        XCTAssertTrue(original.readings.isEmpty)
        await replacement.setFraction(0.5, for: .brightness)
        XCTAssertEqual(replacement.readings[.brightness]?.current, 50)
    }

    func test_TaskCancellationAfterFreshReadRevokesConfirmedInput() async throws {
        let started = expectation(description: "About to change input")
        let gate = DispatchSemaphore(value: 0)
        let bus = SimulatedBus(prepare: { _ in
            started.fulfill()
            _ = gate.wait(timeout: .now() + 5)
        })
        let store = HardwareControlStore(
            target: target, transport: AppleSiliconDDCTransport { _ in bus })
        await store.refresh()
        let change = try XCTUnwrap(store.inputChange(for: "0x1B"))
        let operation = Task { await store.setInput(change) }
        await fulfillment(of: [started], timeout: 2)
        operation.cancel()
        gate.signal()
        await operation.value
        XCTAssertTrue(bus.packets.isEmpty)
        XCTAssertFalse(store.isBusy)
        XCTAssertEqual(store.readings[.input]?.current, 100)
        XCTAssertNil(store.message)
    }

    func test_ExpiredOrRevokedRequestsCannotOpenAConnection() async {
        let expired = HardwareWritePermit(expires: .now.advanced(by: .seconds(-1)))
        let revoked = HardwareWritePermit()
        revoked.revoke()
        let transport = AppleSiliconDDCTransport { _ in
            XCTFail("Discard stale requests before acquiring an endpoint")
            return SimulatedBus()
        }
        for permit in [expired, revoked] {
            do {
                _ = try await transport.write(
                    .input, value: 0x10, expected: DDCReading(current: 0x11, maximum: 0),
                    target: target, permit: permit)
                XCTFail("An old request must fail")
            } catch {
                if permit === expired {
                    XCTAssertEqual(error as? DDCError, .timedOut)
                } else {
                    XCTAssertTrue(error is CancellationError)
                }
            }
        }
    }

    func test_BackgroundDisplayCallbackRevokesWriteBeforeMainActorRefresh() async throws {
        let coordinator = HardwareWriteCoordinator()
        let gate = coordinator.gate
        let initial = gate.generation
        let bus = SimulatedBus(prepare: { _ in gate.suspend() })
        let store = HardwareControlStore(
            target: target, transport: AppleSiliconDDCTransport { _ in bus },
            coordinator: coordinator)
        await store.refresh()
        let change = try XCTUnwrap(store.inputChange(for: "0x1B"))
        await store.setInput(change)
        XCTAssertNotEqual(initial, gate.generation)
        XCTAssertTrue(bus.packets.isEmpty)
        XCTAssertFalse(coordinator.isWriting)
    }

    func test_StaleRefreshAndOldStoreCannotReopenWriteGate() async {
        let coordinator = HardwareWriteCoordinator()
        let gate = coordinator.gate
        let transport = FakeDDCTransport()
        let original = HardwareControlStore(
            target: target, transport: transport, coordinator: coordinator)
        await original.refresh()
        gate.suspend()
        let previous = gate.generation
        gate.suspend()
        let current = gate.generation
        let replacement = HardwareControlStore(
            target: target, transport: transport, coordinator: coordinator)
        await replacement.refresh()
        XCTAssertFalse(gate.resume(ifGeneration: previous))
        await replacement.setFraction(0.7, for: .volume)
        XCTAssertEqual(replacement.message, DDCError.displayChanged.localizedDescription)
        XCTAssertTrue(gate.resume(ifGeneration: current))
        await original.setFraction(0.6, for: .volume)
        XCTAssertEqual(original.message, DDCError.displayChanged.localizedDescription)
        await replacement.setFraction(0.5, for: .volume)
        let writes = await transport.writes
        XCTAssertEqual(writes, [50])
        XCTAssertFalse(coordinator.isWriting)
    }

    func test_InputConfirmationCannotCrossReconnectOfSameTarget() async throws {
        let coordinator = HardwareWriteCoordinator()
        let transport = FakeDDCTransport()
        let original = HardwareControlStore(
            target: target, transport: transport, coordinator: coordinator)
        await original.refresh()
        let oldChange = try XCTUnwrap(original.inputChange(for: "0x1B"))
        coordinator.gate.suspend()
        original.invalidate()
        let replacement = HardwareControlStore(
            target: target, transport: transport, coordinator: coordinator)
        coordinator.gate.resume(ifGeneration: replacement.generation)
        await replacement.refresh()
        await replacement.setInput(oldChange)
        XCTAssertEqual(replacement.message, DDCError.displayChanged.localizedDescription)
        let newChange = try XCTUnwrap(replacement.inputChange(for: "0x11"))
        await replacement.setInput(newChange)
        let writes = await transport.writes
        XCTAssertEqual(writes, [0x11])
    }

    func test_QueuedWriteTimeoutDoesNotStartAfterBlockedProbeReturns() async throws {
        let started = expectation(description: "Simulated driver stalled on another probe")
        let gate = DispatchSemaphore(value: 0)
        let bus = SimulatedBus(read: { count in
            if count == 1 {
                started.fulfill()
                _ = gate.wait(timeout: .now() + 5)
            }
            return DDCReading(current: 100, maximum: 100)
        })
        let transport = AppleSiliconDDCTransport(timeout: .milliseconds(250)) { _ in bus }
        let probe = Task { try await transport.read(.brightness, target: target) }
        await fulfillment(of: [started], timeout: 2)
        do {
            _ = try await transport.write(
                .volume, value: 80, expected: DDCReading(current: 100, maximum: 100),
                target: target, permit: HardwareWritePermit())
            XCTFail("The queued command must time out")
        } catch {
            XCTAssertEqual(error as? DDCError, .timedOut)
        }
        gate.signal()
        _ = try? await probe.value
        _ = try await transport.read(.brightness, target: target)
        XCTAssertTrue(bus.packets.isEmpty)
        XCTAssertEqual(bus.readCount, 2)
    }

    func test_FailedRepeatVerifiesTheFirstChangeBeforeReportingSuccess() async throws {
        let bus = SimulatedBus(
            read: { count in DDCReading(current: count == 1 ? 100 : 49, maximum: 100) },
            transfer: { count in if count == 2 { throw DDCError.transport(-1) } })
        let result = try await AppleSiliconDDCTransport { _ in bus }.write(
            .volume, value: 50, expected: DDCReading(current: 100, maximum: 100),
            target: target, permit: HardwareWritePermit())
        XCTAssertEqual(result.current, 49)
        XCTAssertEqual(bus.packets, Array(repeating: DDCPacket.write(.volume, value: 50), count: 2))
    }

    func test_FirstSetFollowedByDisconnectDoesNotTouchReplacement() async {
        let bus = SimulatedBus(
            prepare: { count in if count == 2 { throw DDCError.displayChanged } })
        let store = HardwareControlStore(
            target: target, transport: AppleSiliconDDCTransport { _ in bus })
        await store.refresh()
        await store.setFraction(0.5, for: .brightness)
        XCTAssertEqual(bus.packets.count, 1)
        XCTAssertEqual(bus.readCount, DDCControl.allCases.count + 1)
        XCTAssertNil(store.readings[.brightness])
        XCTAssertEqual(store.message, DDCError.readbackUnavailable.localizedDescription)
    }

    func test_CancelAfterFirstSetSkipsTheRepeatAndStillReadsBack() async throws {
        let permit = HardwareWritePermit()
        let bus = SimulatedBus(
            read: { count in DDCReading(current: count == 1 ? 100 : 51, maximum: 100) },
            transfer: { _ in permit.revoke() })
        let result = try await AppleSiliconDDCTransport { _ in bus }.write(
            .contrast, value: 50, expected: DDCReading(current: 100, maximum: 100),
            target: target, permit: permit)
        XCTAssertEqual(result.current, 51)
        XCTAssertEqual(bus.packets.count, 1)
    }

    func test_InputNeverRepeatsEvenWhenReadbackIsLost() async {
        let bus = SimulatedBus(read: { count in
            if count > 1 { throw DDCError.displayChanged }
            return DDCReading(current: 0x1b, maximum: 0)
        })
        do {
            _ = try await AppleSiliconDDCTransport { _ in bus }.write(
                .input, value: 0x11, expected: DDCReading(current: 0x1b, maximum: 0),
                target: target, permit: HardwareWritePermit())
            XCTFail("A lost connection cannot verify a changed input")
        } catch {
            XCTAssertEqual(error as? DDCError, .readbackUnavailable)
        }
        XCTAssertEqual(bus.packets, [DDCPacket.write(.input, value: 0x11)])
    }

    func test_BlockedPreflightExpiresWithoutSendingALateSet() async throws {
        let gate = DispatchSemaphore(value: 0)
        let bus = SimulatedBus(prepare: { _ in _ = gate.wait(timeout: .now() + 5) })
        let transport = AppleSiliconDDCTransport(timeout: .milliseconds(150)) { _ in bus }
        do {
            _ = try await transport.write(
                .volume, value: 20, expected: DDCReading(current: 100, maximum: 100),
                target: target, permit: HardwareWritePermit())
            XCTFail("Blocked write should time out")
        } catch {
            XCTAssertEqual(error as? DDCError, .timedOut)
        }
        gate.signal()
        // Drain the same serial queue so a delayed write would be observed.
        _ = try await transport.read(.volume, target: target)
        XCTAssertTrue(bus.packets.isEmpty)
    }

    func test_BlockedSetReportsUncertainStateAndNeverRepeats() async throws {
        let gate = DispatchSemaphore(value: 0)
        let bus = SimulatedBus(transfer: { _ in _ = gate.wait(timeout: .now() + 5) })
        let transport = AppleSiliconDDCTransport(timeout: .milliseconds(150)) { _ in bus }
        do {
            _ = try await transport.write(
                .contrast, value: 30, expected: DDCReading(current: 100, maximum: 100),
                target: target, permit: HardwareWritePermit())
            XCTFail("A blocked Set cannot be reported as successful")
        } catch {
            XCTAssertEqual(error as? DDCError, .readbackUnavailable)
        }
        gate.signal()
        _ = try await transport.read(.brightness, target: target)
        XCTAssertEqual(bus.packets.count, 1)
    }

    func test_MutePacketsAndDecodeMatchVCP8DWireFixtures() throws {
        XCTAssertEqual(DDCPacket.read(.mute), [0x82, 0x01, 0x8d, 0x31])
        XCTAssertEqual(
            DDCPacket.write(.mute, value: DDCMuteState.muted.rawValue),
            [0x84, 0x03, 0x8d, 0x00, 0x01, 0x34]
        )
        XCTAssertEqual(
            DDCPacket.write(.mute, value: DDCMuteState.unmuted.rawValue),
            [0x84, 0x03, 0x8d, 0x00, 0x02, 0x37]
        )
        let unmutedReply: [UInt8] = [
            0x6e, 0x88, 0x02, 0x00, 0x8d, 0x00, 0x00, 0x02, 0x00, 0x02, 0x39,
        ]
        let mutedReply: [UInt8] = [
            0x6e, 0x88, 0x02, 0x00, 0x8d, 0x00, 0x00, 0x02, 0x00, 0x01, 0x3a,
        ]
        let zeroMaxMutedReply: [UInt8] = [
            0x6e, 0x88, 0x02, 0x00, 0x8d, 0x00, 0x00, 0x00, 0x00, 0x01, 0x38,
        ]
        let unmuted = try DDCPacket.decode(unmutedReply, for: .mute)
        XCTAssertEqual(unmuted, DDCReading(current: 2, maximum: 2))
        XCTAssertEqual(unmuted.muteState, .unmuted)
        XCTAssertEqual(unmuted.muteState?.isMuted, false)
        XCTAssertEqual(unmuted.muteState?.label, "Unmuted")
        XCTAssertTrue(unmuted.isValid(for: .mute))

        let muted = try DDCPacket.decode(mutedReply, for: .mute)
        XCTAssertEqual(muted, DDCReading(current: 1, maximum: 2))
        XCTAssertEqual(muted.muteState, .muted)
        XCTAssertEqual(muted.muteState?.isMuted, true)
        XCTAssertEqual(muted.muteState?.label, "Muted")
        XCTAssertTrue(muted.isValid(for: .mute))

        let zeroMaxMuted = try DDCPacket.decode(zeroMaxMutedReply, for: .mute)
        XCTAssertEqual(zeroMaxMuted, DDCReading(current: 1, maximum: 0))
        XCTAssertEqual(zeroMaxMuted.muteState, .muted)
        XCTAssertTrue(zeroMaxMuted.isValid(for: .mute))

        XCTAssertThrowsError(try DDCPacket.decode(unmutedReply, for: .volume))
    }

    func test_MuteRejectsInvalidValuesAndScreenBlankHighBytes() async throws {
        let invalidReadings = [
            DDCReading(current: 0, maximum: 2),
            DDCReading(current: 3, maximum: 2),
            DDCReading(current: 0, maximum: 0),
            DDCReading(current: 1, maximum: 1),
            DDCReading(current: 2, maximum: 100),
            DDCReading(current: 0x0101, maximum: 2),
            DDCReading(current: 0x0102, maximum: 0),
            DDCReading(current: 0x0201, maximum: 0x0202),
        ]
        for reading in invalidReadings {
            XCTAssertNil(reading.muteState)
            XCTAssertFalse(reading.isValid(for: .mute))
            XCTAssertThrowsError(try reading.validateWrite(1, for: .mute, expected: reading)) {
                XCTAssertEqual($0 as? DDCError, .invalidValue)
            }
        }
        let blankAndMuteReply: [UInt8] = [
            0x6e, 0x88, 0x02, 0x00, 0x8d, 0x00, 0x00, 0x02, 0x01, 0x01, 0x3b,
        ]
        let decoded = try DDCPacket.decode(blankAndMuteReply, for: .mute)
        XCTAssertEqual(decoded.current, 0x0101)
        XCTAssertNil(decoded.muteState)

        let valid = DDCReading(current: 2, maximum: 2)
        for badTarget: UInt16 in [0, 3, 0x0101, 0x0202] {
            XCTAssertThrowsError(try valid.validateWrite(badTarget, for: .mute, expected: valid)) {
                XCTAssertEqual($0 as? DDCError, .invalidValue)
            }
        }
        XCTAssertThrowsError(
            try valid.validateWrite(1, for: .mute, expected: DDCReading(current: 1, maximum: 2))
        ) {
            XCTAssertEqual($0 as? DDCError, .controlChanged)
        }

        let transport = FakeDDCTransport()
        await transport.setReading(DDCReading(current: 0x0101, maximum: 2), for: .mute)
        let store = HardwareControlStore(target: target, transport: transport)
        await store.refresh()
        XCTAssertNil(store.readings[.mute])
        XCTAssertEqual(store.failures[.mute], DDCError.invalidReply.localizedDescription)

        await transport.setReading(valid, for: .mute)
        await store.refresh()
        await store.setFraction(0.5, for: .mute)
        let writes = await transport.writes
        XCTAssertTrue(writes.isEmpty)
    }

    func test_MuteToggleVerifiesReadbackAndHandlesIgnoredOrFailedReadback() async {
        let transport = FakeDDCTransport()
        let store = HardwareControlStore(target: target, transport: transport)
        await store.refresh()
        XCTAssertEqual(store.readings[.mute], DDCReading(current: 2, maximum: 2))

        await store.setMuted(true)
        await transport.setReading(DDCReading(current: 1, maximum: 2), for: .mute)
        XCTAssertEqual(store.readings[.mute]?.muteState, .muted)
        XCTAssertTrue(store.message?.contains("verified") == true)

        await store.setMuted(true)
        await store.setMuted(false, expected: DDCReading(current: 2, maximum: 2))
        XCTAssertEqual(store.message, DDCError.controlChanged.localizedDescription)

        await transport.setObservedValue(1)
        await store.setMuted(false)
        XCTAssertEqual(store.readings[.mute]?.muteState, .muted)
        XCTAssertEqual(store.message, "Monitor mute stayed muted on the monitor.")
        XCTAssertFalse(store.message?.contains("verified") == true)

        await transport.setFailure(.readbackUnavailable)
        await store.setMuted(false)
        XCTAssertNil(store.readings[.mute])
        XCTAssertEqual(store.failures[.mute], DDCError.readbackUnavailable.localizedDescription)
        let writes = await transport.writes
        XCTAssertEqual(writes, [1, 2, 2])
    }

    func test_MuteFailsIndependentlyDuringProbe() async {
        let transport = FakeDDCTransport()
        await transport.setUnsupported(.mute)
        let store = HardwareControlStore(target: target, transport: transport)
        await store.refresh()
        XCTAssertEqual(store.readings.count, DDCControl.allCases.count - 1)
        XCTAssertNil(store.readings[.mute])
        XCTAssertEqual(store.failures[.mute], DDCError.unsupportedControl.localizedDescription)
        XCTAssertNotNil(store.readings[.brightness])
        XCTAssertNotNil(store.readings[.contrast])
        XCTAssertNotNil(store.readings[.volume])
        XCTAssertNotNil(store.readings[.input])
        await store.setMuted(true)
        let writes = await transport.writes
        XCTAssertTrue(writes.isEmpty)
    }

    func test_MuteRepeatsSetAndVerifiesReadbackOnBus() async throws {
        let bus = SimulatedBus(read: { count in
            DDCReading(current: count == 1 ? 2 : 1, maximum: 2)
        })
        let result = try await AppleSiliconDDCTransport { _ in bus }.write(
            .mute, value: DDCMuteState.muted.rawValue,
            expected: DDCReading(current: 2, maximum: 2),
            target: target, permit: HardwareWritePermit())
        XCTAssertEqual(result, DDCReading(current: 1, maximum: 2))
        XCTAssertEqual(bus.packets, Array(repeating: DDCPacket.write(.mute, value: 1), count: 2))
        XCTAssertEqual(bus.readCount, 2)
    }

    func test_StandardInputPresetsMatchMCCSAndPreserveFull16BitCodes() {
        let expected: [(DDCStandardInput, UInt16, String, String)] = [
            (.displayPort1, 0x000F, "DisplayPort 1", "0x000F"),
            (.displayPort2, 0x0010, "DisplayPort 2", "0x0010"),
            (.hdmi1, 0x0011, "HDMI 1", "0x0011"),
            (.hdmi2, 0x0012, "HDMI 2", "0x0012"),
            (.dvi1, 0x0003, "DVI 1", "0x0003"),
            (.dvi2, 0x0004, "DVI 2", "0x0004"),
            (.vga1, 0x0001, "VGA 1", "0x0001"),
        ]
        XCTAssertEqual(DDCStandardInput.allCases.count, expected.count)
        for (preset, code, name, hex) in expected {
            XCTAssertEqual(preset.rawValue, code)
            XCTAssertEqual(preset.name, name)
            XCTAssertEqual(preset.hexCode, hex)
            XCTAssertEqual(DDCStandardInput.standardName(for: code), name)
            XCTAssertEqual(DDCStandardInput.formatted(code), "\(hex) (\(name))")
        }
        XCTAssertNil(DDCStandardInput.standardName(for: 0x0111))
        XCTAssertEqual(DDCStandardInput.formatted(0x0111), "0x0111")
        XCTAssertNil(DDCStandardInput.standardName(for: 0x1B1B))
        XCTAssertEqual(DDCStandardInput.formatted(0x1B1B), "0x1B1B")
        XCTAssertNil(DDCStandardInput.standardName(for: 0x001B))
        XCTAssertNil(DDCStandardInput.standardName(for: 0x0000))
        XCTAssertFalse(
            DDCStandardInput.allCases.contains {
                $0.name.localizedCaseInsensitiveContains("USB")
            })
    }

    func test_PresetInputChangeBindsMonitorGenerationAndCodesAndSendsSingleShot() async throws {
        let coordinator = HardwareWriteCoordinator()
        let transport = FakeDDCTransport()
        let initial = DDCReading(current: DDCStandardInput.hdmi1.rawValue, maximum: 0)
        await transport.setReading(initial, for: .input)
        let store = HardwareControlStore(
            target: target, transport: transport, coordinator: coordinator)
        XCTAssertNil(store.inputChange(to: DDCStandardInput.displayPort1.rawValue))
        await store.refresh()
        XCTAssertNil(store.inputChange(to: 0))
        XCTAssertNil(store.inputChange(to: DDCStandardInput.hdmi1.rawValue))

        let change = try XCTUnwrap(store.inputChange(to: DDCStandardInput.displayPort1.rawValue))
        XCTAssertEqual(change.target, target)
        XCTAssertEqual(change.generation, store.generation)
        XCTAssertEqual(change.from, initial)
        XCTAssertEqual(change.to, DDCStandardInput.displayPort1.rawValue)

        let other = HardwareControlStore(
            target: DDCDisplayTarget(displayID: 42, identity: "panel-b"),
            transport: transport, coordinator: coordinator)
        await other.refresh()
        await other.setInput(change)

        coordinator.gate.suspend()
        store.invalidate()
        let replacement = HardwareControlStore(
            target: target, transport: transport, coordinator: coordinator)
        coordinator.gate.resume(ifGeneration: replacement.generation)
        await replacement.refresh()
        await replacement.setInput(change)
        XCTAssertEqual(replacement.message, DDCError.displayChanged.localizedDescription)
        let writes = await transport.writes
        XCTAssertTrue(writes.isEmpty)

        let bus = SimulatedBus(read: { count in
            DDCReading(
                current: count == 1
                    ? DDCStandardInput.hdmi1.rawValue
                    : DDCStandardInput.displayPort1.rawValue,
                maximum: 0)
        })
        let result = try await AppleSiliconDDCTransport { _ in bus }.write(
            .input, value: DDCStandardInput.displayPort1.rawValue,
            expected: initial, target: target, permit: HardwareWritePermit())
        XCTAssertEqual(
            result, DDCReading(current: DDCStandardInput.displayPort1.rawValue, maximum: 0))
        XCTAssertEqual(
            bus.packets, [DDCPacket.write(.input, value: DDCStandardInput.displayPort1.rawValue)])
        XCTAssertEqual(bus.readCount, 2)
    }
}

/// Exercises the serial queue, cancellation and wire sequence without opening
/// any IOKit connection. The hooks run on the transport's dispatch queue.
private final class SimulatedBus: DDCConnection, Sendable {
    typealias Hook = @Sendable (Int) throws -> Void
    private let reads = Mutex(0)
    private let preparations = Mutex(0)
    private let writes = Mutex<[[UInt8]]>([])
    private let onRead: @Sendable (DDCControl, Int) throws -> DDCReading
    private let onPrepare: Hook
    private let onTransfer: Hook

    init(
        read: (@Sendable (Int) throws -> DDCReading)? = nil,
        prepare: @escaping Hook = { _ in },
        transfer: @escaping Hook = { _ in }
    ) {
        if let read {
            onRead = { _, count in try read(count) }
        } else {
            onRead = { control, _ in
                control == .mute
                    ? DDCReading(current: 2, maximum: 2)
                    : DDCReading(current: 100, maximum: 100)
            }
        }
        onPrepare = prepare
        onTransfer = transfer
    }

    var packets: [[UInt8]] { writes.withLock { $0 } }
    var readCount: Int { reads.withLock { $0 } }

    func read(_ control: DDCControl) throws -> DDCReading {
        try onRead(
            control,
            reads.withLock {
                $0 += 1
                return $0
            })
    }

    func prepareTransfer() throws {
        try onPrepare(
            preparations.withLock {
                $0 += 1
                return $0
            })
    }

    func transfer(_ bytes: [UInt8]) throws {
        try onTransfer(
            writes.withLock {
                $0.append(bytes)
                return $0.count
            })
    }

    func waitForMonitor() {}
}

private actor FakeDDCTransport: DDCTransport {
    private(set) var writes: [UInt16] = []
    private var unsupported: DDCControl?
    private var failure: DDCError?
    private var observed: UInt16?
    private var observedMaximum: UInt16?
    private var reading = DDCReading(current: 100, maximum: 100)
    private var readingOverrides: [DDCControl: DDCReading] = [:]
    private var onPausedRead: (@Sendable () -> Void)?
    private var continuation: CheckedContinuation<Void, Never>?

    init(onPausedRead: (@Sendable () -> Void)? = nil) { self.onPausedRead = onPausedRead }
    func setUnsupported(_ control: DDCControl) { unsupported = control }
    func setFailure(_ error: DDCError) { failure = error }
    func setObservedValue(_ value: UInt16) { observed = value }
    func setObservedMaximum(_ maximum: UInt16) { observedMaximum = maximum }
    func setReading(_ reading: DDCReading) { self.reading = reading }
    func setReading(_ reading: DDCReading, for control: DDCControl) {
        readingOverrides[control] = reading
    }
    func resumeRead() {
        continuation?.resume()
        continuation = nil
    }

    private func currentReading(for control: DDCControl) -> DDCReading {
        if let override = readingOverrides[control] { return override }
        return control == .mute ? DDCReading(current: 2, maximum: 2) : reading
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
        return currentReading(for: control)
    }

    func write(
        _ control: DDCControl, value: UInt16, expected: DDCReading, target: DDCDisplayTarget,
        permit: HardwareWritePermit
    )
        async throws
        -> DDCReading
    {
        let current = currentReading(for: control)
        try current.validateWrite(value, for: control, expected: expected)
        try permit.beginTransfer()
        writes.append(value)
        if let failure { throw failure }
        return DDCReading(current: observed ?? value, maximum: observedMaximum ?? current.maximum)
    }
}
