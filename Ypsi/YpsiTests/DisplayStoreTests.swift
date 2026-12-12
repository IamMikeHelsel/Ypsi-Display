import CoreGraphics
import XCTest

@testable import Ypsi

@MainActor
final class DisplayStoreTests: XCTestCase {
    func testRefreshUsesProviderResults() {
        let main = DisplayInfo(
            displayID: 1,
            name: "Studio Display",
            resolution: CGSize(width: 5120, height: 2880),
            currentPointSize: CGSize(width: 2560, height: 1440),
            refreshRate: 60,
            colorSpaceName: "Display P3",
            isMainDisplay: true,
            isBuiltIn: false,
            brightness: 1.0
        )

        let external = DisplayInfo(
            displayID: 2,
            name: "Projector",
            resolution: CGSize(width: 1920, height: 1080),
            currentPointSize: CGSize(width: 1920, height: 1080),
            refreshRate: nil,
            colorSpaceName: nil,
            isMainDisplay: false,
            isBuiltIn: false,
            brightness: 1.0
        )

        let stubProvider = StubDisplayProvider(displays: [main, external])
        let store = DisplayStore(provider: stubProvider)

        XCTAssertEqual(store.displays, [main, external])
    }
}

private struct StubDisplayProvider: DisplayInventoryProviding {
    let displays: [DisplayInfo]

    func fetchDisplays() -> [DisplayInfo] {
        displays
    }
}
