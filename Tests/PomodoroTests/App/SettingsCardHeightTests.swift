import XCTest
@testable import Pomodoro

final class SettingsCardHeightTests: XCTestCase {
    @MainActor
    func testSettingsMaxHeightIs820() {
        XCTAssertEqual(PopoverRootView.settingsMaxHeight, 820)
    }

    @MainActor
    func testSettingsCardUsesTheMeasuredHeightWhenItFits() {
        XCTAssertEqual(
            PopoverRootView.contentHeight(
                showingSettings: true,
                settingsContent: 764,
                screenVisibleHeight: 1_080
            ),
            801
        )
    }

    @MainActor
    func testSettingsCardIsCappedAt820OnALargeScreen() {
        XCTAssertEqual(
            PopoverRootView.contentHeight(
                showingSettings: true,
                settingsContent: 1_200,
                screenVisibleHeight: 1_080
            ),
            820
        )
    }

    @MainActor
    func testSmallScreenClampsToVisibleFrameMinus16() {
        XCTAssertEqual(
            PopoverRootView.contentHeight(
                showingSettings: true,
                settingsContent: 1_200,
                screenVisibleHeight: 775
            ),
            759
        )
    }

    @MainActor
    func testSettingsCardKeepsItsMinimumWithoutMeasuredContent() {
        XCTAssertEqual(
            PopoverRootView.contentHeight(
                showingSettings: true,
                screenVisibleHeight: 1_080
            ),
            592
        )
    }

    @MainActor
    func testTimerCardIsUnaffected() {
        XCTAssertEqual(
            PopoverRootView.contentHeight(showingSettings: false, settingsContent: 900),
            510
        )
    }
}
