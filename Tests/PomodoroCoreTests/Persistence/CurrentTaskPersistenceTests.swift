import XCTest
@testable import PomodoroCore

final class CurrentTaskPersistenceTests: XCTestCase {
    private var directory: URL!
    private let timestamp = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CurrentTaskPersistenceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testLegacyStateWithoutCurrentTaskFieldsDecodesDefaults() throws {
        let store = StateStore(directory: directory)
        let json = #"{"timer":{"selectedFocusMinutes":40}}"#
        try Data(json.utf8).write(to: store.stateURL)

        let result = store.load()

        XCTAssertNil(result.recoveryIssue)
        XCTAssertEqual(result.state.timer.selectedFocusMinutes, 40)
        XCTAssertNil(result.state.currentTask)
        XCTAssertNil(result.state.activeFocusSession)
        XCTAssertEqual(result.state.pendingFocusRecords, [])
    }

    func testRoundTripPreservesCurrentTaskActiveSessionAndPendingRecords() throws {
        let store = StateStore(directory: directory)
        let taskId = UUID()
        let task = try XCTUnwrap(
            TaskIdentity(id: taskId, title: "  Write   the\nproposal  ")
        )
        let activeSession = ActiveFocusSession(
            sessionId: UUID(),
            taskId: taskId,
            taskTitleSnapshot: task.title,
            startedAt: timestamp,
            plannedSeconds: 1_500
        )
        let pendingRecord = FocusSessionRecord(
            sessionId: UUID(),
            phase: "focus",
            taskId: taskId,
            taskTitleSnapshot: task.title,
            startedAt: timestamp.addingTimeInterval(-1_500),
            endedAt: timestamp,
            focusedSeconds: 1_500,
            plannedSeconds: 1_500,
            completion: "natural",
            focusCyclePosition: 2
        )
        let state = PersistedState(
            currentTask: task,
            activeFocusSession: activeSession,
            pendingFocusRecords: [pendingRecord]
        )

        try store.save(state)
        let result = store.load()

        XCTAssertNil(result.recoveryIssue)
        XCTAssertEqual(result.state.currentTask, task)
        XCTAssertEqual(result.state.activeFocusSession, activeSession)
        XCTAssertEqual(result.state.pendingFocusRecords, [pendingRecord])
    }

    func testTaskTitleNormalizationTrimsAndCollapsesWhitespace() {
        XCTAssertEqual(
            TaskIdentity.normalizedTitle("  Plan\tlaunch\n tomorrow  "),
            "Plan launch tomorrow"
        )
        XCTAssertEqual(
            TaskIdentity.normalizedTitle("Alpha \n\t  Beta"),
            "Alpha Beta"
        )
        XCTAssertNil(TaskIdentity.normalizedTitle(" \n\t "))
        XCTAssertNil(TaskIdentity.normalizedTitle(""))
    }

    func testTaskTitleLimitUsesExtendedGraphemeClusters() throws {
        let family = "👨‍👩‍👧‍👦"
        let rawTitle = String(repeating: family, count: 61)
        let normalized = try XCTUnwrap(TaskIdentity.normalizedTitle(rawTitle))

        XCTAssertEqual(normalized.count, 60)
        XCTAssertEqual(normalized, String(repeating: family, count: 60))
    }

    func testTaskTitleIsTrimmedAgainAfterTruncation() throws {
        let prefix = String(repeating: "a", count: 59)
        let normalized = try XCTUnwrap(TaskIdentity.normalizedTitle(prefix + " b"))

        XCTAssertEqual(normalized, prefix)
    }

    func testTaskIdentityKeepsIdAcrossRenameAndCodableRoundTrip() throws {
        let id = UUID()
        let original = try XCTUnwrap(TaskIdentity(id: id, title: "Original"))
        let renamed = try XCTUnwrap(TaskIdentity(id: id, title: "  Renamed   task "))

        XCTAssertEqual(original.id, renamed.id)
        XCTAssertNotEqual(original.title, renamed.title)

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(TaskIdentity.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testTaskIdentityDecoderNormalizesTitleAndRejectsEmptyTitle() throws {
        let id = UUID()
        let json = """
        {"id":"\(id.uuidString)","title":"  Redesigned\\n  onboarding  "}
        """
        let decoded = try JSONDecoder().decode(TaskIdentity.self, from: Data(json.utf8))

        XCTAssertEqual(decoded.id, id)
        XCTAssertEqual(decoded.title, "Redesigned onboarding")

        let emptyJSON = """
        {"id":"\(id.uuidString)","title":" \\n\\t "}
        """
        XCTAssertThrowsError(
            try JSONDecoder().decode(TaskIdentity.self, from: Data(emptyJSON.utf8))
        )
    }

    func testInvalidNewStateFieldsAreDroppedWhileValidPendingRecordsSurvive() throws {
        let timestamp = Date(timeIntervalSince1970: 1_800_000_000)
        let validRecord = FocusSessionRecord(
            sessionId: UUID(),
            phase: "focus",
            taskId: nil,
            taskTitleSnapshot: nil,
            startedAt: timestamp.addingTimeInterval(-1_500),
            endedAt: timestamp,
            focusedSeconds: 1_500,
            plannedSeconds: 1_500,
            completion: "natural",
            focusCyclePosition: 3
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let validRecordObject = try JSONSerialization.jsonObject(
            with: encoder.encode(validRecord)
        )
        let stateObject: [String: Any] = [
            "currentTask": [
                "id": UUID().uuidString,
                "title": " \n\t "
            ],
            "activeFocusSession": [
                "sessionId": UUID().uuidString,
                "plannedSeconds": 1_500
            ],
            "pendingFocusRecords": [
                validRecordObject,
                ["sessionId": "not-a-uuid"]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: stateObject)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let state = try decoder.decode(PersistedState.self, from: data)

        XCTAssertNil(state.currentTask)
        XCTAssertNil(state.activeFocusSession)
        XCTAssertEqual(state.pendingFocusRecords, [validRecord])
    }
}
