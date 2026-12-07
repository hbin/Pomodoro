import Foundation
import PomodoroCore
import UserNotifications
import XCTest
@testable import Pomodoro

private final class AutoStartClock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(_ seconds: TimeInterval) { date = date.addingTimeInterval(seconds) }
}

@MainActor
private final class AutoStartTicker: TickerScheduling {
    private var handler: (@MainActor () -> Void)?
    var isRunning: Bool { handler != nil }
    func start(handler: @escaping @MainActor () -> Void) { self.handler = handler }
    func stop() { handler = nil }
    func fire() { handler?() }
}

private final class AutoStartNotifications: NotificationScheduling {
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

private final class AutoStartFocusStore: FocusSessionStoring {
    func append(_ record: FocusSessionRecord) throws {}
    func load() throws -> [FocusSessionRecord] { [] }
}

private final class AutoStartCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() {
        lock.lock()
        value += 1
        lock.unlock()
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

final class TimerModelAutoStartDelayTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PomodoroAutoStartTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
    }

    @MainActor
    func testAutoStartBreakWaitsFixedTwoSecondsWithAChime() throws {
        let clock = AutoStartClock()
        let (model, ticker, _) = try makeModel(
            autoStartBreak: true,
            chimeSound: .synthetic,
            clock: clock
        )

        model.startFocus()
        clock.advance(25 * 60 + 1)
        ticker.fire()

        let completion = clock.date
        XCTAssertEqual(model.runState, .running)
        XCTAssertEqual(model.phase, .shortBreak)
        XCTAssertEqual(
            model.snapshot.endDate,
            completion.addingTimeInterval(2.0 + 5 * 60)
        )
    }

    @MainActor
    func testAutoStartFocusWaitsFixedTwoSecondsWithAChime() throws {
        let clock = AutoStartClock()
        let (model, ticker, _) = try makeModel(
            autoStartFocus: true,
            chimeSound: .synthetic,
            clock: clock
        )

        model.startBreak(.shortBreak)
        clock.advance(5 * 60 + 1)
        ticker.fire()

        let completion = clock.date
        XCTAssertEqual(model.runState, .running)
        XCTAssertEqual(model.phase, .focus)
        XCTAssertEqual(
            model.snapshot.endDate,
            completion.addingTimeInterval(2.0 + 25 * 60)
        )
    }

    @MainActor
    func testAutoStartIsImmediateWhenTheChimeIsNone() throws {
        let clock = AutoStartClock()
        let (model, ticker, _) = try makeModel(
            autoStartBreak: true,
            chimeSound: .none,
            clock: clock
        )

        model.startFocus()
        clock.advance(25 * 60 + 1)
        ticker.fire()

        let completion = clock.date
        XCTAssertEqual(model.runState, .running)
        XCTAssertEqual(model.phase, .shortBreak)
        XCTAssertEqual(
            model.snapshot.endDate,
            completion.addingTimeInterval(5 * 60)
        )
    }

    @MainActor
    func testAutoStartDelayDoesNotDependOnTheSelectedChime() throws {
        let clock = AutoStartClock()
        let (model, ticker, _) = try makeModel(
            autoStartBreak: true,
            chimeSound: .clockAlarm,
            clock: clock
        )

        model.startFocus()
        clock.advance(25 * 60 + 1)
        ticker.fire()

        let completion = clock.date
        XCTAssertEqual(
            model.snapshot.endDate,
            completion.addingTimeInterval(2.0 + 5 * 60)
        )
        XCTAssertNotEqual(
            model.snapshot.endDate,
            completion.addingTimeInterval(
                SoundPlayer.focusChimeDuration + 5 * 60
            )
        )
    }

    @MainActor
    func testAutoStartDoesNotTouchTheChimeChannelAgain() throws {
        let clock = AutoStartClock()
        let chimeRequests = AutoStartCounter()
        let channel = RecordingPreviewChannel()
        let sounds = SoundPlayer(
            previewChannel: channel,
            chimeData: { _, _ in
                chimeRequests.increment()
                return nil
            }
        )
        let (model, ticker, _) = try makeModel(
            autoStartBreak: true,
            chimeSound: .synthetic,
            sounds: sounds,
            clock: clock
        )

        model.startFocus()
        clock.advance(25 * 60 + 1)
        ticker.fire()
        XCTAssertEqual(chimeRequests.count, 1)
        let stopsAtCompletion = channel.stopCount

        // The next interval is already running with its end pushed out by the
        // fixed delay. Nothing at the 2 s mark may stop or restart the chime.
        clock.advance(2.0)
        ticker.fire()

        XCTAssertEqual(chimeRequests.count, 1)
        XCTAssertEqual(channel.stopCount, stopsAtCompletion)
        XCTAssertEqual(model.runState, .running)
    }

    // MARK: - Helpers

    @MainActor
    private func makeModel(
        autoStartBreak: Bool = false,
        autoStartFocus: Bool = false,
        chimeSound: ChimeSound = .none,
        sounds: SoundPlayer? = nil,
        clock: AutoStartClock
    ) throws -> (TimerModel, AutoStartTicker, AutoStartNotifications) {
        let store = StateStore(directory: directory)
        try store.save(
            PersistedState(
                chimeEnabled: chimeSound != .none,
                chimeSound: chimeSound,
                autoStartBreak: autoStartBreak,
                autoStartFocus: autoStartFocus
            )
        )

        let ticker = AutoStartTicker()
        let notifications = AutoStartNotifications()
        let model = TimerModel(
            store: store,
            focusSessionStore: AutoStartFocusStore(),
            notifications: notifications,
            sounds: sounds ?? SoundPlayer(chimeData: { _, _ in nil }),
            ticker: ticker,
            now: { clock.date }
        )
        return (model, ticker, notifications)
    }
}
