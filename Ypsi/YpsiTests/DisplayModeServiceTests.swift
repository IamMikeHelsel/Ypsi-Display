import CoreGraphics
import XCTest

@testable import Ypsi

@MainActor
final class DisplayModeServiceTests: XCTestCase {
    func test_ChangedTargetBeforeOrDuringFailureCannotReceiveAWrite() {
        var valid = false
        XCTAssertThrowsError(
            try CoreGraphicsDisplayModeSwitcher.guardedChange(
                isCurrent: { valid },
                change: {
                    XCTFail("Unexpected write")
                    return .success
                },
                rollback: {
                    XCTFail("Unexpected rollback")
                    return .success
                },
                restored: { true }))
        valid = true
        XCTAssertThrowsError(
            try CoreGraphicsDisplayModeSwitcher.guardedChange(
                isCurrent: { valid },
                change: {
                    valid = false
                    return .failure
                },
                rollback: {
                    XCTFail("Rollback targeted a replacement")
                    return .success
                },
                restored: { true })
        ) { error in
            guard case DisplayModeSwitchError.failedToRollback = error else {
                return XCTFail("Recovery must remain available")
            }
        }
    }

    func test_IgnoredImmediateRollbackReportsARecoveryFailure() {
        XCTAssertThrowsError(
            try CoreGraphicsDisplayModeSwitcher.guardedChange(
                isCurrent: { true }, change: { .failure }, rollback: { .success },
                restored: { false })
        ) { error in
            guard case DisplayModeSwitchError.failedToRollback = error else {
                return XCTFail("Unexpected rollback result")
            }
        }
    }

    func testApplyThrowsMissingUnderlyingModeError() throws {
        // Given
        let switcher = CoreGraphicsDisplayModeSwitcher()
        let mode = DisplayMode(
            displayID: 1,
            pointSize: CGSize(width: 1920, height: 1080),
            pixelSize: CGSize(width: 1920, height: 1080),
            refreshRate: 60,
            isHiDPI: false
        )

        // Then
        XCTAssertThrowsError(try switcher.apply(mode: mode)) { error in
            guard let modeError = error as? DisplayModeSwitchError else {
                XCTFail("Expected DisplayModeSwitchError, but got \(error)")
                return
            }

            if case .missingUnderlyingMode = modeError {
                // Success
            } else {
                XCTFail("Expected .missingUnderlyingMode, but got \(modeError)")
            }
        }
    }
}
