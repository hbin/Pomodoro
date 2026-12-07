import Foundation
import PomodoroCore
import UserNotifications
import XCTest
@testable import Pomodoro

private final class FirstTickClock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(_ seconds: TimeInterval) { date = date.addingTimeInterval(seconds) }
}

@MainActor
private final class FirstTickTicker: TickerScheduling {
    private var handler: (@MainActor () -> Void)?
    var isRunning: Bool { handler != nil }
    func start(handler: @escaping @MainActor () -> Void) { self.handler = handler }
    func stop() { handler = nil }
    func fire() { handler?() }
}

private final class FirstTickNotifications: NotificationScheduling {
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

private final class FirstTickFocusStore: FocusSessionStoring {
    func append(_ record: FocusSessionRecord) throws {}
    func load() throws -> [FocusSessionRecord] { [] }
}

private final class TickLog: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var ticks: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func record() {
        lock.lock()
        count += 1
        lock.unlock()
    }
}

final class FirstTickTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PomodoroFirstTick-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
    }

    /// The owner's report: a break ending into an auto-started focus with no
    /// chime lost the 01:00 -> 00:59 tick.
    @MainActor
    func testAutoStartFromBreakPlaysTheFirstTickAtTheFirstDecrement() throws {
        let clock = FirstTickClock()
        let log = TickLog()
        let (model, ticker) = try makeModel(clock: clock, log: log, chimeSound: .none)

        model.startBreak(.shortBreak)
        clock.advance(60)
        ticker.fire()

        XCTAssertEqual(model.phase, .focus)
        XCTAssertEqual(model.displaySeconds, 60)
        XCTAssertEqual(log.ticks, 0, "the starting second must not tick")

        assertOneTickPerSecond(model, ticker: ticker, log: log, clock: clock, from: 60, for: 4)
    }

    /// With a chime the display is held at 01:00 during the auto-start delay;
    /// the first real decrement must still tick, and the held seconds must not.
    @MainActor
    func testAutoStartWithChimeTicksOnTheFirstDecrementAfterTheDelay() throws {
        let clock = FirstTickClock()
        let log = TickLog()
        let (model, ticker) = try makeModel(clock: clock, log: log, chimeSound: .synthetic)

        model.startBreak(.shortBreak)
        clock.advance(60)
        ticker.fire()

        XCTAssertEqual(model.displaySeconds, 60)
        XCTAssertEqual(log.ticks, 0)

        var heldSeconds = 0
        while model.displaySeconds == 60 {
            clock.advance(1)
            ticker.fire()
            if model.displaySeconds == 59 { break }
            heldSeconds += 1
            XCTAssertLessThan(heldSeconds, 4, "the display did not advance")
            XCTAssertEqual(log.ticks, 0, "no tick while the display is held")
        }
        XCTAssertEqual(model.displaySeconds, 59)
        XCTAssertEqual(log.ticks, 1, "first tick must play on the first decrement")

        assertOneTickPerSecond(model, ticker: ticker, log: log, clock: clock, from: 59, for: 3)
    }

    @MainActor
    func testManualStartPlaysTheFirstTickAtTheFirstDecrement() throws {
        let clock = FirstTickClock()
        let log = TickLog()
        let (model, ticker) = try makeModel(clock: clock, log: log, chimeSound: .none)

        model.startFocus()
        XCTAssertEqual(model.displaySeconds, 60)
        XCTAssertEqual(log.ticks, 0)

        assertOneTickPerSecond(model, ticker: ticker, log: log, clock: clock, from: 60, for: 4)
    }

    @MainActor
    func testResumeKeepsTheFirstTickAtTheNextDecrement() throws {
        let clock = FirstTickClock()
        let log = TickLog()
        let (model, ticker) = try makeModel(clock: clock, log: log, chimeSound: .none)

        model.startFocus()
        clock.advance(10)
        ticker.fire()
        let ticksBeforePause = log.ticks
        model.togglePause()
        clock.advance(5)
        model.togglePause()

        clock.advance(1)
        ticker.fire()

        XCTAssertEqual(log.ticks, ticksBeforePause + 1)
    }

    @MainActor
    func testAutoStartedBreakDoesNotTick() throws {
        let clock = FirstTickClock()
        let log = TickLog()
        let (model, ticker) = try makeModel(
            clock: clock,
            log: log,
            chimeSound: .none,
            autoStartFocus: false,
            autoStartBreak: true
        )

        model.startFocus()
        clock.advance(60)
        ticker.fire()
        XCTAssertEqual(model.phase, .shortBreak)
        let ticksAtSwitch = log.ticks

        for _ in 0..<3 {
            clock.advance(1)
            ticker.fire()
        }
        XCTAssertEqual(log.ticks, ticksAtSwitch)
    }

    // MARK: - Helpers

    @MainActor
    private func assertOneTickPerSecond(
        _ model: TimerModel,
        ticker: FirstTickTicker,
        log: TickLog,
        clock: FirstTickClock,
        from startSecond: Int,
        for seconds: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let startTicks = log.ticks
        for step in 1...seconds {
            clock.advance(1)
            ticker.fire()
            XCTAssertEqual(
                model.displaySeconds,
                startSecond - step,
                file: file,
                line: line
            )
            XCTAssertEqual(log.ticks, startTicks + step, file: file, line: line)
        }
    }

    @MainActor
    private func makeModel(
        clock: FirstTickClock,
        log: TickLog,
        chimeSound: ChimeSound,
        autoStartFocus: Bool = true,
        autoStartBreak: Bool = false
    ) throws -> (TimerModel, FirstTickTicker) {
        let store = StateStore(directory: directory)
        try store.save(
            PersistedState(
                durations: IntervalDurations(
                    focusMinutes: 1,
                    shortBreakMinutes: 1,
                    longBreakMinutes: 1
                ),
                chimeEnabled: chimeSound != .none,
                tickEnabled: true,
                tickSound: .synthetic,
                chimeSound: chimeSound,
                autoStartBreak: autoStartBreak,
                autoStartFocus: autoStartFocus
            )
        )
        let ticker = FirstTickTicker()
        let model = TimerModel(
            store: store,
            focusSessionStore: FirstTickFocusStore(),
            notifications: FirstTickNotifications(),
            sounds: SoundPlayer(
                chimeData: { _, _ in nil },
                onTickPlayed: { log.record() }
            ),
            ticker: ticker,
            now: { clock.date }
        )
        return (model, ticker)
    }
}
