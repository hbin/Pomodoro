import XCTest
@testable import PomodoroCore

final class FocusSessionStoreTests: XCTestCase {
    private var directory: URL!
    private let timestamp = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FocusSessionStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testMissingLedgerLoadsEmpty() throws {
        let store = FocusSessionStore(directory: directory.appendingPathComponent("missing"))

        XCTAssertEqual(try store.load(), [])
    }

    func testAppendCreatesDirectoryAndWritesOneCompactLinePerRecord() throws {
        let store = FocusSessionStore(
            directory: directory.appendingPathComponent("nested/ledger", isDirectory: true)
        )
        let records = [
            makeRecord(completion: "natural", focusCyclePosition: 1),
            makeRecord(completion: "endedEarly", focusCyclePosition: 2)
        ]

        for record in records {
            try store.append(record)
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: store.ledgerURL.path))
        let data = try Data(contentsOf: store.ledgerURL)
        let lines = String(decoding: data, as: UTF8.self)
            .split(separator: "\n", omittingEmptySubsequences: false)

        XCTAssertEqual(lines.count, records.count + 1)
        XCTAssertEqual(lines.last, "")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for (line, record) in zip(lines.prefix(records.count), records) {
            XCTAssertFalse(line.isEmpty)
            XCTAssertFalse(line.hasPrefix(" "))
            XCTAssertFalse(line.hasSuffix(" "))
            XCTAssertEqual(
                try decoder.decode(FocusSessionRecord.self, from: Data(line.utf8)),
                record
            )
        }
        XCTAssertEqual(try store.load(), records)
    }

    func testTenthRoundSurvivesLedgerRoundTrip() throws {
        let store = FocusSessionStore(directory: directory)
        try store.append(makeRecord(focusCyclePosition: 10))
        XCTAssertEqual(try store.load().first?.focusCyclePosition, 10)
    }

    func testAppendedDatesAreISO8601Strings() throws {
        let store = FocusSessionStore(directory: directory)
        let record = makeRecord()
        try store.append(record)

        let data = try Data(contentsOf: store.ledgerURL)
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let startedAt = try XCTUnwrap(object["startedAt"] as? String)
        let endedAt = try XCTUnwrap(object["endedAt"] as? String)
        let formatter = ISO8601DateFormatter()

        XCTAssertEqual(formatter.date(from: startedAt), record.startedAt)
        XCTAssertEqual(formatter.date(from: endedAt), record.endedAt)
    }

    func testAppendDoesNotRewriteExistingBytes() throws {
        let store = FocusSessionStore(directory: directory)
        let first = makeRecord()
        let second = makeRecord()

        try store.append(first)
        let firstData = try Data(contentsOf: store.ledgerURL)
        try store.append(second)
        let combinedData = try Data(contentsOf: store.ledgerURL)

        XCTAssertTrue(combinedData.starts(with: firstData))
        XCTAssertGreaterThan(combinedData.count, firstData.count)
        XCTAssertEqual(try store.load(), [first, second])
    }

    func testAppendSeparatesTruncatedTailWithOneNewlineAndPreservesFragment() throws {
        let store = FocusSessionStore(directory: directory)
        let fragment = Data(#"{"sessionId":"truncated""#.utf8)
        let record = makeRecord()
        try fragment.write(to: store.ledgerURL)

        try store.append(record)

        let combinedData = try Data(contentsOf: store.ledgerURL)
        let separator = Data([0x0A])
        XCTAssertTrue(combinedData.starts(with: fragment + separator))

        let appendedLine = combinedData.dropFirst(fragment.count + separator.count)
        XCTAssertEqual(try XCTUnwrap(appendedLine.last), 0x0A)
        XCTAssertFalse(appendedLine.dropLast().contains(0x0A))

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decodedRecord = try decoder.decode(
            FocusSessionRecord.self,
            from: Data(appendedLine.dropLast())
        )
        XCTAssertEqual(decodedRecord, record)
        XCTAssertEqual(try store.load(), [record])
    }

    func testLoadDeduplicatesBySessionIdPreservingFirstValidOccurrence() throws {
        let store = FocusSessionStore(directory: directory)
        let sessionId = UUID()
        let first = makeRecord(sessionId: sessionId, completion: "natural")
        let duplicate = makeRecord(sessionId: sessionId, completion: "endedEarly")
        try store.append(first)
        try store.append(duplicate)

        XCTAssertEqual(try store.load(), [first])
    }

    func testLoadSkipsEmptyAndMalformedLines() throws {
        let store = FocusSessionStore(directory: directory)
        let first = makeRecord()
        let second = makeRecord()
        let content = """

          \r
        not json
        \(try encodedJSON(first))
        {"sessionId":"not-a-uuid"}
        \(try encodedJSON(second))

        """
        try Data(content.utf8).write(to: store.ledgerURL)

        XCTAssertEqual(try store.load(), [first, second])
    }

    func testRecordDecoderDefaultsSchemaAndPhaseAndClampsCyclePosition() throws {
        let json = """
        {
          "sessionId": "\(UUID().uuidString)",
          "taskId": null,
          "taskTitleSnapshot": null,
          "startedAt": "2027-01-15T08:00:00Z",
          "endedAt": "2027-01-15T08:25:00Z",
          "focusedSeconds": 1500,
          "plannedSeconds": 1500,
          "completion": "natural",
          "focusCyclePosition": 99
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let record = try decoder.decode(FocusSessionRecord.self, from: Data(json.utf8))

        XCTAssertEqual(record.schemaVersion, 1)
        XCTAssertEqual(record.phase, "focus")
        XCTAssertEqual(record.focusCyclePosition, 10)
    }

    func testRecordDecoderRequiresFieldsWithoutDefaults() throws {
        let json = """
        {
          "schemaVersion": 1,
          "sessionId": "\(UUID().uuidString)",
          "phase": "focus",
          "endedAt": "2027-01-15T08:25:00Z",
          "focusedSeconds": 1500,
          "plannedSeconds": 1500,
          "completion": "natural",
          "focusCyclePosition": 1
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        XCTAssertThrowsError(
            try decoder.decode(FocusSessionRecord.self, from: Data(json.utf8))
        )
    }

    func testFlushStopsAtFirstFailureAndCanResumeRemainingRecords() throws {
        let store = FailingFocusSessionStore()
        let records = [makeRecord(), makeRecord(), makeRecord()]
        store.failingSessionId = records[1].sessionId

        let remaining = store.flush(records)

        XCTAssertEqual(remaining, Array(records[1...]))
        XCTAssertEqual(store.appended, [records[0]])

        store.failingSessionId = nil
        XCTAssertEqual(store.flush(remaining), [])
        XCTAssertEqual(store.appended, records)
    }

    private func makeRecord(
        sessionId: UUID = UUID(),
        completion: String = "natural",
        focusCyclePosition: Int = 1
    ) -> FocusSessionRecord {
        FocusSessionRecord(
            sessionId: sessionId,
            phase: "focus",
            taskId: UUID(),
            taskTitleSnapshot: "Draft proposal",
            startedAt: timestamp.addingTimeInterval(-1_500),
            endedAt: timestamp,
            focusedSeconds: completion == "natural" ? 1_500 : 900,
            plannedSeconds: 1_500,
            completion: completion,
            focusCyclePosition: focusCyclePosition
        )
    }

    private func encodedJSON(_ record: FocusSessionRecord) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try XCTUnwrap(String(data: encoder.encode(record), encoding: .utf8))
    }
}

private final class FailingFocusSessionStore: FocusSessionStoring {
    var appended: [FocusSessionRecord] = []
    var failingSessionId: UUID?

    func append(_ record: FocusSessionRecord) throws {
        if record.sessionId == failingSessionId {
            throw TestError.appendFailed
        }
        appended.append(record)
    }

    func load() throws -> [FocusSessionRecord] {
        appended
    }

    private enum TestError: Error {
        case appendFailed
    }
}
