import AppKit
import Foundation
import PomodoroCore
import UserNotifications

@MainActor
protocol TickerScheduling: AnyObject {
    func start(handler: @escaping @MainActor () -> Void)
    func stop()
}

@MainActor
final class RunLoopTicker: TickerScheduling {
    private static let interval: TimeInterval = 0.2
    private var timer: Timer?

    func start(handler: @escaping @MainActor () -> Void) {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { _ in
            MainActor.assumeIsolated {
                handler()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

struct MenuBarDescriptor: Equatable {
    var showsRemainingMinutes: Bool
    var isActive: Bool
    var isPaused: Bool
    var isCompleted: Bool
    var isBreak: Bool { phase.isBreak }
    var remainingMinutes: Int
    var idleMinutes: Int
    var endDate: Date?
    var phase: Phase
    var progress: Double
}

/// The interval offered by the completion screen. A completed focus offers
/// the recommended break; a completed break offers the next focus. The offer
/// is presentation-only: no countdown starts until the user chooses.
struct CompletionOffer: Equatable {
    var phase: Phase
    var minutes: Int

    var timeText: String {
        String(format: "%02d:00", minutes)
    }
}

enum CurrentTaskRowMode: Equatable {
    case editable
    case readOnly
    case hidden
}

private enum TimerModelError: Equatable {
    case recovery(StateRecoveryIssue)
    case saveFailed

    var message: String {
        switch self {
        case .recovery(.unreadableStateBackedUp):
            L10n.string("errors.recovery.backed_up")
        case .recovery(.unreadableStateReset):
            L10n.string("errors.recovery.reset")
        case .saveFailed:
            L10n.string("errors.save_failed")
        }
    }
}

@MainActor
final class TimerModel: ObservableObject {
    /// Extra room after the chime for audio-output latency.
    private static let autoStartChimeBuffer: TimeInterval = 0.15
    /// Upper bound on the auto-start wait: a long recorded chime is not waited
    /// for in full, and it keeps ringing into the next interval.
    private static let autoStartChimeCap: TimeInterval = 2.0

    @Published private(set) var snapshot: TimerState
    @Published private(set) var now: Date
    @Published var isPopoverVisible = false
    @Published private(set) var isShowingSettings = false
    /// The natural height of the Settings content, measured by the view so the
    /// card can grow to fit instead of scrolling.
    @Published private(set) var settingsContentHeight: CGFloat = 0
    @Published private(set) var tickSound: TickSound
    @Published private(set) var chimeSound: ChimeSound

    /// r3: the switches are gone; a sound is on exactly when a voice other
    /// than None is selected.
    var chimeEnabled: Bool { chimeSound != .none }
    var tickEnabled: Bool { tickSound != .none }
    @Published private(set) var showMenuBarMinutes: Bool
    @Published private(set) var durations: IntervalDurations
    @Published private(set) var longBreakInterval: Int
    @Published private(set) var autoStartBreak: Bool
    @Published private(set) var autoStartFocus: Bool
    @Published private(set) var themePreference: ThemePreference
    @Published private(set) var languagePreference: LanguagePreference
    @Published private(set) var firstRunTipDismissed: Bool
    @Published private(set) var notificationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var isFirstRun: Bool
    /// The mode shown on the Ready screen. This is presentation state only:
    /// it is not saved, and a relaunch returns to Focus Ready.
    @Published private(set) var idlePhase: Phase
    /// Set when the completion screen starts its offered interval. The next
    /// timer presentation consumes it to sweep the ring from empty.
    @Published private(set) var completionStartSweepPending = false
    @Published private(set) var completionPulse = 0
    @Published private(set) var currentTask: TaskIdentity?
    @Published private(set) var isEditingTask = false
    @Published private(set) var taskDraft = ""
    @Published private(set) var recentTasks: [TaskIdentity] = []
    @Published private(set) var isCreatingTask = false

    @Published private var error: TimerModelError?

    var onMenuBarChange: ((MenuBarDescriptor) -> Void)?
    var onAppearanceChange: ((ThemePreference) -> Void)?
    var onLanguageChange: (() -> Void)?

    private let store: StateStore
    private let focusSessionStore: any FocusSessionStoring
    private let notifications: any NotificationScheduling
    private let notificationReconciler: NotificationReconciler
    private let sounds: SoundPlayer
    private let ticker: any TickerScheduling
    private let dateProvider: @Sendable () -> Date
    private let announceHandler: @MainActor (String) -> Void
    private var engine: TimerEngine
    private var powerObservers: [NSObjectProtocol] = []
    private var timerActivity: NSObjectProtocol?
    private var lastMenuBarDescriptor: MenuBarDescriptor?
    private var lastTickSecond: Int?
    private var lastTickDate: Date?
    private var lastWakeRecovery: Date?
    private var needsInitialSave = false
    private var activeFocusSession: ActiveFocusSession?
    private var pendingFocusRecords: [FocusSessionRecord]
    private var restoredCompletion: (event: TimerEvent, scheduledEnd: Date?)?

    init(
        store: StateStore = StateStore(directory: StateStore.defaultDirectory()),
        focusSessionStore: (any FocusSessionStoring)? = nil,
        notifications: any NotificationScheduling = NotificationService(),
        sounds: SoundPlayer = SoundPlayer(),
        ticker: any TickerScheduling = RunLoopTicker(),
        now: @escaping @Sendable () -> Date = { Date() },
        announce: @escaping @MainActor (String) -> Void = TimerModel.postAnnouncement
    ) {
        let languagePreference = LanguagePreferenceStore.load()
        L10n.setActiveLanguage(languagePreference.effectiveLanguage)

        let notificationReconciler = NotificationReconciler(scheduler: notifications)
        self.store = store
        self.focusSessionStore = focusSessionStore
            ?? FocusSessionStore(directory: store.directory)
        self.notifications = notifications
        self.notificationReconciler = notificationReconciler
        self.sounds = sounds
        self.ticker = ticker
        self.dateProvider = now
        self.announceHandler = announce

        let loaded = store.load()
        let restoredEndDate = loaded.state.timer.endDate
        var engine = TimerEngine(
            state: loaded.state.timer,
            durations: loaded.state.durations,
            longBreakInterval: loaded.state.longBreakInterval,
            now: now
        )
        let restoredEvent = engine.restore()
        let currentDate = now()
        self.engine = engine
        self.snapshot = engine.state
        self.now = currentDate
        // A stored Pixabay selection survives even when this build has no
        // recording; playback falls back to the synthesized voice until the
        // resources return. None is the off state.
        self.tickSound = loaded.state.tickSound
        self.chimeSound = loaded.state.chimeSound
        self.showMenuBarMinutes = loaded.state.showMenuBarMinutes
        self.durations = loaded.state.durations
        self.longBreakInterval = engine.longBreakInterval
        self.autoStartBreak = loaded.state.autoStartBreak
        self.autoStartFocus = loaded.state.autoStartFocus
        self.themePreference = loaded.state.themePreference
        self.languagePreference = languagePreference
        self.firstRunTipDismissed = loaded.state.firstRunTipDismissed
        self.isFirstRun = loaded.isFirstRun
        self.idlePhase = LaunchIdleMode.override?.phase ?? .focus
        self.currentTask = loaded.state.currentTask
        self.isEditingTask = false
        self.taskDraft = loaded.state.currentTask?.title ?? ""
        self.activeFocusSession = loaded.state.activeFocusSession
        self.pendingFocusRecords = loaded.state.pendingFocusRecords
        self.restoredCompletion = nil
        self.error = switch loaded.recoveryIssue {
        case .unreadableStateBackedUp: .recovery(.unreadableStateBackedUp)
        case .unreadableStateReset: .recovery(.unreadableStateReset)
        case nil: nil
        }
        self.needsInitialSave = restoredEvent != nil
        if let restoredEvent {
            self.restoredCompletion = (restoredEvent, restoredEndDate)
        }
        notificationReconciler.onAuthorizationResolved = { [weak self] _ in
            self?.refreshNotificationStatus()
        }

        if engine.state.runState == .running {
            self.lastTickSecond = engine.displaySeconds(at: currentDate)
            self.lastTickDate = currentDate
        }
    }

    // MARK: - Lifecycle

    func activate() {
        let pendingBeforeFlush = pendingFocusRecords
        flushPendingFocusRecords()
        if pendingFocusRecords != pendingBeforeFlush {
            needsInitialSave = true
        }
        if let restoredCompletion {
            self.restoredCompletion = nil
            needsInitialSave = true
            finalizeNaturalFocusIfNeeded(
                event: restoredCompletion.event,
                scheduledEnd: restoredCompletion.scheduledEnd
            )
        }
        startObservingPowerEvents()
        tick()
        syncTicker()
        syncTimerActivity()
        refreshNotificationStatus()
        updateMenuBar(force: true)
        if engine.state.runState == .running {
            scheduleNotificationForCurrentInterval()
        }
        if needsInitialSave {
            needsInitialSave = false
            save()
        }
    }

    func saveNow() {
        save()
    }

    func settleNotifications() async {
        await notificationReconciler.settle()
    }

    func reportSettingsContentHeight(_ height: CGFloat) {
        guard height > 0, height.isFinite, abs(height - settingsContentHeight) >= 0.5 else { return }
        settingsContentHeight = height
    }

    private func syncTicker() {
        if engine.state.runState == .running {
            ticker.start { [weak self] in
                self?.tick()
            }
        } else {
            ticker.stop()
        }
    }

    private func startObservingPowerEvents() {
        guard powerObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.screensDidWakeNotification
        ]
        powerObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if name == NSWorkspace.willSleepNotification
                        || name == NSWorkspace.screensDidSleepNotification {
                        self.prepareForSleep()
                    } else {
                        self.recoverAfterWake()
                    }
                }
            }
        }
    }

    private func prepareForSleep() {
        lastTickSecond = nil
        lastTickDate = nil
        sounds.resetPlayback()
    }

    func recoverAfterWake() {
        let date = dateProvider()
        if let lastWakeRecovery, date.timeIntervalSince(lastWakeRecovery) < 2 {
            return
        }
        lastWakeRecovery = date
        sounds.resetPlayback()
        lastTickSecond = nil
        lastTickDate = nil
        tick()
        syncTicker()
        updateMenuBar(force: true)
    }

    private func tick() {
        if engine.state.runState == .running {
            now = dateProvider()
        }
        let scheduledEnd = engine.state.endDate
        if let event = engine.refresh() {
            handle(event: event, scheduledEnd: scheduledEnd)
            return
        }
        if engine.state != snapshot {
            snapshot = engine.state
        }
        if engine.state.runState != .running {
            syncTicker()
        }
        updateTickSound()
        updateMenuBar()
    }

    // MARK: - Derived values

    var runState: RunState { snapshot.runState }
    var phase: Phase { snapshot.phase }
    var isIdle: Bool { snapshot.runState == .idle }
    var isRunning: Bool { snapshot.runState == .running }
    var isPaused: Bool { snapshot.runState == .paused }
    var isCompleted: Bool { snapshot.runState == .completed }
    var isBreak: Bool { snapshot.phase.isBreak }
    var recommendedBreakMinutes: Int { engine.recommendedBreak.minutes }
    var recommendedBreakPhase: Phase { engine.recommendedBreak.phase }
    var activeLanguage: AppLanguage { languagePreference.effectiveLanguage }
    var errorMessage: String? { error?.message }
    var currentTaskRowMode: CurrentTaskRowMode {
        switch snapshot.runState {
        case .idle:
            return idlePhase == .focus ? .editable : .hidden
        case .running, .paused:
            return snapshot.phase.isBreak ? .hidden : .readOnly
        case .completed:
            return isBreak ? .editable : .readOnly
        }
    }

    var taskEditingHint: String {
        let empty = taskDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isCreatingTask, empty { return L10n.string("timer.task.hint.new") }
        if empty { return L10n.string("timer.task.hint.clear") }
        if currentTask != nil, !isCreatingTask { return L10n.string("timer.task.hint.rename") }
        return L10n.string("timer.task.hint.editing")
    }

    func idleFocusPreview(at date: Date) -> String {
        let endDate = date.addingTimeInterval(TimeInterval(durations.focusMinutes * 60))
        let time = endDate.formatted(date: .omitted, time: .shortened)
        return L10n.format("timer.tip.focus_preview", engine.currentFocusRound, longBreakInterval, time)
    }

    var focusRhythmText: String {
        let round = engine.currentFocusRound
        return L10n.format(
            round == longBreakInterval ? "timer.tip.long_next" : "timer.tip.short_next",
            round, longBreakInterval
        )
    }

    /// The next interval shown by the completion screen. While a completed
    /// interval is on screen, `phase` still names the interval that just
    /// finished; this offer derives the guided next step without starting it.
    var completionOffer: CompletionOffer {
        if snapshot.phase.isBreak {
            return CompletionOffer(phase: .focus, minutes: durations.focusMinutes)
        }
        return CompletionOffer(
            phase: recommendedBreakPhase,
            minutes: recommendedBreakMinutes
        )
    }

    var remainingSeconds: TimeInterval {
        engine.remaining(at: now)
    }

    var displaySeconds: Int {
        engine.displaySeconds(at: now)
    }

    var timeText: String {
        Self.formatTime(displaySeconds)
    }

    var progress: Double {
        engine.progress(at: now)
    }

    var endsAtText: String? {
        guard let endDate = snapshot.endDate else { return nil }
        return endDate.formatted(date: .omitted, time: .shortened)
    }

    func todayFocusSummary(calendar: Calendar = .current) -> (minutes: Int, completed: Int)? {
        guard let day = calendar.dateInterval(of: .day, for: dateProvider()),
              let records = try? focusSessionStore.load() else { return nil }
        let today = day.start..<day.end
        var seen = Set<UUID>()
        var focusedSeconds = 0
        var completed = 0
        for record in [records, pendingFocusRecords].joined() {
            guard record.phase == "focus", today.contains(record.endedAt),
                  seen.insert(record.sessionId).inserted else { continue }
            focusedSeconds += record.focusedSeconds
            if record.completion == "natural" { completed += 1 }
        }
        return (focusedSeconds / 60, completed)
    }

    var notificationStatusText: String {
        return switch notificationStatus {
        case .authorized, .provisional, .ephemeral:
            L10n.string("notification_status.on")
        case .denied:
            L10n.string("notification_status.off")
        case .notDetermined:
            L10n.string("notification_status.not_requested")
        @unknown default:
            L10n.string("notification_status.unknown")
        }
    }

    var menuBarDescriptor: MenuBarDescriptor {
        let active = snapshot.runState == .running || snapshot.runState == .paused
        let completed = snapshot.runState == .completed
        let menuBarPhase = snapshot.runState == .idle ? idlePhase : snapshot.phase
        let remainingMinutes = active ? max(1, Int(ceil(remainingSeconds / 60))) : 0
        let progress: Double
        if completed {
            progress = 1
        } else if active {
            progress = Self.menuBarProgress(engine.progress(at: now))
        } else {
            progress = 0
        }
        return MenuBarDescriptor(
            showsRemainingMinutes: active && showMenuBarMinutes,
            isActive: active,
            isPaused: snapshot.runState == .paused,
            isCompleted: completed,
            remainingMinutes: remainingMinutes,
            idleMinutes: durations.minutes(for: idlePhase),
            endDate: snapshot.endDate,
            phase: menuBarPhase,
            progress: progress
        )
    }

    // MARK: - Actions

    func selectIdlePhase(_ phase: Phase) {
        commitTaskEditIfNeeded()
        guard isIdle, phase != idlePhase else { return }
        idlePhase = phase
        updateMenuBar(force: true)
    }

    func performPrimaryAction() {
        switch runState {
        case .idle: startIdleInterval()
        case .paused, .running: togglePause()
        case .completed:
            if isBreak { startAnother() } else { takeBreak() }
        }
    }

    func startIdleInterval() {
        guard isIdle else { return }
        if idlePhase == .focus {
            startFocus()
        } else {
            startBreak(idlePhase)
        }
    }

    func startFocus() {
        commitTaskEditIfNeeded()
        guard let endDate = engine.startFocus() else { return }
        beginFocusSession()
        publishStartedInterval(endingAt: endDate, isFocus: true)
    }

    /// Starts the break offered by the completion screen.
    func takeBreak() {
        startRecommendedBreak(after: 0, sweepsOnPresentation: true)
    }

    /// Starts the recommended break with its end date pushed out by `delay`, so
    /// the displayed countdown stays at full while the completion chime ends.
    private func startRecommendedBreak(
        after delay: TimeInterval,
        sweepsOnPresentation: Bool = false
    ) {
        guard let endDate = engine.startRecommendedBreak(after: delay) else { return }
        if sweepsOnPresentation {
            completionStartSweepPending = true
        }
        publishStartedInterval(endingAt: endDate, isFocus: false)
    }

    func startBreak(_ phase: Phase) {
        commitTaskEditIfNeeded()
        guard let endDate = engine.startBreak(phase) else { return }
        publishStartedInterval(endingAt: endDate, isFocus: false)
    }

    /// Starts the focus offered by the completion screen.
    func startAnother() {
        commitTaskEditIfNeeded()
        startAnother(after: 0, sweepsOnPresentation: true)
    }

    /// Starts the next focus with its end date pushed out by `delay`, so the
    /// countdown holds at full while the break chime finishes.
    private func startAnother(
        after delay: TimeInterval,
        sweepsOnPresentation: Bool = false
    ) {
        guard let endDate = engine.startAnother(after: delay) else { return }
        beginFocusSession()
        if sweepsOnPresentation {
            completionStartSweepPending = true
        }
        publishStartedInterval(endingAt: endDate, isFocus: true)
    }

    private func publishStartedInterval(endingAt endDate: Date, isFocus: Bool) {
        snapshot = engine.state
        now = dateProvider()
        if isFocus {
            seedTickClock()
        } else {
            lastTickSecond = nil
        }
        syncTicker()
        save()
        updateMenuBar(force: true)
        announce(L10n.string(isFocus ? "announcements.focus_started" : "announcements.break_started"))
        notificationReconciler.schedule(
            at: endDate,
            phase: isFocus ? .focus : snapshot.phase,
            requestingAuthorization: true
        )
    }

    func consumeCompletionStartSweep() {
        guard completionStartSweepPending else { return }
        completionStartSweepPending = false
    }

    func togglePause() {
        if engine.state.runState == .running {
            let scheduledEnd = engine.state.endDate
            if let event = engine.pause() {
                handle(event: event, scheduledEnd: scheduledEnd)
                return
            }
            snapshot = engine.state
            now = dateProvider()
            lastTickSecond = nil
            notificationReconciler.cancel()
            syncTicker()
            save()
            updateMenuBar(force: true)
            announce(L10n.string("announcements.focus_paused"))
        } else if engine.state.runState == .paused {
            guard let endDate = engine.resume() else { return }
            snapshot = engine.state
            now = dateProvider()
            lastTickSecond = engine.displaySeconds(at: now)
            lastTickDate = now
            syncTicker()
            save()
            updateMenuBar(force: true)
            announce(L10n.string("announcements.focus_resumed"))
            notificationReconciler.schedule(
                at: endDate,
                phase: snapshot.phase,
                requestingAuthorization: true
            )
        }
    }

    func endInterval() {
        guard isRunning || isPaused else { return }
        let endedPhase = engine.state.phase
        let endedAt = dateProvider()
        let plannedSeconds = Int(engine.state.totalSeconds)
        let remainingSeconds = engine.remaining(at: endedAt)
        let autoStart = endedPhase.isBreak ? autoStartFocus : autoStartBreak
        guard let transition = engine.endInterval(autoStart: autoStart) else { return }

        if endedPhase == .focus {
            let focusedSeconds = min(
                max(Int((Double(plannedSeconds) - remainingSeconds).rounded()), 0),
                plannedSeconds
            )
            finalizeFocusSession(
                completion: "endedEarly",
                endedAt: endedAt,
                focusedSeconds: focusedSeconds,
                fallbackPlannedSeconds: plannedSeconds
            )
        }
        if endedPhase.isBreak,
           transition.runState == .running,
           transition.nextPhase == .focus {
            beginFocusSession()
        }
        if transition.runState == .idle {
            idlePhase = transition.nextPhase
        }
        snapshot = engine.state
        now = dateProvider()
        lastTickSecond = nil
        lastTickDate = nil
        seedTickClock()
        notificationReconciler.cancel()
        if chimeEnabled {
            sounds.playChime(for: endedPhase, sound: chimeSound)
        }
        save()
        updateMenuBar(force: true)
        if transition.runState == .running, let endDate = transition.endDate {
            announce(
                L10n.string(
                    transition.nextPhase.isBreak
                        ? "announcements.break_started"
                        : "announcements.focus_started"
                )
            )
            notificationReconciler.schedule(
                at: endDate,
                phase: transition.nextPhase,
                requestingAuthorization: true
            )
        } else {
            announce(L10n.string("announcements.interval_ended"))
        }
        syncTicker()
    }

    func skipBreak() {
        engine.skipBreak()
        finishToIdle()
        announce(L10n.string("announcements.break_skipped"))
    }

    func doneForNow() {
        commitTaskEditIfNeeded()
        engine.doneForNow()
        finishToIdle()
    }

    private func finishToIdle() {
        idlePhase = .focus
        completionStartSweepPending = false
        snapshot = engine.state
        now = dateProvider()
        notificationReconciler.cancel()
        syncTicker()
        save()
        updateMenuBar(force: true)
    }

    func openSettings() {
        commitTaskEditIfNeeded()
        isShowingSettings = true
    }

    func closeSettings() {
        isShowingSettings = false
        sounds.stopPreview()
    }

    func beginTaskEdit() {
        guard currentTaskRowMode == .editable,
              !isShowingSettings,
              !isEditingTask else {
            return
        }
        taskDraft = currentTask?.title ?? ""
        recentTasks = loadRecentTasks()
        isEditingTask = true
    }

    private func loadRecentTasks() -> [TaskIdentity] {
        guard let records = try? focusSessionStore.load() else { return [] }
        var latestByTask: [UUID: FocusSessionRecord] = [:]
        for record in [records, pendingFocusRecords].joined() {
            guard let id = record.taskId, id != currentTask?.id,
                  record.taskTitleSnapshot != nil else { continue }
            if let latest = latestByTask[id], latest.endedAt >= record.endedAt { continue }
            latestByTask[id] = record
        }
        return latestByTask.values.sorted { lhs, rhs in
            if lhs.endedAt == rhs.endedAt { return lhs.sessionId.uuidString < rhs.sessionId.uuidString }
            return lhs.endedAt > rhs.endedAt
        }.compactMap { record in
            guard let id = record.taskId, let title = record.taskTitleSnapshot else { return nil }
            return TaskIdentity(id: id, title: title)
        }
    }

    func beginNewTask() {
        guard isEditingTask, currentTask != nil else { return }
        isCreatingTask = true
        taskDraft = ""
    }

    func selectRecentTask(_ id: UUID) {
        guard isEditingTask, let task = recentTasks.first(where: { $0.id == id }) else { return }
        currentTask = task
        cancelTaskEdit()
        save()
    }

    func updateTaskDraft(_ draft: String) {
        guard isEditingTask else { return }
        taskDraft = draft
    }

    func commitTaskEditIfNeeded() {
        guard isEditingTask else { return }
        guard TaskIdentity.normalizedTitle(taskDraft) != nil else {
            cancelTaskEdit()
            return
        }
        commitTaskEdit()
    }

    func commitTaskEdit() {
        guard isEditingTask else { return }
        if let normalizedTitle = TaskIdentity.normalizedTitle(taskDraft) {
            currentTask = TaskIdentity(
                id: (isCreatingTask ? nil : currentTask?.id) ?? UUID(),
                title: normalizedTitle
            )
        } else if !isCreatingTask {
            currentTask = nil
        }
        cancelTaskEdit()
        save()
    }

    func cancelTaskEdit() {
        guard isEditingTask else { return }
        taskDraft = currentTask?.title ?? ""
        isEditingTask = false
        isCreatingTask = false
        recentTasks = []
    }

    @discardableResult
    func cancelTaskEditIfNeeded() -> Bool {
        guard isEditingTask else { return false }
        cancelTaskEdit()
        return true
    }

    func previewTickSound() {
        sounds.previewTick(tickSound)
    }

    func previewChimeSound() {
        sounds.previewChime(chimeSound)
    }

    func setTickSound(_ sound: TickSound) {
        tickSound = sound
        if sound == .none {
            lastTickSecond = nil
            sounds.stopPreview()
        } else {
            previewTickSound()
        }
        save()
    }

    func setChimeSound(_ sound: ChimeSound) {
        chimeSound = sound
        if sound == .none {
            sounds.stopPreview()
        } else {
            previewChimeSound()
        }
        save()
    }

    func setShowMenuBarMinutes(_ enabled: Bool) {
        showMenuBarMinutes = enabled
        save()
        updateMenuBar(force: true)
    }

    func setDurationMinutes(_ minutes: Int, for phase: Phase) {
        var updated = durations
        updated.setMinutes(minutes, for: phase)
        applyDurations(updated)
    }

    /// Restores all three lengths in one save. A running or paused interval
    /// keeps the length it captured; the next interval reads the defaults.
    func resetDurationsToDefaults() {
        guard !durations.isDefault else { return }
        applyDurations(.defaults)
        announce(L10n.string("announcements.durations_reset"))
    }

    private func applyDurations(_ updated: IntervalDurations) {
        guard updated != durations else { return }
        durations = updated
        engine.applyDurations(updated)
        snapshot = engine.state
        if isIdle { updateMenuBar() }
        save()
    }

    func setLongBreakInterval(_ value: Int) {
        engine.applyLongBreakInterval(value)
        guard longBreakInterval != engine.longBreakInterval else { return }
        longBreakInterval = engine.longBreakInterval
        snapshot = engine.state
        save()
    }

    func setAutoStartBreak(_ enabled: Bool) {
        guard autoStartBreak != enabled else { return }
        autoStartBreak = enabled
        save()
    }

    func setAutoStartFocus(_ enabled: Bool) {
        guard autoStartFocus != enabled else { return }
        autoStartFocus = enabled
        save()
    }

    func setThemePreference(_ preference: ThemePreference) {
        if themePreference != preference {
            themePreference = preference
            save()
        }
        onAppearanceChange?(preference)
    }

    func setLanguagePreference(_ preference: LanguagePreference) {
        guard languagePreference != preference else { return }

        LanguagePreferenceStore.save(preference)
        L10n.setActiveLanguage(preference.effectiveLanguage)
        languagePreference = preference

        onLanguageChange?()
        updateMenuBar(force: true)
        if engine.state.runState == .running {
            scheduleNotificationForCurrentInterval()
        }
        announce(
            L10n.format(
                "announcements.language_changed",
                preference.effectiveLanguage.autonym
            )
        )
    }

    func refreshNotificationStatus() {
        Task {
            notificationStatus = await notifications.authorizationStatus()
        }
    }

    func requestNotificationAuthorization() {
        guard notificationStatus == .notDetermined else { return }
        notificationReconciler.requestAuthorization()
    }

    func openNotificationSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=com.hb.pomodoro",
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    func dismissError() {
        error = nil
    }

    // MARK: - Private

    private func handle(event: TimerEvent, scheduledEnd: Date?) {
        finalizeNaturalFocusIfNeeded(event: event, scheduledEnd: scheduledEnd)
        snapshot = engine.state
        now = dateProvider()
        lastTickSecond = nil
        lastTickDate = nil
        completionStartSweepPending = false
        notificationReconciler.cancel()
        updateMenuBar(force: true)
        save()

        switch event {
        case .completed(let phase):
            completionPulse &+= 1
            if chimeEnabled {
                sounds.playChime(for: phase, sound: chimeSound)
            }
            if phase == .focus {
                if autoStartBreak {
                    startRecommendedBreak(after: autoStartDelay(after: phase))
                } else {
                    announce(L10n.format("announcements.focus_complete", recommendedBreakMinutes))
                }
            } else {
                if autoStartFocus {
                    startAnother(after: autoStartDelay(after: phase))
                } else {
                    announce(L10n.string("announcements.break_complete"))
                }
            }
        }
        syncTicker()
    }

    /// Wait before auto-starting the next interval: `min(chime + buffer, cap)`
    /// when a chime plays, and zero when it is off.
    private func autoStartDelay(after phase: Phase) -> TimeInterval {
        guard chimeEnabled else { return 0 }
        let chime = sounds.chimeDuration(for: phase, sound: chimeSound)
        return min(chime + Self.autoStartChimeBuffer, Self.autoStartChimeCap)
    }

    private func beginFocusSession() {
        activeFocusSession = ActiveFocusSession(
            sessionId: UUID(),
            taskId: currentTask?.id,
            taskTitleSnapshot: currentTask?.title,
            startedAt: dateProvider(),
            plannedSeconds: Int(engine.state.totalSeconds)
        )
    }

    private func finalizeNaturalFocusIfNeeded(event: TimerEvent, scheduledEnd: Date?) {
        guard event == .completed(.focus) else { return }
        let plannedSeconds = activeFocusSession?.plannedSeconds
            ?? Int(engine.state.totalSeconds)
        finalizeFocusSession(
            completion: "natural",
            endedAt: scheduledEnd ?? dateProvider(),
            focusedSeconds: plannedSeconds,
            fallbackPlannedSeconds: plannedSeconds
        )
    }

    private func finalizeFocusSession(
        completion: String,
        endedAt: Date,
        focusedSeconds: Int,
        fallbackPlannedSeconds: Int
    ) {
        let existing = activeFocusSession
        let taskId: UUID?
        let taskTitleSnapshot: String?
        if let existing {
            taskId = existing.taskId
            taskTitleSnapshot = existing.taskTitleSnapshot
        } else {
            taskId = currentTask?.id
            taskTitleSnapshot = currentTask?.title
        }

        let record = FocusSessionRecord(
            sessionId: existing?.sessionId ?? UUID(),
            phase: "focus",
            taskId: taskId,
            taskTitleSnapshot: taskTitleSnapshot,
            startedAt: existing?.startedAt
                ?? endedAt.addingTimeInterval(-TimeInterval(focusedSeconds)),
            endedAt: endedAt,
            focusedSeconds: focusedSeconds,
            plannedSeconds: existing?.plannedSeconds ?? fallbackPlannedSeconds,
            completion: completion,
            focusCyclePosition: engine.state.focusCyclePosition
        )

        if !pendingFocusRecords.contains(where: { $0.sessionId == record.sessionId }) {
            pendingFocusRecords.append(record)
        }
        flushPendingFocusRecords()
        activeFocusSession = nil
    }

    private func flushPendingFocusRecords() {
        guard !pendingFocusRecords.isEmpty else { return }
        let persistedSessionIds: Set<UUID>
        do {
            persistedSessionIds = Set(try focusSessionStore.load().map(\.sessionId))
        } catch {
            // Without the ledger there is no way to tell whether a queued
            // session is already recorded, so keep the queue for the next save
            // instead of risking a duplicate line.
            return
        }
        let filtered = pendingFocusRecords.filter {
            !persistedSessionIds.contains($0.sessionId)
        }
        guard !filtered.isEmpty else {
            pendingFocusRecords = []
            return
        }
        pendingFocusRecords = focusSessionStore.flush(filtered)
    }

    /// Seeds the tick clock for a focus that has just started. The display is
    /// clamped to the interval length, so during an auto-start chime delay this
    /// is the full second (e.g. 25:00); the first tick then plays on the first
    /// real decrement instead of being lost while the clock is seeded.
    private func seedTickClock() {
        guard tickEnabled,
              engine.state.runState == .running,
              engine.state.phase == .focus else {
            return
        }
        lastTickSecond = engine.displaySeconds(at: now)
        lastTickDate = now
    }

    private func updateTickSound() {
        guard tickEnabled,
              engine.state.runState == .running,
              engine.state.phase == .focus else {
            lastTickSecond = nil
            return
        }
        let second = engine.displaySeconds(at: now)
        if let previous = lastTickSecond {
            if second == previous - 1, let lastTickDate,
               now.timeIntervalSince(lastTickDate) < 1.6 {
                sounds.playTick(sound: tickSound)
            }
            if second >= previous {
                // Keep the gap guard fresh while the display is held (for
                // example during the auto-start chime delay), so the first
                // real decrement still counts as one second.
                lastTickSecond = second
                self.lastTickDate = now
                return
            }
        }
        if lastTickSecond != second {
            lastTickSecond = second
            lastTickDate = now
        }
    }

    private func updateMenuBar(force: Bool = false) {
        let descriptor = menuBarDescriptor
        if force || descriptor != lastMenuBarDescriptor {
            lastMenuBarDescriptor = descriptor
            onMenuBarChange?(descriptor)
        }
    }

    private func scheduleNotificationForCurrentInterval() {
        guard let endDate = engine.state.endDate else { return }
        let phase = engine.state.phase
        notificationReconciler.schedule(
            at: endDate,
            phase: phase,
            requestingAuthorization: false
        )
    }

    private func announce(_ message: String) {
        announceHandler(message)
    }

    private static func postAnnouncement(_ message: String) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                NSAccessibility.NotificationUserInfoKey.announcement: message,
                NSAccessibility.NotificationUserInfoKey.priority: NSAccessibilityPriorityLevel.medium.rawValue
            ]
        )
    }

    private func save() {
        flushPendingFocusRecords()
        syncTimerActivity()
        let persisted = PersistedState(
            timer: engine.state,
            durations: durations,
            longBreakInterval: longBreakInterval,
            chimeEnabled: chimeEnabled,
            tickEnabled: tickEnabled,
            tickSound: tickSound,
            chimeSound: chimeSound,
            showMenuBarMinutes: showMenuBarMinutes,
            autoStartBreak: autoStartBreak,
            autoStartFocus: autoStartFocus,
            themePreference: themePreference,
            firstRunTipDismissed: firstRunTipDismissed,
            currentTask: currentTask,
            activeFocusSession: activeFocusSession,
            pendingFocusRecords: pendingFocusRecords
        )
        do {
            try store.save(persisted)
        } catch {
            self.error = .saveFailed
        }
    }

    private func syncTimerActivity() {
        if engine.state.runState == .running {
            guard timerActivity == nil else { return }
            timerActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep],
                reason: "Pomodoro countdown is running"
            )
        } else if let timerActivity {
            ProcessInfo.processInfo.endActivity(timerActivity)
            self.timerActivity = nil
        }
    }

    private static func formatTime(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    private static func menuBarProgress(_ progress: Double) -> Double {
        let steps = 96.0
        let clamped = min(max(progress, 0), 1)
        return (clamped * steps).rounded() / steps
    }
}
