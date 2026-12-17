import Foundation

public struct TimerState: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public var version: Int
    /// The focus length captured when the current or last focus started.
    /// New intervals read `IntervalDurations.focusMinutes`; this field remains
    /// for older state files and the active-interval snapshot.
    public var selectedFocusMinutes: Int
    public var phase: Phase
    public var runState: RunState
    public var totalSeconds: TimeInterval
    public var remainingSeconds: TimeInterval
    public var endDate: Date?
    /// Focus intervals completed naturally in the current cycle.
    public var completedFocusCount: Int
    /// Early ends advance the cycle without changing `completedFocusCount`.
    public var focusCyclePosition: Int
    /// Whether the last Focus earned a long break. Older snapshots infer this from position.
    public var focusCycleComplete: Bool?

    public init(
        version: Int = TimerState.currentVersion,
        selectedFocusMinutes: Int = IntervalDurations.DefaultMinutes.focus,
        phase: Phase = .focus,
        runState: RunState = .idle,
        totalSeconds: TimeInterval = TimeInterval(
            IntervalDurations.DefaultMinutes.focus * 60
        ),
        remainingSeconds: TimeInterval = TimeInterval(
            IntervalDurations.DefaultMinutes.focus * 60
        ),
        endDate: Date? = nil,
        completedFocusCount: Int = 0,
        focusCyclePosition: Int? = nil,
        focusCycleComplete: Bool? = nil
    ) {
        self.version = version
        self.selectedFocusMinutes = selectedFocusMinutes
        self.phase = phase
        self.runState = runState
        self.totalSeconds = totalSeconds
        self.remainingSeconds = remainingSeconds
        self.endDate = endDate
        self.completedFocusCount = completedFocusCount
        self.focusCyclePosition = max(0, focusCyclePosition ?? completedFocusCount)
        self.focusCycleComplete = focusCycleComplete
    }

    public static var initial: TimerState { TimerState() }

    /// Prepare a full interval without changing either focus counter.
    mutating func makeReady(_ phase: Phase, durations: IntervalDurations) {
        self.phase = phase
        runState = .idle
        selectedFocusMinutes = durations.focusMinutes
        totalSeconds = TimeInterval(durations.minutes(for: phase) * 60)
        remainingSeconds = totalSeconds
        endDate = nil
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case selectedFocusMinutes
        case phase
        case runState
        case totalSeconds
        case remainingSeconds
        case endDate
        case completedFocusCount
        case focusCyclePosition
        case focusCycleComplete
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = TimerState()
        try self.init(
            version: container.decodeIfPresent(Int.self, forKey: .version) ?? defaults.version,
            selectedFocusMinutes: container.decodeIfPresent(Int.self, forKey: .selectedFocusMinutes)
                ?? defaults.selectedFocusMinutes,
            phase: container.decodeIfPresent(Phase.self, forKey: .phase) ?? defaults.phase,
            runState: container.decodeIfPresent(RunState.self, forKey: .runState) ?? defaults.runState,
            totalSeconds: container.decodeIfPresent(TimeInterval.self, forKey: .totalSeconds)
                ?? defaults.totalSeconds,
            remainingSeconds: container.decodeIfPresent(TimeInterval.self, forKey: .remainingSeconds)
                ?? defaults.remainingSeconds,
            endDate: container.decodeIfPresent(Date.self, forKey: .endDate),
            completedFocusCount: container.decodeIfPresent(Int.self, forKey: .completedFocusCount)
                ?? defaults.completedFocusCount,
            focusCyclePosition: container.decodeIfPresent(Int.self, forKey: .focusCyclePosition),
            focusCycleComplete: container.decodeIfPresent(Bool.self, forKey: .focusCycleComplete)
        )
    }
}
