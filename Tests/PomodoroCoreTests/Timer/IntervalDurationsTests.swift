import XCTest
@testable import PomodoroCore

final class IntervalDurationsTests: XCTestCase {
    func testShippedDefaultsAre25FiveAnd15() {
        let defaults = IntervalDurations.defaults

        XCTAssertEqual(defaults.focusMinutes, 25)
        XCTAssertEqual(defaults.shortBreakMinutes, 5)
        XCTAssertEqual(defaults.longBreakMinutes, 15)
        XCTAssertEqual(IntervalDurations.DefaultMinutes.focus, 25)
        XCTAssertEqual(IntervalDurations.DefaultMinutes.shortBreak, 5)
        XCTAssertEqual(IntervalDurations.DefaultMinutes.longBreak, 15)
        XCTAssertEqual(IntervalDurations(), defaults)
    }

    func testTimerStateStartsWithTheSameFocusDefault() {
        let state = TimerState.initial

        XCTAssertEqual(
            state.selectedFocusMinutes,
            IntervalDurations.DefaultMinutes.focus
        )
        XCTAssertEqual(
            state.totalSeconds,
            TimeInterval(IntervalDurations.DefaultMinutes.focus * 60)
        )
        XCTAssertEqual(state.totalSeconds, state.remainingSeconds)
    }

    func testOnlyTheAllDefaultValueIsDefault() {
        var durations = IntervalDurations.defaults
        XCTAssertTrue(durations.isDefault)

        durations.shortBreakMinutes = 6
        XCTAssertFalse(durations.isDefault)

        durations = IntervalDurations.defaults
        durations.longBreakMinutes = 14
        XCTAssertFalse(durations.isDefault)

        durations = IntervalDurations.defaults
        durations.focusMinutes = 26
        XCTAssertFalse(durations.isDefault)
    }

    func testDecodingMissingFieldsUsesTheShippedDefaults() throws {
        let decoded = try JSONDecoder().decode(
            IntervalDurations.self,
            from: Data("{}".utf8)
        )

        XCTAssertEqual(decoded, .defaults)
        XCTAssertEqual(decoded, IntervalDurations())
    }
}
