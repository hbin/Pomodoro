import Foundation
import PomodoroCore
import UserNotifications
import XCTest
@testable import Pomodoro

private let currentTaskReferenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private final class CurrentTaskTestClock: @unchecked Sendable {
    var date: Date

    init(_ date: Date = currentTaskReferenceDate) {
        self.date = date
    }

    func advance(_ seconds: TimeInterval) {
        date = date.addingTimeInterval(seconds)
    }
}

@MainActor
private final class CurrentTaskTestTicker: TickerScheduling {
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
private final class CurrentTaskTestNotifications: NotificationScheduling {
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

private final class CurrentTaskTestFocusStore: FocusSessionStoring {
    var records: [FocusSessionRecord] = []
    var shouldFailAppends = false
    private(set) var appendAttempts = 0

    func append(_ record: FocusSessionRecord) throws {
        appendAttempts += 1
        if shouldFailAppends {
            throw CurrentTaskTestError.appendFailed
        }
        guard !records.contains(where: { $0.sessionId == record.sessionId }) else {
            return
        }
        records.append(record)
    }

    func load() throws -> [FocusSessionRecord] {
        records
    }
}

private enum CurrentTaskTestError: Error {
    case appendFailed
}

final class TimerModelCurrentTaskTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "PomodoroCurrentTaskTests-\(UUID().uuidString)",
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
    func testLegacyStateLoadsEmptyTaskAndStartsEditable() throws {
        let clock = CurrentTaskTestClock()
        let (model, _, focusStore) = try makeModel(clock: clock)
        let state = try loadState()

        XCTAssertNil(model.currentTask)
        XCTAssertFalse(model.isEditingTask)
        XCTAssertEqual(model.taskDraft, "")
        XCTAssertEqual(model.currentTaskRowMode, .editable)
        XCTAssertNil(state.currentTask)
        XCTAssertNil(state.activeFocusSession)
        XCTAssertEqual(state.pendingFocusRecords, [])
        XCTAssertEqual(focusStore.records, [])
    }

    @MainActor
    func testRowModeMatrixFollowsFocusAndBreakStates() throws {
        let clock = CurrentTaskTestClock()
        let (model, ticker, _) = try makeModel(clock: clock)

        XCTAssertEqual(model.currentTaskRowMode, .editable)

        model.selectIdlePhase(.shortBreak)
        XCTAssertEqual(model.currentTaskRowMode, .hidden)

        model.startBreak(.shortBreak)
        XCTAssertEqual(model.currentTaskRowMode, .hidden)

        model.togglePause()
        XCTAssertEqual(model.currentTaskRowMode, .hidden)

        model.togglePause()
        clock.advance(61)
        ticker.fire()
        XCTAssertEqual(model.runState, .completed)
        XCTAssertEqual(model.currentTaskRowMode, .editable)

        model.startAnother()
        XCTAssertEqual(model.phase, .focus)
        XCTAssertEqual(model.currentTaskRowMode, .readOnly)

        model.togglePause()
        XCTAssertEqual(model.currentTaskRowMode, .readOnly)

        model.togglePause()
        clock.advance(61)
        ticker.fire()
        XCTAssertEqual(model.runState, .completed)
        XCTAssertEqual(model.phase, .focus)
        XCTAssertEqual(model.currentTaskRowMode, .readOnly)
    }

    @MainActor
    func testEditRenameAndClearedDraftPreserveTaskIdentity() throws {
        let clock = CurrentTaskTestClock()
        let (model, _, _) = try makeModel(clock: clock)

        model.beginTaskEdit()
        XCTAssertTrue(model.isEditingTask)
        XCTAssertEqual(model.taskDraft, "")

        model.updateTaskDraft("  Draft   the\nproposal  ")
        model.commitTaskEdit()
        let original = try XCTUnwrap(model.currentTask)

        XCTAssertEqual(original.title, "Draft the proposal")
        XCTAssertEqual(model.taskDraft, original.title)
        XCTAssertFalse(model.isEditingTask)

        model.beginTaskEdit()
        model.updateTaskDraft("Temporary")
        model.updateTaskDraft("")
        XCTAssertEqual(model.taskDraft, "")
        XCTAssertTrue(model.isEditingTask)
        XCTAssertEqual(model.currentTask, original)

        model.updateTaskDraft("Renamed proposal")
        model.commitTaskEdit()

        XCTAssertEqual(model.currentTask?.id, original.id)
        XCTAssertEqual(model.currentTask?.title, "Renamed proposal")
        XCTAssertEqual(try loadState().currentTask, model.currentTask)
    }

    @MainActor
    func testEmptyAndWhitespaceCommitsClearTaskWithoutChangingDraftIdentityRules() throws {
        let taskId = UUID()
        let task = try XCTUnwrap(TaskIdentity(id: taskId, title: "Original"))
        let clock = CurrentTaskTestClock()
        let (model, _, _) = try makeModel(currentTask: task, clock: clock)

        model.beginTaskEdit()
        model.updateTaskDraft("")
        model.commitTaskEdit()
        XCTAssertNil(model.currentTask)
        XCTAssertEqual(model.taskDraft, "")
        XCTAssertNil(try loadState().currentTask)

        model.beginTaskEdit()
        model.updateTaskDraft(" \n\t ")
        model.commitTaskEdit()
        XCTAssertNil(model.currentTask)

        model.beginTaskEdit()
        model.updateTaskDraft("Fresh task")
        model.commitTaskEdit()

        XCTAssertEqual(model.currentTask?.title, "Fresh task")
        XCTAssertNotEqual(model.currentTask?.id, taskId)
    }

    @MainActor
    func testExplicitEmptyReturnClearsStoredTask() throws {
        let task = try XCTUnwrap(TaskIdentity(title: "Task to clear"))
        let clock = CurrentTaskTestClock()
        let (model, _, _) = try makeModel(currentTask: task, clock: clock)

        model.beginTaskEdit()
        model.updateTaskDraft("   ")
        model.commitTaskEdit()

        XCTAssertFalse(model.isEditingTask)
        XCTAssertNil(model.currentTask)
        XCTAssertNil(try loadState().currentTask)
        XCTAssertEqual(model.taskDraft, "")
    }

    @MainActor
    func testImplicitEmptyCommitPreservesStoredTask() throws {
        let task = try XCTUnwrap(TaskIdentity(title: "Persisted task"))
        let clock = CurrentTaskTestClock()
        let (model, _, _) = try makeModel(currentTask: task, clock: clock)

        model.beginTaskEdit()
        model.updateTaskDraft("")
        model.commitTaskEditIfNeeded()

        XCTAssertFalse(model.isEditingTask)
        XCTAssertEqual(model.currentTask, task)
        XCTAssertEqual(model.taskDraft, task.title)
        XCTAssertEqual(try loadState().currentTask, task)

        model.beginTaskEdit()
        model.updateTaskDraft(" \n\t ")
        model.commitTaskEditIfNeeded()

        XCTAssertFalse(model.isEditingTask)
        XCTAssertEqual(model.currentTask, task)
        XCTAssertEqual(try loadState().currentTask, task)
    }

    @MainActor
    func testImplicitNonEmptyCommitSavesDraft() throws {
        let clock = CurrentTaskTestClock()
        let (model, _, _) = try makeModel(clock: clock)

        model.beginTaskEdit()
        model.updateTaskDraft("  Saved by click-away  ")
        model.commitTaskEditIfNeeded()

        XCTAssertFalse(model.isEditingTask)
        XCTAssertEqual(model.currentTask?.title, "Saved by click-away")
        XCTAssertEqual(try loadState().currentTask?.title, "Saved by click-away")
    }

    /// The field's blur handler is wired to `commitTaskEditIfNeeded`, so losing
    /// focus with an empty draft must behave like click-away, not like Return.
    @MainActor
    func testBlurEquivalentEmptyDraftPreservesStoredTask() throws {
        let task = try XCTUnwrap(TaskIdentity(title: "Survives blur"))
        let clock = CurrentTaskTestClock()
        let (model, _, _) = try makeModel(currentTask: task, clock: clock)

        model.beginTaskEdit()
        model.updateTaskDraft("   ")
        model.commitTaskEditIfNeeded()

        XCTAssertFalse(model.isEditingTask)
        XCTAssertEqual(model.currentTask, task)
        XCTAssertEqual(model.taskDraft, task.title)
        XCTAssertEqual(try loadState().currentTask, task)
    }

    @MainActor
    func testReturnWithUnchangedTextKeepsTaskIdentity() throws {
        let task = try XCTUnwrap(TaskIdentity(title: "Unchanged task"))
        let clock = CurrentTaskTestClock()
        let (model, _, _) = try makeModel(currentTask: task, clock: clock)

        model.beginTaskEdit()
        model.commitTaskEdit()

        XCTAssertEqual(model.currentTask, task)
        XCTAssertEqual(try loadState().currentTask, task)
    }

    @MainActor
    func testCancelRestoresPreviousTaskWithoutSavingDraft() throws {
        let task = try XCTUnwrap(TaskIdentity(title: "Persisted task"))
        let clock = CurrentTaskTestClock()
        let (model, _, _) = try makeModel(currentTask: task, clock: clock)

        model.beginTaskEdit()
        model.updateTaskDraft("Unsaved rename")
        XCTAssertTrue(model.cancelTaskEditIfNeeded())

        XCTAssertFalse(model.isEditingTask)
        XCTAssertEqual(model.taskDraft, task.title)
        XCTAssertEqual(model.currentTask, task)
        XCTAssertEqual(try loadState().currentTask, task)
        XCTAssertFalse(model.cancelTaskEditIfNeeded())
    }

    @MainActor
    func testBreakOfferEditsAffectOnlyTheNextFocusSnapshot() throws {
        let clock = CurrentTaskTestClock()
        let (model, ticker, ledger) = try makeModel(currentTask: TaskIdentity(title: "First"), clock: clock)
        model.startFocus()
        clock.advance(60)
        ticker.fire()
        model.beginTaskEdit()
        XCTAssertFalse(model.isEditingTask)
        model.performPrimaryAction()
        clock.advance(60)
        ticker.fire()
        model.beginTaskEdit()
        model.updateTaskDraft("Next")
        model.performPrimaryAction()
        XCTAssertFalse(model.isEditingTask)
        XCTAssertEqual(try loadState().activeFocusSession?.taskTitleSnapshot, "Next")
        XCTAssertEqual(ledger.records.map(\.taskTitleSnapshot), ["First"])
    }

    @MainActor
    func testLeavingLongBreakOfferKeepsEmptyDraftImplicitAndSavesRename() throws {
        let clock = CurrentTaskTestClock()
        let (model, ticker, _) = try makeModel(currentTask: TaskIdentity(title: "Original"), clock: clock)
        model.startBreak(.longBreak)
        clock.advance(60)
        ticker.fire()
        model.beginTaskEdit()
        model.updateTaskDraft("")
        model.openSettings()
        XCTAssertEqual(model.currentTask?.title, "Original")
        model.closeSettings()
        model.beginTaskEdit()
        model.updateTaskDraft("Later")
        model.doneForNow()
        XCTAssertFalse(model.isEditingTask)
        XCTAssertEqual(try loadState().currentTask?.title, "Later")
        XCTAssertNil(try loadState().activeFocusSession)
    }

    @MainActor
    func testEditingIsRejectedDuringBreakIdleRunningFocusAndSettings() throws {
        let clock = CurrentTaskTestClock()
        let (model, _, _) = try makeModel(clock: clock)

        model.selectIdlePhase(.longBreak)
        model.beginTaskEdit()
        XCTAssertFalse(model.isEditingTask)

        model.selectIdlePhase(.focus)
        model.startFocus()
        model.beginTaskEdit()
        XCTAssertFalse(model.isEditingTask)

        model.endInterval()
        model.selectIdlePhase(.focus)
        model.openSettings()
        model.beginTaskEdit()
        XCTAssertFalse(model.isEditingTask)
        XCTAssertEqual(model.currentTaskRowMode, .editable)
    }

    @MainActor
    func testOpenSettingsCommitsTheDraftBeforeLeavingEditableState() throws {
        let clock = CurrentTaskTestClock()
        let (model, _, _) = try makeModel(clock: clock)

        model.beginTaskEdit()
        model.updateTaskDraft("Commit before settings")
        model.openSettings()

        XCTAssertFalse(model.isEditingTask)
        XCTAssertEqual(model.currentTask?.title, "Commit before settings")
        XCTAssertEqual(try loadState().currentTask?.title, "Commit before settings")
    }

    @MainActor
    func testStartingFocusCommitsDraftBeforeCreatingSession() throws {
        let clock = CurrentTaskTestClock()
        let (model, _, _) = try makeModel(clock: clock)

        model.beginTaskEdit()
        model.updateTaskDraft("Committed by start")
        model.startFocus()

        XCTAssertFalse(model.isEditingTask)
        XCTAssertEqual(model.currentTask?.title, "Committed by start")
        let active = try XCTUnwrap(loadState().activeFocusSession)
        XCTAssertEqual(active.taskId, model.currentTask?.id)
        XCTAssertEqual(active.taskTitleSnapshot, "Committed by start")
    }

    @MainActor
    func testRecentTasksRestoreRecordedIdentityAndNewTaskGetsItsOwnID() throws {
        let clock = CurrentTaskTestClock()
        let writing = try XCTUnwrap(TaskIdentity(title: "Writing"))
        let (model, _, focusStore) = try makeModel(currentTask: writing, clock: clock)
        let reviewID = UUID()
        let otherReviewID = UUID()
        func record(_ id: UUID?, _ title: String?, at offset: TimeInterval) -> FocusSessionRecord {
            FocusSessionRecord(
                sessionId: UUID(), phase: "focus", taskId: id, taskTitleSnapshot: title,
                startedAt: clock.date, endedAt: clock.date.addingTimeInterval(offset),
                focusedSeconds: 60, plannedSeconds: 60, completion: "natural", focusCyclePosition: 1
            )
        }
        focusStore.records = [
            record(reviewID, "Old title", at: 60),
            record(reviewID, "Review", at: 180),
            record(otherReviewID, "Review", at: 120),
            record(writing.id, writing.title, at: 240),
            record(nil, nil, at: 300)
        ]

        model.beginTaskEdit()
        XCTAssertEqual(model.recentTasks.map(\.id), [reviewID, otherReviewID])
        XCTAssertEqual(model.recentTasks.map(\.title), ["Review", "Review"])
        model.updateTaskDraft("Uncommitted rename")
        model.selectRecentTask(reviewID)
        XCTAssertEqual(try loadState().currentTask, TaskIdentity(id: reviewID, title: "Review"))

        model.beginTaskEdit()
        model.beginNewTask()
        model.commitTaskEdit()
        XCTAssertEqual(model.currentTask?.id, reviewID)
        model.beginTaskEdit()
        model.beginNewTask()
        model.updateTaskDraft("Review")
        model.commitTaskEdit()
        let newTask = try XCTUnwrap(model.currentTask)
        XCTAssertEqual(newTask.title, "Review")
        XCTAssertNotEqual(newTask.id, reviewID)
        XCTAssertNotEqual(newTask.id, otherReviewID)

        model.beginTaskEdit()
        model.selectRecentTask(writing.id)
        model.startFocus()
        XCTAssertEqual(try loadState().activeFocusSession?.taskId, writing.id)
    }

    @MainActor
    func testCurrentTaskPersistsAcrossModelRelaunch() throws {
        let clock = CurrentTaskTestClock()
        let store = StateStore(directory: directory)
        let first = try makeModel(store: store, clock: clock).model

        first.beginTaskEdit()
        first.updateTaskDraft("Persistent current task")
        first.commitTaskEdit()

        let relaunched = TimerModel(
            store: store,
            focusSessionStore: CurrentTaskTestFocusStore(),
            notifications: CurrentTaskTestNotifications(),
            ticker: CurrentTaskTestTicker(),
            now: { clock.date }
        )

        XCTAssertEqual(relaunched.currentTask?.title, "Persistent current task")
        XCTAssertEqual(relaunched.taskDraft, "Persistent current task")
        XCTAssertFalse(relaunched.isEditingTask)
        XCTAssertEqual(relaunched.currentTaskRowMode, .editable)
    }

    @MainActor
    private func makeModel(
        store: StateStore? = nil,
        timer: TimerState = .initial,
        durations: IntervalDurations = IntervalDurations(
            focusMinutes: 1,
            shortBreakMinutes: 1,
            longBreakMinutes: 1
        ),
        currentTask: TaskIdentity? = nil,
        clock: CurrentTaskTestClock
    ) throws -> (
        model: TimerModel,
        ticker: CurrentTaskTestTicker,
        focusStore: CurrentTaskTestFocusStore
    ) {
        let store = store ?? StateStore(directory: directory)
        let persisted = PersistedState(
            timer: timer,
            durations: durations,
            chimeEnabled: false,
            currentTask: currentTask
        )
        try store.save(persisted)

        let ticker = CurrentTaskTestTicker()
        let focusStore = CurrentTaskTestFocusStore()
        let model = TimerModel(
            store: store,
            focusSessionStore: focusStore,
            notifications: CurrentTaskTestNotifications(),
            ticker: ticker,
            now: { clock.date }
        )
        return (model, ticker, focusStore)
    }

    private func loadState() throws -> PersistedState {
        StateStore(directory: directory).load().state
    }
}
