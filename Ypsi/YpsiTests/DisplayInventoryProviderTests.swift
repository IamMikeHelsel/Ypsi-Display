import CoreGraphics
import XCTest

@testable import Ypsi

@MainActor
final class DisplayInventoryProviderTests: XCTestCase {
    func testPruneHandlesCountWithinBounds() {
        let provider = CoreGraphicsDisplayInventoryProvider()
        var displays: [CGDirectDisplayID] = [1, 2, 3, 0, 0]  // count 5
        let count: UInt32 = 3

        provider.prune(displays: &displays, count: count)

        XCTAssertEqual(displays, [1, 2, 3])
    }

    func testPruneHandlesCountEqualBounds() {
        let provider = CoreGraphicsDisplayInventoryProvider()
        var displays: [CGDirectDisplayID] = [1, 2, 3]
        let count: UInt32 = 3

        provider.prune(displays: &displays, count: count)

        XCTAssertEqual(displays, [1, 2, 3])
    }

    func testPruneHandlesCountExceedingBounds() {
        let provider = CoreGraphicsDisplayInventoryProvider()
        var displays: [CGDirectDisplayID] = [1, 2, 3]
        let count: UInt32 = 5  // Exceeds array size

        provider.prune(displays: &displays, count: count)

        XCTAssertEqual(displays, [1, 2, 3])  // Should not crash and keep all
    }
}
