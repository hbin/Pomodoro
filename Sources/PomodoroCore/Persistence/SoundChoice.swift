import Foundation

/// A user-selectable tick voice. `.none` means the tick is off; `.synthetic`
/// is the original synthesized tick.
public enum TickSound: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case none
    case synthetic
    case wood
    case pixabayClock
}

/// A user-selectable completion chime. `.none` means the chime is off;
/// `.synthetic` is the original two-note chime.
public enum ChimeSound: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case none
    case synthetic
    case wood
    case clockAlarm
}
