import CoreGraphics
import XCTest

@testable import Ypsi

@MainActor
final class ModePickerViewModelTests: XCTestCase {
    func test_QuickSizesKeepNearbyAndStarredChoicesWithoutHidingFullList() {
        let display = sampleDisplay()
        let modes = (10...20).map { scale in
            let size = CGSize(width: 160 * scale, height: 90 * scale)
            return DisplayMode(
                displayID: display.id, pointSize: size, pixelSize: size,
                refreshRate: 60, isHiDPI: false)
        }
        let model = ModePickerViewModel(
            display: display, provider: StubModeProvider(modes: modes, currentMode: modes[5]),
            switcher: StubSwitcher(), favoritesStore: StubFavoritesStore())
        model.loadIfNeeded()
        model.toggleFavorite(mode: modes[0])
        let choices = model.quickChoices.map(\.id)
        XCTAssertEqual(choices.count, 6)
        for index in [0, 4, 6] { XCTAssertTrue(choices.contains(modes[index].id)) }
        XCTAssertFalse(choices.contains(modes[5].id))
        XCTAssertEqual(model.allModes.count, 11)
    }

    func test_ScaleAndMatchPreserveShapeButAllResolutionsKeepsOtherTimings() {
        let display = sampleDisplay()
        var modes = sampleModes(for: display.id)
        for size in [
            CGSize(width: 1600, height: 1200), CGSize(width: 640, height: 360),
            CGSize(width: 1366, height: 768),
        ] {
            modes.append(
                DisplayMode(
                    displayID: display.id, pointSize: size, pixelSize: size, refreshRate: 60,
                    isHiDPI: false))
        }
        let model = ModePickerViewModel(
            display: display, provider: StubModeProvider(modes: modes, currentMode: modes[0]),
            switcher: StubSwitcher(), favoritesStore: StubFavoritesStore())
        model.loadIfNeeded()
        XCTAssertEqual(model.allModes.count, 6)
        XCTAssertEqual(model.groupedModes.map(\.key.pointWidth), [1366, 1920, 2560, 3200])
        XCTAssertEqual(model.sliderIndex, 1)
        XCTAssertEqual(model.quickChoices.map(\.pointSize.width), [1366, 2560, 3200])
        model.applyFavorite(modes[3])
        XCTAssertEqual(model.groupedModes.map(\.key.pointWidth), [1600])
        model.revertModeChange()
        XCTAssertEqual(model.sliderIndex, 1)
    }

    func testLoadInitializesGroupsSliderAndFavorites() {
        let display = sampleDisplay()
        let modes = sampleModes(for: display.displayID)
        let provider = StubModeProvider(modes: modes, currentMode: modes[1])
        let favoritesStore = StubFavoritesStore(
            favorites: [display.displayID: [modes[0].id]],
            lastUsed: [:]
        )
        let viewModel = ModePickerViewModel(
            display: display,
            provider: provider,
            switcher: StubSwitcher(),
            favoritesStore: favoritesStore
        )

        viewModel.loadIfNeeded()

        XCTAssertEqual(viewModel.groupedModes.count, 3)
        XCTAssertEqual(viewModel.sliderIndex, 1)  // group containing modes[1]
        XCTAssertEqual(viewModel.favorites.map(\.id), [modes[0].id])
        XCTAssertEqual(viewModel.currentMode?.id, modes[1].id)
    }

    func testApplyFavoriteInvokesSwitcherAndPersistsLastUsed() {
        let display = sampleDisplay()
        let modes = sampleModes(for: display.displayID)
        let switcher = StubSwitcher()
        let favoritesStore = StubFavoritesStore()
        let provider = StubModeProvider(modes: modes, currentMode: modes[0])
        let viewModel = ModePickerViewModel(
            display: display,
            provider: provider,
            switcher: switcher,
            favoritesStore: favoritesStore
        )

        viewModel.loadIfNeeded()
        viewModel.applyFavorite(modes[1])

        XCTAssertEqual(switcher.appliedModes, [modes[1].id])
        XCTAssertNil(favoritesStore.lastUsedModeID(for: display.displayID))
        XCTAssertEqual(viewModel.currentMode?.id, modes[1].id)
        XCTAssertTrue(viewModel.showingConfirmation)
        provider.currentMode = modes[1]
        viewModel.confirmModeChange()
        XCTAssertEqual(favoritesStore.lastUsedModeID(for: display.displayID), modes[1].id)
    }

    func testToggleFavoriteUpdatesStoreAndList() {
        let display = sampleDisplay()
        let modes = sampleModes(for: display.displayID)
        let favoritesStore = StubFavoritesStore()
        let viewModel = ModePickerViewModel(
            display: display,
            provider: StubModeProvider(modes: modes, currentMode: modes[0]),
            switcher: StubSwitcher(),
            favoritesStore: favoritesStore
        )

        viewModel.loadIfNeeded()
        viewModel.toggleFavorite(mode: modes[0])

        XCTAssertTrue(viewModel.modeIsFavorite(modes[0]))
        XCTAssertEqual(viewModel.favorites.first?.id, modes[0].id)
        XCTAssertTrue(favoritesStore.favorites(for: display.displayID).contains(modes[0].id))

        viewModel.toggleFavorite(mode: modes[0])
        XCTAssertFalse(viewModel.modeIsFavorite(modes[0]))
        XCTAssertFalse(favoritesStore.favorites(for: display.displayID).contains(modes[0].id))
    }

    func testApplyFailureSetsGenericErrorMessage() {
        let display = sampleDisplay()
        let modes = sampleModes(for: display.displayID)
        let switcher = StubSwitcher()
        switcher.errorToThrow = DisplayModeSwitchError.failedToApply(.failure)

        let viewModel = ModePickerViewModel(
            display: display,
            provider: StubModeProvider(modes: modes, currentMode: modes[0]),
            switcher: switcher,
            favoritesStore: StubFavoritesStore()
        )

        viewModel.loadIfNeeded()
        viewModel.applyFavorite(modes[1])

        XCTAssertEqual(viewModel.errorMessage, "The system refused to switch to the selected mode.")
    }

    func test_RepeatedPreviewRevertsToOriginalModeWithoutPersisting() {
        let display = sampleDisplay()
        let modes = sampleModes(for: display.id)
        let switcher = StubSwitcher()
        let favorites = StubFavoritesStore()
        let model = ModePickerViewModel(
            display: display,
            provider: StubModeProvider(modes: modes, currentMode: modes[0]),
            switcher: switcher, favoritesStore: favorites)
        model.loadIfNeeded()
        model.applyFavorite(modes[1])
        model.applyFavorite(modes[2])
        model.advanceConfirmation(now: Date().addingTimeInterval(16))
        XCTAssertEqual(switcher.appliedModes, [modes[1].id, modes[2].id, modes[0].id])
        XCTAssertEqual(model.currentMode?.id, modes[0].id)
        XCTAssertFalse(model.showingConfirmation)
        XCTAssertNil(favorites.lastUsedModeID(for: display.id))
    }

    func test_FailedRollbackRetainsSnapshotForRetry() {
        let display = sampleDisplay()
        let modes = sampleModes(for: display.id)
        let switcher = StubSwitcher()
        let model = ModePickerViewModel(
            display: display,
            provider: StubModeProvider(modes: modes, currentMode: modes[0]),
            switcher: switcher, favoritesStore: StubFavoritesStore())
        model.loadIfNeeded()
        model.applyFavorite(modes[1])
        switcher.errorToThrow = DisplayModeSwitchError.failedToApply(.failure)
        model.revertModeChange()
        XCTAssertTrue(model.showingConfirmation)
        XCTAssertNotNil(model.errorMessage)
        switcher.errorToThrow = nil
        model.revertModeChange()
        XCTAssertFalse(model.showingConfirmation)
        XCTAssertEqual(model.currentMode?.id, modes[0].id)
    }

    func test_FailedSwitchAndImmediateRollbackStillProvideTimedRecovery() {
        let display = sampleDisplay()
        let modes = sampleModes(for: display.id)
        let switcher = StubSwitcher()
        let provider = StubModeProvider(modes: modes, currentMode: modes[0])
        let model = ModePickerViewModel(
            display: display, provider: provider,
            switcher: switcher, favoritesStore: StubFavoritesStore())
        model.loadIfNeeded()
        switcher.errorToThrow = DisplayModeSwitchError.failedToRollback(.failure)
        model.applyFavorite(modes[1])
        XCTAssertTrue(model.showingConfirmation)
        XCTAssertNotNil(model.errorMessage)
        switcher.errorToThrow = nil
        model.advanceConfirmation(now: Date().addingTimeInterval(16))
        XCTAssertEqual(switcher.appliedModes, [modes[0].id])
        XCTAssertFalse(model.showingConfirmation)
    }

    func test_RefreshChoicesRetainActiveVariantAndFractionalRates() {
        let display = sampleDisplay()
        let base = sampleModes(for: display.id)[0]
        let active = DisplayMode(
            displayID: display.id, pointSize: base.pointSize, pixelSize: base.pixelSize,
            refreshRate: 60, isHiDPI: true, ioFlags: 1)
        let cinematic = DisplayMode(
            displayID: display.id, pointSize: base.pointSize, pixelSize: base.pixelSize,
            refreshRate: 23.976, isHiDPI: true)
        let model = ModePickerViewModel(
            display: display,
            provider: StubModeProvider(modes: [base, active, cinematic], currentMode: active),
            switcher: StubSwitcher(), favoritesStore: StubFavoritesStore())
        model.loadIfNeeded()
        XCTAssertEqual(model.refreshChoices.map(\.id), [cinematic.id, active.id])
        XCTAssertTrue(SavedDisplayMode.sameRefresh(23.976, 23.98))
        XCTAssertFalse(SavedDisplayMode.sameRefresh(23.976, 24))
        XCTAssertFalse(SavedDisplayMode.sameRefresh(29.97, 30))
    }

    func test_MoreSpaceIncreasesLogicalWidthAndPreservesRefresh() {
        let display = sampleDisplay()
        var modes = sampleModes(for: display.id)
        modes.append(
            DisplayMode(
                displayID: display.id,
                pointSize: modes[1].pointSize, pixelSize: modes[1].pixelSize,
                refreshRate: 120, isHiDPI: true))
        let model = ModePickerViewModel(
            display: display,
            provider: StubModeProvider(modes: modes, currentMode: modes[0]),
            switcher: StubSwitcher(), favoritesStore: StubFavoritesStore())
        model.loadIfNeeded()
        XCTAssertEqual(model.sliderIndex, 0)
        model.sliderIndex = 1
        XCTAssertEqual(model.currentMode?.pointSize.width, 2560)
        XCTAssertEqual(model.currentMode?.refreshRate, 60)
        XCTAssertEqual(model.refreshChoices.count, 2)
        model.revertModeChange()
    }

    func test_DuplicateModesAndNoOpDoNotStartPreview() {
        let display = sampleDisplay()
        let modes = sampleModes(for: display.id)
        let switcher = StubSwitcher()
        let model = ModePickerViewModel(
            display: display,
            provider: StubModeProvider(modes: modes + modes, currentMode: modes[0]),
            switcher: switcher, favoritesStore: StubFavoritesStore())
        model.loadIfNeeded()
        model.applyFavorite(modes[0])
        XCTAssertEqual(model.allModes.count, modes.count)
        XCTAssertFalse(model.showingConfirmation)
        XCTAssertTrue(switcher.appliedModes.isEmpty)
    }

    func test_UnavailableReconnectModeIsReportedWithoutWrites() {
        let display = sampleDisplay()
        let modes = sampleModes(for: display.id)
        let switcher = StubSwitcher()
        let model = ModePickerViewModel(
            display: display,
            provider: StubModeProvider(modes: [modes[0]], currentMode: modes[0]),
            switcher: switcher, favoritesStore: StubFavoritesStore())
        model.loadIfNeeded()
        model.restoreConfirmedMode(SavedDisplayMode(modes[1]))
        XCTAssertTrue(switcher.appliedModes.isEmpty)
        XCTAssertTrue(model.errorMessage?.contains("unavailable") == true)
    }

    func test_FailedSecondPreviewPreservesOriginalRecovery() {
        let display = sampleDisplay()
        let modes = sampleModes(for: display.id)
        let switcher = StubSwitcher()
        let model = ModePickerViewModel(
            display: display,
            provider: StubModeProvider(modes: modes, currentMode: modes[0]),
            switcher: switcher, favoritesStore: StubFavoritesStore())
        model.loadIfNeeded()
        model.applyFavorite(modes[1])
        switcher.errorToThrow = DisplayModeSwitchError.failedToApply(.failure)
        model.applyFavorite(modes[2])
        XCTAssertTrue(model.showingConfirmation)
        XCTAssertEqual(model.currentMode?.id, modes[1].id)
        switcher.errorToThrow = nil
        model.advanceConfirmation(now: Date().addingTimeInterval(16))
        XCTAssertEqual(model.currentMode?.id, modes[0].id)
    }
}

// MARK: - Test helpers

private func sampleDisplay() -> DisplayInfo {
    DisplayInfo(
        displayID: 99,
        name: "Test Panel",
        resolution: CGSize(width: 3840, height: 2160),
        currentPointSize: CGSize(width: 1920, height: 1080),
        refreshRate: 60,
        colorSpaceName: "P3",
        isMainDisplay: true,
        isBuiltIn: false,
        brightness: 1.0
    )
}

private func sampleModes(for displayID: CGDirectDisplayID) -> [DisplayMode] {
    [
        DisplayMode(
            displayID: displayID,
            pointSize: CGSize(width: 1920, height: 1080),
            pixelSize: CGSize(width: 3840, height: 2160),
            refreshRate: 60,
            isHiDPI: true
        ),
        DisplayMode(
            displayID: displayID,
            pointSize: CGSize(width: 2560, height: 1440),
            pixelSize: CGSize(width: 5120, height: 2880),
            refreshRate: 60,
            isHiDPI: true
        ),
        DisplayMode(
            displayID: displayID,
            pointSize: CGSize(width: 3200, height: 1800),
            pixelSize: CGSize(width: 3200, height: 1800),
            refreshRate: 60,
            isHiDPI: false
        ),
    ]
}

private final class StubModeProvider: DisplayModeProviding {
    let modes: [DisplayMode]
    var currentMode: DisplayMode?

    init(modes: [DisplayMode], currentMode: DisplayMode?) {
        self.modes = modes
        self.currentMode = currentMode
    }

    func fetchModes(for displayID: CGDirectDisplayID) -> [DisplayMode] {
        modes
    }

    func currentMode(for displayID: CGDirectDisplayID) -> DisplayMode? {
        currentMode
    }
}

private final class StubSwitcher: DisplayModeSwitching {
    var appliedModes: [String] = []
    var errorToThrow: Error?

    func apply(mode: DisplayMode) throws {
        if let error = errorToThrow {
            throw error
        }
        appliedModes.append(mode.id)
    }
}

private final class StubFavoritesStore: DisplayFavoriteStoring {
    private var favoritesByDisplay: [CGDirectDisplayID: Set<String>]
    private var lastUsedByDisplay: [CGDirectDisplayID: String?]

    init(
        favorites: [CGDirectDisplayID: [String]] = [:],
        lastUsed: [CGDirectDisplayID: String?] = [:]
    ) {
        favoritesByDisplay = favorites.mapValues { Set($0) }
        lastUsedByDisplay = lastUsed
    }

    func favorites(for displayID: CGDirectDisplayID) -> Set<String> {
        favoritesByDisplay[displayID] ?? []
    }

    func setFavorite(_ modeID: String, isFavorite: Bool, for displayID: CGDirectDisplayID) {
        var favorites = favorites(for: displayID)
        if isFavorite {
            favorites.insert(modeID)
        } else {
            favorites.remove(modeID)
        }
        favoritesByDisplay[displayID] = favorites
    }

    func lastUsedModeID(for displayID: CGDirectDisplayID) -> String? {
        lastUsedByDisplay[displayID] ?? nil
    }

    func setLastUsedModeID(_ modeID: String?, for displayID: CGDirectDisplayID) {
        lastUsedByDisplay[displayID] = modeID
    }
}
