import Foundation

public struct TaskIdentity: Codable, Sendable, Equatable, Hashable {
    public let id: UUID
    public let title: String

    public init?(id: UUID = UUID(), title: String) {
        guard let normalizedTitle = Self.normalizedTitle(title) else { return nil }
        self.id = id
        self.title = normalizedTitle
    }

    public static func normalizedTitle(_ raw: String) -> String? {
        let collapsed = raw
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }

        let truncated = String(collapsed.prefix(60))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return truncated.isEmpty ? nil : truncated
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        let rawTitle = try container.decode(String.self, forKey: .title)
        guard let normalizedTitle = Self.normalizedTitle(rawTitle) else {
            throw DecodingError.dataCorruptedError(
                forKey: .title,
                in: container,
                debugDescription: "Task title cannot be empty after normalization."
            )
        }
        title = normalizedTitle
    }
}
