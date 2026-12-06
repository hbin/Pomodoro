import Foundation
import PomodoroCore
import UserNotifications
import XCTest
@testable import Pomodoro

private final class SoundSettingsTestNotifications: NotificationScheduling {
    func requestAuthorization() async -> Bool { true }
    func authorizationStatus() async -> UNAuthorizationStatus { .authorized }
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

private final class SoundSettingsTestFocusStore: FocusSessionStoring {
    func append(_ record: FocusSessionRecord) throws {}
    func load() throws -> [FocusSessionRecord] { [] }
}

private final class SoundSettingsTestTicker: TickerScheduling {
    private var handler: (@MainActor () -> Void)?
    var isRunning: Bool { handler != nil }
    func start(handler: @escaping @MainActor () -> Void) { self.handler = handler }
    func stop() { handler = nil }
}

final class TimerModelSoundSettingsTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PomodoroSoundSettingsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
    }

    @MainActor
    func testSelectingVoicesPersistsWithoutChangingTheSwitches() throws {
        let store = StateStore(directory: directory)
        var persisted = PersistedState()
        persisted.chimeEnabled = true
        persisted.tickEnabled = false
        try store.save(persisted)
        let model = makeModel(store: store)

        model.setChimeSound(.glass)
        model.setTickSound(.wood)

        let state = store.load().state
        XCTAssertEqual(model.chimeSound, .glass)
        XCTAssertEqual(model.tickSound, .wood)
        XCTAssertEqual(state.chimeSound, .glass)
        XCTAssertEqual(state.tickSound, .wood)
        XCTAssertTrue(state.chimeEnabled)
        XCTAssertFalse(state.tickEnabled)
    }

    @MainActor
    func testStoredVoicesSurviveRelaunch() throws {
        let store = StateStore(directory: directory)
        var persisted = PersistedState()
        persisted.tickSound = .pixabayClock
        persisted.chimeSound = .lowMallet
        try store.save(persisted)

        let model = makeModel(store: store)

        XCTAssertEqual(model.tickSound, .pixabayClock)
        XCTAssertEqual(model.chimeSound, .lowMallet)
    }

    @MainActor
    func testTurningSwitchesOffKeepsTheSelectedVoices() throws {
        let store = StateStore(directory: directory)
        try store.save(PersistedState(tickSound: .soft, chimeSound: .breath))
        let model = makeModel(store: store)

        model.setTickEnabled(false)
        model.setChimeEnabled(false)

        XCTAssertEqual(model.tickSound, .soft)
        XCTAssertEqual(model.chimeSound, .breath)
        let state = store.load().state
        XCTAssertEqual(state.tickSound, .soft)
        XCTAssertEqual(state.chimeSound, .breath)
    }

    @MainActor
    private func makeModel(store: StateStore) -> TimerModel {
        TimerModel(
            store: store,
            focusSessionStore: SoundSettingsTestFocusStore(),
            notifications: SoundSettingsTestNotifications(),
            ticker: SoundSettingsTestTicker(),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
    }
}
