import Foundation
import PomodoroCore
import UserNotifications
import XCTest
@testable import Pomodoro

private let focusSessionReferenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private final class FocusSessionTestClock: @unchecked Sendable {
    var date: Date

    init(_ date: Date = focusSessionReferenceDate) {
        self.date = date
    }

    func advance(_ seconds: TimeInterval) {
        date = date.addingTimeInterval(seconds)
    }
}

@MainActor
private final class FocusSessionTestTicker: TickerScheduling {
    private var handler: (@MainActor () -> Void)?

    var isRunning: Bool {
        handler != nil
    }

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

@MainActor
private final class FocusSessionTestNotifications: NotificationScheduling {
    func requestAuthorization() async -> Bool {
        true
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        .authorized
    }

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

private final class FocusSessionRecordingStore: FocusSessionStoring {
    var records: [FocusSessionRecord] = []
    var shouldFailAppends = false
    var shouldFailLoads = false
    private(set) var appendAttempts = 0

    func append(_ record: FocusSessionRecord) throws {
        appendAttempts += 1
        if shouldFailAppends {
            throw FocusSessionTestError.appendFailed
        }
        guard !records.contains(where: { $0.sessionId == record.sessionId }) else {
            return
        }
        records.append(record)
    }

    func load() throws -> [FocusSessionRecord] {
        if shouldFailLoads {
            throw FocusSessionTestError.loadFailed
        }
        return records
    }
}

private enum FocusSessionTestError: Error {
    case appendFailed
    case loadFailed
}

final class TimerModelFocusSessionTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "PomodoroFocusSessionTests-\(UUID().uuidString)",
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
    func testTodaySummaryUsesLocalEndDateAndCountsNaturalCompletionsOnce() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3_600))
        let midnight = calendar.startOfDay(for: focusSessionReferenceDate)
        let clock = FocusSessionTestClock(midnight.addingTimeInterval(3_600))
        let (model, _, focusStore) = try makeModel(clock: clock)
        let task = try makeTask(title: "Writing")

        func record(ending offset: TimeInterval, seconds: Int = 1_500,
                    task: TaskIdentity? = nil, completion: String = "natural") -> FocusSessionRecord {
            let end = midnight.addingTimeInterval(offset)
            return FocusSessionRecord(
                sessionId: UUID(), phase: "focus", taskId: task?.id, taskTitleSnapshot: task?.title,
                startedAt: end.addingTimeInterval(-TimeInterval(seconds)), endedAt: end,
                focusedSeconds: seconds, plannedSeconds: 1_500, completion: completion,
                focusCyclePosition: 1
            )
        }

        let crossMidnight = record(ending: 0, task: task)
        focusStore.records = [
            record(ending: -1), crossMidnight, crossMidnight, record(ending: 1_500),
            record(ending: 2_000, seconds: 420, completion: "endedEarly"),
            record(ending: 86_400)
        ]
        model.startFocus()
        let summary = try XCTUnwrap(model.todayFocusSummary(calendar: calendar))
        XCTAssertEqual(summary.minutes, 57)
        XCTAssertEqual(summary.completed, 2)

        focusStore.shouldFailLoads = true
        XCTAssertNil(model.todayFocusSummary(calendar: calendar))
    }

    @MainActor
    func testStartingFocusCreatesOneActiveSessionWithTaskSnapshot() throws {
        let task = try makeTask(title: "Draft proposal")
        let clock = FocusSessionTestClock()
        let (model, ticker, focusStore) = try makeModel(
            currentTask: task,
            clock: clock
        )

        model.startFocus()
        let state = try loadState()
        let active = try XCTUnwrap(state.activeFocusSession)

        XCTAssertEqual(active.taskId, task.id)
        XCTAssertEqual(active.taskTitleSnapshot, task.title)
        XCTAssertEqual(active.startedAt, clock.date)
        XCTAssertEqual(active.plannedSeconds, 60)
        XCTAssertTrue(ticker.isRunning)
        XCTAssertEqual(focusStore.records, [])
    }

    @MainActor
    func testPauseAndResumeKeepTheSameActiveSession() throws {
        let clock = FocusSessionTestClock()
        let (model, _, _) = try makeModel(clock: clock)

        model.startFocus()
        let sessionId = try XCTUnwrap(loadState().activeFocusSession).sessionId

        clock.advance(10)
        model.togglePause()
        XCTAssertEqual(try loadState().activeFocusSession?.sessionId, sessionId)

        clock.advance(20)
        model.togglePause()
        XCTAssertEqual(try loadState().activeFocusSession?.sessionId, sessionId)
    }

    @MainActor
    func testNaturalCompletionWritesOneRecordWithScheduledEnd() throws {
        let task = try makeTask(title: "Natural focus")
        let clock = FocusSessionTestClock()
        let (model, ticker, focusStore) = try makeModel(
            currentTask: task,
            clock: clock
        )

        model.startFocus()
        let active = try XCTUnwrap(loadState().activeFocusSession)
        let scheduledEnd = try XCTUnwrap(model.snapshot.endDate)

        clock.advance(61)
        ticker.fire()

        XCTAssertEqual(model.runState, .completed)
        XCTAssertFalse(ticker.isRunning)
        XCTAssertEqual(focusStore.records.count, 1)
        let record = try XCTUnwrap(focusStore.records.first)
        XCTAssertEqual(record.sessionId, active.sessionId)
        XCTAssertEqual(record.phase, "focus")
        XCTAssertEqual(record.taskId, task.id)
        XCTAssertEqual(record.taskTitleSnapshot, task.title)
        XCTAssertEqual(record.startedAt, active.startedAt)
        XCTAssertEqual(record.endedAt, scheduledEnd)
        XCTAssertEqual(record.focusedSeconds, 60)
        XCTAssertEqual(record.plannedSeconds, 60)
        XCTAssertEqual(record.completion, "natural")
        XCTAssertEqual(record.focusCyclePosition, 1)
        XCTAssertNil(try loadState().activeFocusSession)
        XCTAssertEqual(try loadState().pendingFocusRecords, [])
    }

    @MainActor
    func testEndingWhilePausedExcludesPauseAndStartsOneBreak() throws {
        let clock = FocusSessionTestClock()
        let (model, ticker, ledger) = try makeModel(autoStartBreak: true, clock: clock)
        model.startFocus()
        clock.advance(12)
        model.togglePause()
        clock.advance(240)
        model.endInterval()
        XCTAssertEqual(ledger.records.map(\.focusedSeconds), [12])
        XCTAssertEqual(ledger.records.first?.completion, "endedEarly")
        XCTAssertEqual(model.phase, .shortBreak)
        XCTAssertEqual(model.snapshot.completedFocusCount, 0)
        XCTAssertTrue(ticker.isRunning)
        XCTAssertNil(try loadState().activeFocusSession)
    }

    @MainActor
    func testEarlyEndRecordsActualFocusedTimeExcludingPause() throws {
        let clock = FocusSessionTestClock()
        let durations = IntervalDurations(
            focusMinutes: 2,
            shortBreakMinutes: 1,
            longBreakMinutes: 1
        )
        let (model, _, focusStore) = try makeModel(
            durations: durations,
            clock: clock
        )

        model.startFocus()
        let active = try XCTUnwrap(loadState().activeFocusSession)

        clock.advance(20)
        model.togglePause()
        clock.advance(30)
        model.togglePause()
        clock.advance(10)
        model.endInterval()

        XCTAssertEqual(focusStore.records.count, 1)
        let record = try XCTUnwrap(focusStore.records.first)
        XCTAssertEqual(record.sessionId, active.sessionId)
        XCTAssertEqual(record.endedAt, clock.date)
        XCTAssertEqual(record.focusedSeconds, 30)
        XCTAssertEqual(record.plannedSeconds, 120)
        XCTAssertEqual(record.completion, "endedEarly")
        XCTAssertEqual(record.focusCyclePosition, 1)
        XCTAssertNil(try loadState().activeFocusSession)
    }

    @MainActor
    func testNoTaskSessionRecordsNilTaskFields() throws {
        let clock = FocusSessionTestClock()
        let (model, ticker, focusStore) = try makeModel(clock: clock)

        model.startFocus()
        clock.advance(61)
        ticker.fire()

        let record = try XCTUnwrap(focusStore.records.first)
        XCTAssertNil(record.taskId)
        XCTAssertNil(record.taskTitleSnapshot)
    }

    @MainActor
    func testRelaunchRunningRestoresSameSessionAndFinalizesOnce() throws {
        let clock = FocusSessionTestClock()
        let task = try makeTask(title: "Restored running")
        let active = ActiveFocusSession(
            sessionId: UUID(),
            taskId: task.id,
            taskTitleSnapshot: task.title,
            startedAt: clock.date,
            plannedSeconds: 120
        )
        let timer = TimerState(
            phase: .focus,
            runState: .running,
            totalSeconds: 120,
            remainingSeconds: 120,
            endDate: clock.date.addingTimeInterval(120)
        )
        let (model, ticker, focusStore) = try makeModel(
            timer: timer,
            currentTask: task,
            activeFocusSession: active,
            clock: clock
        )

        model.activate()
        XCTAssertEqual(try loadState().activeFocusSession, active)

        clock.advance(121)
        ticker.fire()
        XCTAssertEqual(focusStore.records.count, 1)
        XCTAssertEqual(focusStore.records.first?.sessionId, active.sessionId)
        XCTAssertEqual(focusStore.records.first?.endedAt, active.startedAt.addingTimeInterval(120))

        model.activate()
        XCTAssertEqual(focusStore.records.count, 1)
        XCTAssertNil(try loadState().activeFocusSession)
    }

    @MainActor
    func testRelaunchCompletedFinalizesOnceOnActivateAtOldScheduledEnd() throws {
        let clock = FocusSessionTestClock()
        let active = ActiveFocusSession(
            sessionId: UUID(),
            taskId: nil,
            taskTitleSnapshot: nil,
            startedAt: clock.date.addingTimeInterval(-130),
            plannedSeconds: 120
        )
        let scheduledEnd = clock.date.addingTimeInterval(-10)
        let timer = TimerState(
            phase: .focus,
            runState: .running,
            totalSeconds: 120,
            remainingSeconds: 120,
            endDate: scheduledEnd
        )
        let (model, _, focusStore) = try makeModel(
            timer: timer,
            activeFocusSession: active,
            clock: clock
        )

        XCTAssertEqual(model.runState, .completed)
        XCTAssertEqual(focusStore.records, [])

        model.activate()
        XCTAssertEqual(focusStore.records.count, 1)
        let record = try XCTUnwrap(focusStore.records.first)
        XCTAssertEqual(record.sessionId, active.sessionId)
        XCTAssertEqual(record.endedAt, scheduledEnd)
        XCTAssertEqual(record.focusedSeconds, 120)
        XCTAssertEqual(record.completion, "natural")
        XCTAssertNil(try loadState().activeFocusSession)

        model.activate()
        XCTAssertEqual(focusStore.records.count, 1)
    }

    @MainActor
    func testAutoStartedBreakCreatesNoFocusSession() throws {
        let clock = FocusSessionTestClock()
        let (model, ticker, focusStore) = try makeModel(
            autoStartBreak: true,
            clock: clock
        )

        model.startFocus()
        clock.advance(61)
        ticker.fire()

        XCTAssertEqual(model.runState, .running)
        XCTAssertEqual(model.phase, .shortBreak)
        XCTAssertEqual(focusStore.records.count, 1)
        XCTAssertNil(try loadState().activeFocusSession)
    }

    @MainActor
    func testStartAnotherCreatesANewFocusSession() throws {
        let clock = FocusSessionTestClock()
        let (model, ticker, _) = try makeModel(clock: clock)

        model.startFocus()
        let firstSessionId = try XCTUnwrap(loadState().activeFocusSession).sessionId
        clock.advance(61)
        ticker.fire()
        XCTAssertNil(try loadState().activeFocusSession)

        model.startAnother()
        let second = try XCTUnwrap(loadState().activeFocusSession)
        XCTAssertNotEqual(second.sessionId, firstSessionId)
        XCTAssertEqual(model.phase, .focus)
        XCTAssertEqual(model.runState, .running)
    }

    @MainActor
    func testBreakEarlyEndWithAutoStartFocusCreatesSession() throws {
        let clock = FocusSessionTestClock()
        let (model, _, _) = try makeModel(
            autoStartFocus: true,
            clock: clock
        )

        model.selectIdlePhase(.shortBreak)
        model.startBreak(.shortBreak)
        XCTAssertNil(try loadState().activeFocusSession)

        clock.advance(10)
        model.endInterval()

        XCTAssertEqual(model.runState, .running)
        XCTAssertEqual(model.phase, .focus)
        let active = try XCTUnwrap(loadState().activeFocusSession)
        XCTAssertEqual(active.startedAt, clock.date)
        XCTAssertEqual(active.plannedSeconds, 60)
    }

    @MainActor
    func testBreakCompletionAutoStartFocusCreatesSession() throws {
        let clock = FocusSessionTestClock()
        let (model, ticker, focusStore) = try makeModel(
            autoStartFocus: true,
            clock: clock
        )

        model.selectIdlePhase(.shortBreak)
        model.startBreak(.shortBreak)
        clock.advance(61)
        ticker.fire()

        XCTAssertEqual(model.runState, .running)
        XCTAssertEqual(model.phase, .focus)
        XCTAssertEqual(focusStore.records, [])
        let active = try XCTUnwrap(loadState().activeFocusSession)
        XCTAssertEqual(active.startedAt, clock.date)
        XCTAssertEqual(active.plannedSeconds, 60)
    }

    @MainActor
    func testFailedAppendQueuesPendingRecordAndLaunchFlushesIt() throws {
        let clock = FocusSessionTestClock()
        let store = StateStore(directory: directory)
        let focusStore = FocusSessionRecordingStore()
        focusStore.shouldFailAppends = true
        let ticker = FocusSessionTestTicker()
        try store.save(
            PersistedState(
                durations: IntervalDurations(
                    focusMinutes: 1,
                    shortBreakMinutes: 1,
                    longBreakMinutes: 1
                ),
                chimeEnabled: false
            )
        )
        let model = TimerModel(
            store: store,
            focusSessionStore: focusStore,
            notifications: FocusSessionTestNotifications(),
            ticker: ticker,
            now: { clock.date }
        )

        model.startFocus()
        clock.advance(61)
        ticker.fire()

        XCTAssertEqual(model.runState, .completed)
        XCTAssertEqual(model.snapshot.remainingSeconds, 0)
        XCTAssertEqual(focusStore.records, [])
        let queuedState = try loadState()
        XCTAssertNil(queuedState.activeFocusSession)
        XCTAssertEqual(queuedState.pendingFocusRecords.count, 1)
        let queued = try XCTUnwrap(queuedState.pendingFocusRecords.first)
        XCTAssertEqual(queued.completion, "natural")

        focusStore.shouldFailAppends = false
        let relaunched = TimerModel(
            store: store,
            focusSessionStore: focusStore,
            notifications: FocusSessionTestNotifications(),
            ticker: FocusSessionTestTicker(),
            now: { clock.date }
        )
        relaunched.activate()

        XCTAssertEqual(focusStore.records, [queued])
        XCTAssertEqual(try loadState().pendingFocusRecords, [])
    }

    @MainActor
    func testSaveFlushesPendingRecordsWithoutRelaunch() throws {
        let clock = FocusSessionTestClock()
        let store = StateStore(directory: directory)
        let focusStore = FocusSessionRecordingStore()
        focusStore.shouldFailAppends = true
        let ticker = FocusSessionTestTicker()
        try store.save(
            PersistedState(
                durations: IntervalDurations(
                    focusMinutes: 1,
                    shortBreakMinutes: 1,
                    longBreakMinutes: 1
                ),
                chimeEnabled: false
            )
        )
        let model = TimerModel(
            store: store,
            focusSessionStore: focusStore,
            notifications: FocusSessionTestNotifications(),
            ticker: ticker,
            now: { clock.date }
        )

        model.startFocus()
        clock.advance(61)
        ticker.fire()

        XCTAssertEqual(model.runState, .completed)
        XCTAssertEqual(focusStore.records, [])
        let queued = try XCTUnwrap(loadState().pendingFocusRecords.first)

        focusStore.shouldFailAppends = false
        model.saveNow()

        XCTAssertEqual(focusStore.records, [queued])
        XCTAssertEqual(try loadState().pendingFocusRecords, [])
        XCTAssertEqual(model.runState, .completed)
    }

    @MainActor
    func testFailedLedgerReadLeavesQueuedRecordForTheNextSave() throws {
        let clock = FocusSessionTestClock()
        let store = StateStore(directory: directory)
        let focusStore = FocusSessionRecordingStore()
        focusStore.shouldFailAppends = true
        let ticker = FocusSessionTestTicker()
        try store.save(
            PersistedState(
                durations: IntervalDurations(
                    focusMinutes: 1,
                    shortBreakMinutes: 1,
                    longBreakMinutes: 1
                ),
                chimeEnabled: false
            )
        )
        let model = TimerModel(
            store: store,
            focusSessionStore: focusStore,
            notifications: FocusSessionTestNotifications(),
            ticker: ticker,
            now: { clock.date }
        )

        model.startFocus()
        clock.advance(61)
        ticker.fire()

        let queued = try XCTUnwrap(loadState().pendingFocusRecords.first)
        focusStore.shouldFailAppends = false
        focusStore.shouldFailLoads = true
        let attemptsBeforeFailedRead = focusStore.appendAttempts
        model.saveNow()

        XCTAssertEqual(focusStore.records, [])
        XCTAssertEqual(focusStore.appendAttempts, attemptsBeforeFailedRead)
        XCTAssertEqual(try loadState().pendingFocusRecords, [queued])

        focusStore.shouldFailLoads = false
        model.saveNow()

        XCTAssertEqual(focusStore.records, [queued])
        XCTAssertEqual(try loadState().pendingFocusRecords, [])
    }

    @MainActor
    func testDuplicateSessionAlreadyInLedgerIsNotAppendedAgain() throws {
        let clock = FocusSessionTestClock()
        let sessionId = UUID()
        let startedAt = clock.date
        let scheduledEnd = clock.date.addingTimeInterval(60)
        let active = ActiveFocusSession(
            sessionId: sessionId,
            taskId: nil,
            taskTitleSnapshot: nil,
            startedAt: startedAt,
            plannedSeconds: 60
        )
        let existingRecord = FocusSessionRecord(
            sessionId: sessionId,
            phase: "focus",
            taskId: nil,
            taskTitleSnapshot: nil,
            startedAt: startedAt,
            endedAt: scheduledEnd,
            focusedSeconds: 60,
            plannedSeconds: 60,
            completion: "natural",
            focusCyclePosition: 1
        )
        let timer = TimerState(
            phase: .focus,
            runState: .running,
            totalSeconds: 60,
            remainingSeconds: 60,
            endDate: scheduledEnd
        )
        let focusStore = FocusSessionRecordingStore()
        focusStore.records = [existingRecord]
        let ticker = FocusSessionTestTicker()
        let store = StateStore(directory: directory)
        try store.save(
            PersistedState(
                timer: timer,
                durations: IntervalDurations(
                    focusMinutes: 1,
                    shortBreakMinutes: 1,
                    longBreakMinutes: 1
                ),
                chimeEnabled: false,
                activeFocusSession: active
            )
        )

        let restored = TimerModel(
            store: store,
            focusSessionStore: focusStore,
            notifications: FocusSessionTestNotifications(),
            ticker: ticker,
            now: { clock.date }
        )
        restored.activate()
        clock.advance(61)
        ticker.fire()

        XCTAssertEqual(focusStore.records.count, 1)
        XCTAssertEqual(focusStore.appendAttempts, 0)
        XCTAssertNil(try loadState().activeFocusSession)
    }

    @MainActor
    private func makeModel(
        timer: TimerState = .initial,
        durations: IntervalDurations = IntervalDurations(
            focusMinutes: 1,
            shortBreakMinutes: 1,
            longBreakMinutes: 1
        ),
        currentTask: TaskIdentity? = nil,
        activeFocusSession: ActiveFocusSession? = nil,
        autoStartBreak: Bool = false,
        autoStartFocus: Bool = false,
        clock: FocusSessionTestClock
    ) throws -> (
        model: TimerModel,
        ticker: FocusSessionTestTicker,
        focusStore: FocusSessionRecordingStore
    ) {
        let store = StateStore(directory: directory)
        try store.save(
            PersistedState(
                timer: timer,
                durations: durations,
                chimeEnabled: false,
                autoStartBreak: autoStartBreak,
                autoStartFocus: autoStartFocus,
                currentTask: currentTask,
                activeFocusSession: activeFocusSession
            )
        )

        let ticker = FocusSessionTestTicker()
        let focusStore = FocusSessionRecordingStore()
        let model = TimerModel(
            store: store,
            focusSessionStore: focusStore,
            notifications: FocusSessionTestNotifications(),
            ticker: ticker,
            now: { clock.date }
        )
        return (model, ticker, focusStore)
    }

    @MainActor
    private func makeTask(title: String) throws -> TaskIdentity {
        try XCTUnwrap(TaskIdentity(title: title))
    }

    private func loadState() throws -> PersistedState {
        StateStore(directory: directory).load().state
    }
}
