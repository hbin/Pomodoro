import Foundation
import PomodoroCore
import UserNotifications
import XCTest
@testable import Pomodoro

private final class DurationResetClock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_800_000_000)

    func advance(_ seconds: TimeInterval) {
        date = date.addingTimeInterval(seconds)
    }
}

@MainActor
private final class DurationResetTicker: TickerScheduling {
    private var handler: (@MainActor () -> Void)?

    var isRunning: Bool { handler != nil }

    func start(handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    func stop() {
        handler = nil
    }

    func fire() {
        handler?()
    }
}

private final class DurationResetNotifications: NotificationScheduling {
    func requestAuthorization() async -> Bool { true }

    func authorizationStatus() async -> UNAuthorizationStatus { .authorized }

    @discardableResult
    func schedule(
        at date: Date,
        phase: Phase,
        ifCurrent shouldInstall: @escaping @MainActor () -> Bool
    ) async -> Bool {
        shouldInstall()
    }

    func cancel() {}
}

private final class DurationResetFocusStore: FocusSessionStoring {
    func append(_ record: FocusSessionRecord) throws {}
    func load() throws -> [FocusSessionRecord] { [] }
}

@MainActor
private final class DurationResetAnnouncements {
    private(set) var messages: [String] = []

    func record(_ message: String) {
        messages.append(message)
    }
}

final class TimerModelDurationResetTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "PomodoroDurationResetTests-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
        try super.tearDownWithError()
    }

    @MainActor
    func testResetRestoresAllThreeLengthsAndPersistsThem() throws {
        let clock = DurationResetClock()
        let (model, _, store) = try makeModel(
            clock: clock,
            durations: IntervalDurations(
                focusMinutes: 40,
                shortBreakMinutes: 12,
                longBreakMinutes: 30
            )
        )

        model.resetDurationsToDefaults()

        XCTAssertEqual(model.durations, .defaults)
        XCTAssertTrue(model.durations.isDefault)
        XCTAssertEqual(store.load().state.durations, .defaults)
        XCTAssertEqual(model.snapshot.totalSeconds, 25 * 60)
        XCTAssertEqual(model.snapshot.remainingSeconds, 25 * 60)
    }

    @MainActor
    func testResetFromAPartialEditRestoresEveryLength() throws {
        let clock = DurationResetClock()
        let (model, _, store) = try makeModel(clock: clock)

        model.setDurationMinutes(30, for: .longBreak)
        XCTAssertEqual(model.durations.focusMinutes, 25)
        XCTAssertEqual(model.durations.shortBreakMinutes, 5)
        XCTAssertEqual(model.durations.longBreakMinutes, 30)

        model.resetDurationsToDefaults()

        XCTAssertEqual(model.durations, .defaults)
        XCTAssertEqual(store.load().state.durations, .defaults)
    }

    @MainActor
    func testResetWhileRunningKeepsTheActiveInterval() throws {
        let clock = DurationResetClock()
        let (model, ticker, store) = try makeModel(
            clock: clock,
            durations: IntervalDurations(
                focusMinutes: 40,
                shortBreakMinutes: 12,
                longBreakMinutes: 30
            )
        )
        model.startFocus()
        clock.advance(120)
        ticker.fire()
        let activeEndDate = try XCTUnwrap(model.snapshot.endDate)

        model.resetDurationsToDefaults()

        XCTAssertEqual(model.snapshot.runState, .running)
        XCTAssertEqual(model.snapshot.totalSeconds, 40 * 60)
        XCTAssertEqual(model.remainingSeconds, 40 * 60 - 120)
        XCTAssertEqual(model.displaySeconds, 40 * 60 - 120)
        XCTAssertEqual(model.snapshot.endDate, activeEndDate)
        XCTAssertEqual(store.load().state.durations, .defaults)

        model.endInterval()
        XCTAssertEqual(model.snapshot.phase, .shortBreak)
        XCTAssertEqual(model.snapshot.runState, .idle)
        XCTAssertEqual(model.snapshot.totalSeconds, 5 * 60)
        XCTAssertEqual(model.snapshot.remainingSeconds, 5 * 60)
    }

    @MainActor
    func testResetWhilePausedKeepsTheStoredRemainder() throws {
        let clock = DurationResetClock()
        let (model, ticker, store) = try makeModel(
            clock: clock,
            durations: IntervalDurations(
                focusMinutes: 40,
                shortBreakMinutes: 12,
                longBreakMinutes: 30
            )
        )
        model.startFocus()
        clock.advance(60)
        ticker.fire()
        model.togglePause()
        let pausedRemaining = model.remainingSeconds

        model.resetDurationsToDefaults()

        XCTAssertEqual(model.snapshot.runState, .paused)
        XCTAssertEqual(model.snapshot.totalSeconds, 40 * 60)
        XCTAssertEqual(model.snapshot.remainingSeconds, pausedRemaining)
        XCTAssertEqual(model.snapshot.endDate, nil)
        XCTAssertEqual(store.load().state.durations, .defaults)

        model.togglePause()
        XCTAssertEqual(model.snapshot.runState, .running)
        XCTAssertEqual(model.snapshot.totalSeconds, 40 * 60)
        XCTAssertEqual(model.snapshot.remainingSeconds, pausedRemaining)
    }

    @MainActor
    func testResetWhenAlreadyDefaultKeepsTheValuesAndDoesNotFail() throws {
        let clock = DurationResetClock()
        let (model, _, store) = try makeModel(clock: clock)

        model.resetDurationsToDefaults()

        XCTAssertEqual(model.durations, .defaults)
        XCTAssertEqual(store.load().state.durations, .defaults)
        XCTAssertEqual(model.snapshot.totalSeconds, 25 * 60)
    }

    @MainActor
    func testSuccessfulResetAnnouncesOnceAndRepeatedResetDoesNot() throws {
        let clock = DurationResetClock()
        let announcements = DurationResetAnnouncements()
        let (model, _, _) = try makeModel(
            clock: clock,
            durations: IntervalDurations(
                focusMinutes: 40,
                shortBreakMinutes: 12,
                longBreakMinutes: 30
            ),
            announcements: announcements
        )

        model.resetDurationsToDefaults()

        XCTAssertEqual(announcements.messages.count, 1)
        XCTAssertEqual(
            announcements.messages,
            [L10n.string("announcements.durations_reset")]
        )

        model.resetDurationsToDefaults()

        XCTAssertEqual(announcements.messages.count, 1)
    }

    @MainActor
    func testResetWhenAlreadyAtDefaultsDoesNotAnnounce() throws {
        let clock = DurationResetClock()
        let announcements = DurationResetAnnouncements()
        let (model, _, store) = try makeModel(
            clock: clock,
            announcements: announcements
        )

        model.resetDurationsToDefaults()

        XCTAssertTrue(announcements.messages.isEmpty)
        XCTAssertEqual(model.durations, .defaults)
        XCTAssertEqual(store.load().state.durations, .defaults)
    }

    @MainActor
    private func makeModel(
        clock: DurationResetClock,
        durations: IntervalDurations = .defaults,
        announcements: DurationResetAnnouncements? = nil
    ) throws -> (TimerModel, DurationResetTicker, StateStore) {
        let store = StateStore(directory: directory)
        try store.save(
            PersistedState(
                durations: durations,
                chimeSound: .none
            )
        )
        let ticker = DurationResetTicker()
        let model = TimerModel(
            store: store,
            focusSessionStore: DurationResetFocusStore(),
            notifications: DurationResetNotifications(),
            sounds: SoundPlayer(chimeData: { _, _ in nil }),
            ticker: ticker,
            now: { clock.date },
            announce: { message in
                announcements?.record(message)
            }
        )
        return (model, ticker, store)
    }
}
