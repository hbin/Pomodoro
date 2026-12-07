import XCTest
@testable import Pomodoro

final class SettingsCardHeightTests: XCTestCase {
    @MainActor
    func testSettingsMaxHeightStays760() {
        XCTAssertEqual(PopoverRootView.settingsMaxHeight, 760)
    }

    @MainActor
    func testSettingsCardUsesTheMeasuredHeightWhenItFits() {
        XCTAssertEqual(
            PopoverRootView.contentHeight(
                showingSettings: true,
                settingsContent: 698,
                screenVisibleHeight: 1_080
            ),
            735
        )
    }

    @MainActor
    func testSettingsCardIsCappedAt760OnALargeScreen() {
        XCTAssertEqual(
            PopoverRootView.contentHeight(
                showingSettings: true,
                settingsContent: 1_200,
                screenVisibleHeight: 1_080
            ),
            760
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
