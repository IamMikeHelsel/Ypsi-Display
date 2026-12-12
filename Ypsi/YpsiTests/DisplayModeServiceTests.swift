import CoreGraphics
import XCTest

@testable import Ypsi

@MainActor
final class DisplayModeServiceTests: XCTestCase {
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
