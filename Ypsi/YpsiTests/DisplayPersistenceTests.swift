import CoreGraphics
import XCTest

@testable import Ypsi

@MainActor
final class DisplayPersistenceTests: XCTestCase {
    func test_FavoritesFollowStableIdentityAcrossRuntimeIDs() {
        let suite = "Ypsi.PersistenceTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UserDefaultsDisplayFavoriteStore(
            defaults: defaults, identity: { _ in "stable-panel" })
        store.setFavorite("mode-a", isFavorite: true, for: 10)
        store.setLastUsedModeID("mode-a", for: 10)
        XCTAssertEqual(store.favorites(for: 999), ["mode-a"])
        XCTAssertEqual(store.lastUsedModeID(for: 999), "mode-a")
    }

    func test_LegacyFavoritesAreMigratedWithoutRuntimePrefix() {
        let suite = "Ypsi.PersistenceTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["99_1920x1080_3840x2160_60.00_hidpi_none_0"], forKey: "display.favorites.99")
        let store = UserDefaultsDisplayFavoriteStore(
            defaults: defaults, identity: { _ in "panel-a" })
        XCTAssertEqual(store.favorites(for: 99), ["1920x1080_3840x2160_60.00_hidpi_none_0"])
        XCTAssertEqual(store.favorites(for: 111), store.favorites(for: 99))
    }

    func test_ModeIdentityIsPortableAndFractionalRefreshRemainsDistinct() {
        let first = DisplayMode(
            displayID: 1, pointSize: CGSize(width: 1920, height: 1080),
            pixelSize: CGSize(width: 3840, height: 2160), refreshRate: 59.94, isHiDPI: true)
        let second = DisplayMode(
            displayID: 2, pointSize: first.pointSize,
            pixelSize: first.pixelSize, refreshRate: 59.94, isHiDPI: true)
        XCTAssertEqual(first.id, second.id)
        XCTAssertTrue(SavedDisplayMode(first).matches(second))
        XCTAssertEqual(first.refreshLabel, "59.94 Hz")
        XCTAssertFalse(SavedDisplayMode.sameRefresh(59.94, 60))
    }
}
