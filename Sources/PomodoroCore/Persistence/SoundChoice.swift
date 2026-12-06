import Foundation

/// A user-selectable tick voice. `.synthetic` is the original synthesized
/// tick and stays the default for new installs and old state files.
public enum TickSound: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case synthetic
    case wood
    case pixabayClock
}

/// A user-selectable completion chime. `.synthetic` is the original two-note
/// chime and stays the default for new installs and old state files.
public enum ChimeSound: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case synthetic
    case wood
    case clockAlarm
}
