import ColorSync
import CoreGraphics
import Darwin
import Foundation
import IOKit
import Synchronization

/// Only used synchronously on the bus queue. Separating a transfer from the
/// target check lets the permit be tested immediately before each Set.
nonisolated protocol DDCConnection {
    func read(_ control: DDCControl) throws -> DDCReading
    func prepareTransfer() throws
    func transfer(_ bytes: [UInt8]) throws
    func waitForMonitor()
}

/// Native I2C calls cannot be interrupted. A timeout revokes all future Set
/// transfers and resumes the caller once, without opening a second bus queue.
private nonisolated final class DDCReply<Value: Sendable>: Sendable {
    private let pending: Mutex<CheckedContinuation<Value, Error>?>

    init(_ continuation: CheckedContinuation<Value, Error>) {
        pending = Mutex(continuation)
    }

    var isPending: Bool { pending.withLock { $0 != nil } }

    /// Only the winner can expire a permit or return a value. Compute bus
    /// results outside this critical section, so the timer can always run.
    func resolve(_ result: () -> Result<Value, Error>) {
        pending.withLock { slot in
            guard let reply = slot else { return }
            slot = nil
            reply.resume(with: result())
        }
    }
}

/// All bus activity uses one serial queue, including delays, to keep replies paired
/// with requests. No IOAVService work runs on the UI or Swift cooperative executors.
nonisolated final class AppleSiliconDDCTransport: DDCTransport {
    private let queue = DispatchQueue(label: "Ypsi.hardware.ddc", qos: .userInitiated)
    private let timeout: DispatchTimeInterval
    private let connect: @Sendable (DDCDisplayTarget) throws -> any DDCConnection

    init(
        timeout: DispatchTimeInterval = .seconds(3),
        connect: @escaping @Sendable (DDCDisplayTarget) throws -> any DDCConnection = {
            try Connection(target: $0)
        }
    ) {
        self.timeout = timeout
        self.connect = connect
    }

    func read(_ control: DDCControl, target: DDCDisplayTarget) async throws -> DDCReading {
        try await perform { [connect] in
            try connect(target).read(control)
        }
    }

    func write(
        _ control: DDCControl, value: UInt16, expected: DDCReading, target: DDCDisplayTarget,
        permit: HardwareWritePermit
    ) async throws -> DDCReading {
        try await perform(permit: permit) { [connect] in
            try permit.check()
            let connection = try connect(target)
            let current = try connection.read(control)
            try current.validateWrite(value, for: control, expected: expected)
            guard current.current != value else { return current }
            let bytes = DDCPacket.write(control, value: value)
            func setValue() throws {
                try connection.prepareTransfer()
                try permit.beginTransfer()
                try connection.transfer(bytes)
            }
            try setValue()
            // Some monitors only accept the repeat. Input can disconnect the
            // Mac, so send it once. The first successful Set can take effect
            // even if a repeat fails or is cancelled. Verify what happened.
            if control.kind != .input {
                do { try setValue() } catch let error as DDCError
                    where error == .displayChanged || error == .ambiguousConnection
                {
                    throw DDCError.readbackUnavailable
                } catch {
                    // The read below validates the identity before touching the bus.
                }
            }
            connection.waitForMonitor()
            do { return try connection.read(control) } catch {
                throw DDCError.readbackUnavailable
            }
        }
    }

    private func perform<T: Sendable>(
        permit: HardwareWritePermit? = nil, _ operation: @escaping @Sendable () throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            let reply = DDCReply(continuation)
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak reply] in
                reply?.resolve { .failure(permit?.expire() ?? DDCError.timedOut) }
            }
            queue.async {
                guard reply.isPending else { return }
                let result = Result(catching: operation)
                reply.resolve { result }
            }
        }
    }

    static func uniqueEndpoint<T>(_ candidates: [T], iteratorValid: Bool) throws -> T {
        guard iteratorValid else { throw DDCError.displayChanged }
        guard candidates.count == 1, let endpoint = candidates.first else {
            throw candidates.isEmpty ? DDCError.unavailable : DDCError.ambiguousConnection
        }
        return endpoint
    }

    private final class Connection: DDCConnection {
        private typealias CreateInfo =
            @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
        private typealias CreateService =
            @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
        private typealias Transfer =
            @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer?, UInt32) -> IOReturn

        private let target: DDCDisplayTarget
        private let service: CFTypeRef
        private let chipAddress: UInt32
        private let readI2C: Transfer
        private let writeI2C: Transfer
        // Keep system libraries loaded as long as their function pointers are used.
        private let libraries: [UnsafeMutableRawPointer]

        init(target: DDCDisplayTarget) throws {
            #if !arch(arm64)
                throw DDCError.unavailable
            #else
                try Self.validate(target)
                var handles: [UnsafeMutableRawPointer] = []
                var initialized = false
                defer {
                    if !initialized {
                        for handle in handles { dlclose(handle) }
                    }
                }
                for path in [
                    "/System/Library/Frameworks/IOKit.framework/IOKit",
                    "/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay",
                ] {
                    guard let handle = dlopen(path, RTLD_LAZY | RTLD_LOCAL) else {
                        throw DDCError.unavailable
                    }
                    handles.append(handle)
                }
                func symbol<T>(_ name: String, as type: T.Type) throws -> T {
                    guard let pointer = handles.compactMap({ dlsym($0, name) }).first else {
                        throw DDCError.unavailable
                    }
                    return unsafeBitCast(pointer, to: type)
                }
                let info = try symbol(
                    "CoreDisplay_DisplayCreateInfoDictionary", as: CreateInfo.self)
                let create = try symbol("IOAVServiceCreateWithService", as: CreateService.self)
                let read = try symbol("IOAVServiceReadI2C", as: Transfer.self)
                let write = try symbol("IOAVServiceWriteI2C", as: Transfer.self)
                guard
                    let dictionary = info(target.displayID)?.takeRetainedValue() as? [String: Any],
                    let location = dictionary["IODisplayLocation"] as? String
                else { throw DDCError.unavailable }
                let adapter = IORegistryEntryCopyFromPath(kIOMainPortDefault, location as CFString)
                guard adapter != 0 else { throw DDCError.unavailable }
                defer { IOObjectRelease(adapter) }
                var adapterID: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(adapter, &adapterID) == KERN_SUCCESS else {
                    throw DDCError.unavailable
                }
                // Apple Silicon's DCP endpoint is a sibling of its framebuffer shim.
                // Scope the ordered registry traversal to the selected framebuffer,
                // then verify EDID identity before accepting any candidate endpoint.
                let root = IORegistryGetRootEntry(kIOMainPortDefault)
                guard root != 0 else { throw DDCError.unavailable }
                defer { IOObjectRelease(root) }
                var iterator: io_iterator_t = 0
                guard
                    IORegistryEntryCreateIterator(
                        root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                        &iterator
                    ) == KERN_SUCCESS
                else { throw DDCError.unavailable }
                defer { IOObjectRelease(iterator) }
                var candidates: [(CFTypeRef, UInt32)] = []
                var matchesFramebuffer = false
                while case let entry = IOIteratorNext(iterator), entry != 0 {
                    defer { IOObjectRelease(entry) }
                    if IOObjectConformsTo(entry, "IOMobileFramebuffer") != 0 {
                        var entryID: UInt64 = 0
                        matchesFramebuffer =
                            IORegistryEntryGetRegistryEntryID(entry, &entryID) == KERN_SUCCESS
                            && entryID == adapterID
                        continue
                    }
                    guard matchesFramebuffer, IOObjectConformsTo(entry, "DCPAVServiceProxy") != 0,
                        let location = IORegistryEntryCreateCFProperty(
                            entry, "Location" as CFString, nil, 0)?.takeRetainedValue() as? String,
                        location == "External",
                        let endpoint = create(nil, entry)?.takeRetainedValue()
                    else { continue }
                    var edid = [UInt8](repeating: 0, count: 128)
                    let edidStatus = edid.withUnsafeMutableBytes {
                        read(endpoint, 0x50, 0, $0.baseAddress, UInt32($0.count))
                    }
                    guard edidStatus == KERN_SUCCESS,
                        edid.prefix(8).elementsEqual([0, 255, 255, 255, 255, 255, 255, 0]),
                        edid.reduce(UInt8(0), &+) == 0,
                        UInt32(edid[8]) << 8 | UInt32(edid[9])
                            == CGDisplayVendorNumber(target.displayID),
                        UInt32(edid[10]) | UInt32(edid[11]) << 8
                            == CGDisplayModelNumber(target.displayID),
                        UInt32(edid[12]) | UInt32(edid[13]) << 8 | UInt32(edid[14]) << 16 | UInt32(
                            edid[15]) << 24
                            == CGDisplaySerialNumber(target.displayID)
                    else { continue }
                    var parent: io_registry_entry_t = 0
                    var address: UInt32 = 0x37
                    if IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent)
                        == KERN_SUCCESS
                    {
                        let provider =
                            IORegistryEntryCreateCFProperty(
                                parent, "EPICProviderClass" as CFString, nil, 0)?
                            .takeRetainedValue() as? String
                        if provider?.contains("MCDP29") == true { address = 0xb7 }
                        IOObjectRelease(parent)
                    }
                    candidates.append((endpoint, address))
                }
                let endpoint = try AppleSiliconDDCTransport.uniqueEndpoint(
                    candidates, iteratorValid: IOIteratorIsValid(iterator) != 0)
                self.target = target
                service = endpoint.0
                chipAddress = endpoint.1
                readI2C = read
                writeI2C = write
                libraries = handles
                initialized = true
            #endif
        }

        deinit {
            for handle in libraries { dlclose(handle) }
        }

        func validateIdentity() throws { try Self.validate(target) }

        private static func validate(_ target: DDCDisplayTarget) throws {
            guard CGDisplayIsOnline(target.displayID) != 0,
                CGDisplayIsBuiltin(target.displayID) == 0
            else { throw DDCError.displayChanged }
            // A hotplug can precede the workspace notification. Recheck uniqueness on the bus
            // queue, including identical panels whose display IDs and UUIDs differ.
            let limit: UInt32 = 65
            var ids = [CGDirectDisplayID](repeating: 0, count: Int(limit))
            var count: UInt32 = 0
            guard CGGetOnlineDisplayList(limit, &ids, &count) == .success, count < limit
            else { throw DDCError.ambiguousConnection }
            let monitors = ids.prefix(Int(count)).compactMap { id -> DDCLiveMonitor? in
                guard CGDisplayIsBuiltin(id) == 0 else { return nil }
                let identity =
                    (CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue())
                    .map { CFUUIDCreateString(nil, $0) as String } ?? ""
                return DDCLiveMonitor(
                    target: DDCDisplayTarget(displayID: id, identity: identity),
                    vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                    serial: CGDisplaySerialNumber(id))
            }
            try target.validate(among: monitors)
        }

        func prepareTransfer() throws {
            usleep(10_000)
            try validateIdentity()
        }

        func transfer(_ bytes: [UInt8]) throws {
            var packet = bytes
            let result = packet.withUnsafeMutableBytes {
                writeI2C(service, chipAddress, 0x51, $0.baseAddress, UInt32($0.count))
            }
            guard result == KERN_SUCCESS else { throw DDCError.transport(result) }
        }

        func waitForMonitor() { usleep(100_000) }

        func read(_ control: DDCControl) throws -> DDCReading {
            for attempt in 0..<3 {
                for _ in 0..<2 {
                    try prepareTransfer()
                    try transfer(DDCPacket.read(control))
                }
                usleep(60_000)
                try validateIdentity()
                var bytes = [UInt8](repeating: 0, count: 12)
                let result = bytes.withUnsafeMutableBytes {
                    readI2C(service, chipAddress, 0x51, $0.baseAddress, UInt32($0.count))
                }
                guard result == KERN_SUCCESS else { throw DDCError.transport(result) }
                do { return try DDCPacket.decode(bytes, for: control) } catch DDCError.invalidReply
                {
                    if attempt < 2 { usleep(50_000) }
                }
            }
            throw DDCError.invalidReply
        }
    }
}
