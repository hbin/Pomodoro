import Foundation

public struct ActiveFocusSession: Codable, Sendable, Equatable {
    public let sessionId: UUID
    public let taskId: UUID?
    public let taskTitleSnapshot: String?
    public let startedAt: Date
    public let plannedSeconds: Int

    public init(
        sessionId: UUID,
        taskId: UUID?,
        taskTitleSnapshot: String?,
        startedAt: Date,
        plannedSeconds: Int
    ) {
        self.sessionId = sessionId
        self.taskId = taskId
        self.taskTitleSnapshot = taskTitleSnapshot
        self.startedAt = startedAt
        self.plannedSeconds = plannedSeconds
    }
}

public struct FocusSessionRecord: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let sessionId: UUID
    public let phase: String
    public let taskId: UUID?
    public let taskTitleSnapshot: String?
    public let startedAt: Date
    public let endedAt: Date
    public let focusedSeconds: Int
    public let plannedSeconds: Int
    public let completion: String
    public let focusCyclePosition: Int

    public init(
        schemaVersion: Int = 1,
        sessionId: UUID,
        phase: String,
        taskId: UUID?,
        taskTitleSnapshot: String?,
        startedAt: Date,
        endedAt: Date,
        focusedSeconds: Int,
        plannedSeconds: Int,
        completion: String,
        focusCyclePosition: Int
    ) {
        self.schemaVersion = schemaVersion
        self.sessionId = sessionId
        self.phase = phase
        self.taskId = taskId
        self.taskTitleSnapshot = taskTitleSnapshot
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.focusedSeconds = focusedSeconds
        self.plannedSeconds = plannedSeconds
        self.completion = completion
        self.focusCyclePosition = min(max(focusCyclePosition, 1), TimerEngine.allowedLongBreakIntervals.upperBound)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case sessionId
        case phase
        case taskId
        case taskTitleSnapshot
        case startedAt
        case endedAt
        case focusedSeconds
        case plannedSeconds
        case completion
        case focusCyclePosition
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            schemaVersion: try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1,
            sessionId: try container.decode(UUID.self, forKey: .sessionId),
            phase: try container.decodeIfPresent(String.self, forKey: .phase) ?? "focus",
            taskId: try container.decodeIfPresent(UUID.self, forKey: .taskId),
            taskTitleSnapshot: try container.decodeIfPresent(String.self, forKey: .taskTitleSnapshot),
            startedAt: try container.decode(Date.self, forKey: .startedAt),
            endedAt: try container.decode(Date.self, forKey: .endedAt),
            focusedSeconds: try container.decode(Int.self, forKey: .focusedSeconds),
            plannedSeconds: try container.decode(Int.self, forKey: .plannedSeconds),
            completion: try container.decode(String.self, forKey: .completion),
            focusCyclePosition: try container.decode(Int.self, forKey: .focusCyclePosition)
        )
    }
}

public protocol FocusSessionStoring {
    func append(_ record: FocusSessionRecord) throws
    func load() throws -> [FocusSessionRecord]
}

public extension FocusSessionStoring {
    func flush(_ records: [FocusSessionRecord]) -> [FocusSessionRecord] {
        for index in records.indices {
            do {
                try append(records[index])
            } catch {
                return Array(records[index...])
            }
        }
        return []
    }
}

public struct FocusSessionStore: FocusSessionStoring, Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public var ledgerURL: URL {
        directory.appendingPathComponent("focus-sessions.jsonl", isDirectory: false)
    }

    public func append(_ record: FocusSessionRecord) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        if !fileManager.fileExists(atPath: ledgerURL.path) {
            guard fileManager.createFile(atPath: ledgerURL.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = []
        var data = try encoder.encode(record)
        data.append(0x0A)

        let handle = try FileHandle(forWritingTo: ledgerURL)
        do {
            let endOffset = try handle.seekToEnd()
            if endOffset > 0 {
                let readHandle = try FileHandle(forReadingFrom: ledgerURL)
                do {
                    try readHandle.seek(toOffset: endOffset - 1)
                    if try readHandle.read(upToCount: 1) != Data([0x0A]) {
                        data.insert(0x0A, at: data.startIndex)
                    }
                    try readHandle.close()
                } catch {
                    try? readHandle.close()
                    throw error
                }
            }
            try handle.write(contentsOf: data)
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
    }

    public func load() throws -> [FocusSessionRecord] {
        guard FileManager.default.fileExists(atPath: ledgerURL.path) else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try Data(contentsOf: ledgerURL)
        var seenSessionIds = Set<UUID>()
        var records: [FocusSessionRecord] = []

        for line in data.split(separator: 0x0A, omittingEmptySubsequences: false) {
            let lineString = String(decoding: line, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !lineString.isEmpty,
                  let record = try? decoder.decode(
                      FocusSessionRecord.self,
                      from: Data(lineString.utf8)
                  ),
                  seenSessionIds.insert(record.sessionId).inserted
            else {
                continue
            }
            records.append(record)
        }
        return records
    }
}
