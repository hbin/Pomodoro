import Foundation

private struct LossyDecodable<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

public struct PersistedState: Codable, Sendable, Equatable {
    public var timer: TimerState
    public var durations: IntervalDurations
    public var longBreakInterval: Int
    public var chimeEnabled: Bool
    public var tickEnabled: Bool
    public var tickSound: TickSound
    public var chimeSound: ChimeSound
    public var showMenuBarMinutes: Bool
    public var autoStartBreak: Bool
    public var autoStartFocus: Bool
    public var themePreference: ThemePreference
    public var firstRunTipDismissed: Bool
    public var currentTask: TaskIdentity?
    public var activeFocusSession: ActiveFocusSession?
    public var pendingFocusRecords: [FocusSessionRecord]

    public init(
        timer: TimerState = .initial,
        durations: IntervalDurations = .defaults,
        longBreakInterval: Int = TimerEngine.defaultLongBreakInterval,
        chimeEnabled: Bool = true,
        tickEnabled: Bool = false,
        tickSound: TickSound = .none,
        chimeSound: ChimeSound = .synthetic,
        showMenuBarMinutes: Bool = true,
        autoStartBreak: Bool = false,
        autoStartFocus: Bool = false,
        themePreference: ThemePreference = .system,
        firstRunTipDismissed: Bool = false,
        currentTask: TaskIdentity? = nil,
        activeFocusSession: ActiveFocusSession? = nil,
        pendingFocusRecords: [FocusSessionRecord] = []
    ) {
        self.timer = timer
        self.durations = durations
        self.longBreakInterval = TimerEngine.validatedLongBreakInterval(longBreakInterval)
        // r3: the switch state is derived from the selected voice. A caller
        // that only says "enabled" gets the synthetic voice; a caller that
        // only says "disabled" gets None.
        let resolvedChime: ChimeSound = chimeSound == .synthetic
            ? (chimeEnabled ? .synthetic : .none)
            : chimeSound
        let resolvedTick: TickSound = tickSound == .none
            ? (tickEnabled ? .synthetic : .none)
            : tickSound
        self.chimeSound = resolvedChime
        self.chimeEnabled = resolvedChime != .none
        self.tickSound = resolvedTick
        self.tickEnabled = resolvedTick != .none
        self.showMenuBarMinutes = showMenuBarMinutes
        self.autoStartBreak = autoStartBreak
        self.autoStartFocus = autoStartFocus
        self.themePreference = themePreference
        self.firstRunTipDismissed = firstRunTipDismissed
        self.currentTask = currentTask
        self.activeFocusSession = activeFocusSession
        self.pendingFocusRecords = pendingFocusRecords
    }

    private enum CodingKeys: String, CodingKey {
        case timer
        case durations
        case longBreakInterval
        case chimeEnabled
        case tickEnabled
        case tickSound
        case chimeSound
        case showMenuBarMinutes
        case autoStartBreak
        case autoStartFocus
        case themePreference
        case firstRunTipDismissed
        case currentTask
        case activeFocusSession
        case pendingFocusRecords
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = PersistedState()
        timer = try container.decodeIfPresent(TimerState.self, forKey: .timer) ?? defaults.timer
        durations = try container.decodeIfPresent(IntervalDurations.self, forKey: .durations) ?? defaults.durations
        longBreakInterval = TimerEngine.validatedLongBreakInterval(
            try? container.decode(Int.self, forKey: .longBreakInterval)
        )
        let storedChimeEnabled = try container.decodeIfPresent(
            Bool.self,
            forKey: .chimeEnabled
        ) ?? defaults.chimeEnabled
        let storedTickEnabled = try container.decodeIfPresent(
            Bool.self,
            forKey: .tickEnabled
        ) ?? defaults.tickEnabled
        let decodedTickSound: TickSound? = (
            try? container.decodeIfPresent(TickSound.self, forKey: .tickSound)
        ) ?? nil
        let decodedChimeSound: ChimeSound? = (
            try? container.decodeIfPresent(ChimeSound.self, forKey: .chimeSound)
        ) ?? nil

        // r3 migration: an old r2 file can hold a voice with its switch off
        // (tickSound=wood, tickEnabled=false). Off wins, so that upgrade does
        // not turn a muted sound back on. When the old flag is on, a valid
        // voice is kept, a present but invalid value becomes Synthetic, and a
        // missing voice becomes Synthetic too.
        if !storedTickEnabled {
            tickSound = .none
        } else if let decodedTickSound {
            tickSound = decodedTickSound
        } else {
            tickSound = .synthetic
        }
        if !storedChimeEnabled {
            chimeSound = .none
        } else if let decodedChimeSound {
            chimeSound = decodedChimeSound
        } else {
            chimeSound = .synthetic
        }
        tickEnabled = tickSound != .none
        chimeEnabled = chimeSound != .none
        showMenuBarMinutes = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarMinutes) ?? defaults.showMenuBarMinutes
        autoStartBreak = try container.decodeIfPresent(Bool.self, forKey: .autoStartBreak) ?? defaults.autoStartBreak
        autoStartFocus = try container.decodeIfPresent(Bool.self, forKey: .autoStartFocus) ?? defaults.autoStartFocus
        themePreference = try container.decodeIfPresent(ThemePreference.self, forKey: .themePreference) ?? defaults.themePreference
        firstRunTipDismissed = try container.decodeIfPresent(Bool.self, forKey: .firstRunTipDismissed) ?? defaults.firstRunTipDismissed
        currentTask = (try? container.decodeIfPresent(TaskIdentity.self, forKey: .currentTask)) ?? nil
        activeFocusSession = (
            try? container.decodeIfPresent(ActiveFocusSession.self, forKey: .activeFocusSession)
        ) ?? nil
        let decodedPendingRecords = (
            try? container.decodeIfPresent(
                [LossyDecodable<FocusSessionRecord>].self,
                forKey: .pendingFocusRecords
            )
        ) ?? nil
        pendingFocusRecords = decodedPendingRecords?.compactMap(\.value) ?? []
    }
}

extension PersistedState {
    /// A next-interval Ready screen is session presentation, not restorable
    /// timer state. Persist idle as Focus Ready while retaining the focus-cycle
    /// position used to choose the following short or long break.
    func readyStateNormalizedForPersistence() -> PersistedState {
        guard timer.runState == .idle else { return self }

        var normalized = self
        normalized.timer.makeReady(.focus, durations: durations)
        return normalized
    }
}
