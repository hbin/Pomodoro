import XCTest
@testable import Pomodoro

@MainActor
final class SettingsCardHeightTests: XCTestCase {
    func testSettingsMaxHeightIs820() {
        XCTAssertEqual(PopoverRootView.settingsMaxHeight, 820)
    }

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

    func testSettingsCardKeepsItsMinimumWithoutMeasuredContent() {
        XCTAssertEqual(
            PopoverRootView.contentHeight(
                showingSettings: true,
                screenVisibleHeight: 1_080
            ),
            592
        )
    }

    func testTimerCardIsUnaffected() {
        XCTAssertEqual(
            PopoverRootView.contentHeight(showingSettings: false, settingsContent: 900),
            510
        )
    }
}
