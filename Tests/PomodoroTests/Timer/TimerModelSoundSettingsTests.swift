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
    func testSelectingAVoiceEnablesItAndPersistsTheVoice() throws {
        let store = StateStore(directory: directory)
        try store.save(PersistedState())
        let channel = RecordingPreviewChannel()
        let model = makeModel(store: store, channel: channel)

        model.setChimeSound(.wood)
        model.setTickSound(.synthetic)

        XCTAssertTrue(model.chimeEnabled)
        XCTAssertTrue(model.tickEnabled)
        XCTAssertTrue(waitUntil { channel.playCount == 2 }, "selection did not preview")
        let state = store.load().state
        XCTAssertEqual(state.chimeSound, .wood)
        XCTAssertEqual(state.tickSound, .synthetic)
        XCTAssertTrue(state.chimeEnabled)
        XCTAssertTrue(state.tickEnabled)
    }

    @MainActor
    func testReselectingTheSameVoicePreviewsAgainWithoutChangingState() throws {
        let store = StateStore(directory: directory)
        try store.save(PersistedState())
        let channel = RecordingPreviewChannel()
        let model = makeModel(store: store, channel: channel)

        model.setChimeSound(.wood)
        XCTAssertTrue(waitUntil { channel.playCount == 1 })
        model.setChimeSound(.wood)
        XCTAssertTrue(waitUntil { channel.playCount == 2 }, "reselect did not preview again")

        let state = store.load().state
        XCTAssertEqual(state.chimeSound, .wood)
        XCTAssertTrue(state.chimeEnabled)
    }

    @MainActor
    func testPreviewingBothCurrentSoundsPreservesChoices() throws {
        let store = StateStore(directory: directory)
        try store.save(PersistedState(tickSound: .synthetic, chimeSound: .wood))
        let channel = RecordingPreviewChannel()
        let model = makeModel(store: store, channel: channel)
        for pass in 1...2 {
            model.previewChimeSound()
            XCTAssertTrue(waitUntil { channel.playCount == pass * 2 - 1 })
            model.previewTickSound()
            XCTAssertTrue(waitUntil { channel.playCount == pass * 2 })
        }
        let state = store.load().state
        XCTAssertEqual(state.chimeSound, .wood)
        XCTAssertEqual(state.tickSound, .synthetic)
    }

    @MainActor
    func testSelectingNoneDisablesItAndStopsThePreview() throws {
        let store = StateStore(directory: directory)
        try store.save(PersistedState(tickSound: .wood, chimeSound: .wood))
        let channel = RecordingPreviewChannel()
        let model = makeModel(store: store, channel: channel)

        model.setChimeSound(.none)
        model.setTickSound(.none)

        XCTAssertFalse(model.chimeEnabled)
        XCTAssertFalse(model.tickEnabled)
        XCTAssertTrue(waitUntil { channel.stopCount > 0 }, "None did not stop the preview")
        let state = store.load().state
        XCTAssertEqual(state.chimeSound, .none)
        XCTAssertEqual(state.tickSound, .none)
        XCTAssertFalse(state.chimeEnabled)
        XCTAssertFalse(state.tickEnabled)
    }

    @MainActor
    func testNoneDoesNotPreview() throws {
        let store = StateStore(directory: directory)
        try store.save(PersistedState(tickSound: .none, chimeSound: .none))
        let channel = RecordingPreviewChannel()
        let model = makeModel(store: store, channel: channel)

        model.setChimeSound(.none)
        model.setTickSound(.none)

        XCTAssertEqual(channel.playCount, 0)
    }

    @MainActor
    func testStoredVoicesSurviveRelaunch() throws {
        let store = StateStore(directory: directory)
        try store.save(PersistedState(tickSound: .pixabayClock, chimeSound: .clockAlarm))

        let model = makeModel(store: store, channel: RecordingPreviewChannel())

        XCTAssertEqual(model.tickSound, .pixabayClock)
        XCTAssertEqual(model.chimeSound, .clockAlarm)
        XCTAssertTrue(model.tickEnabled)
        XCTAssertTrue(model.chimeEnabled)
    }

    @MainActor
    func testStoredNoneSurvivesRelaunch() throws {
        let store = StateStore(directory: directory)
        try store.save(PersistedState(tickSound: .none, chimeSound: .none))

        let model = makeModel(store: store, channel: RecordingPreviewChannel())

        XCTAssertEqual(model.tickSound, .none)
        XCTAssertEqual(model.chimeSound, .none)
        XCTAssertFalse(model.tickEnabled)
        XCTAssertFalse(model.chimeEnabled)
    }

    // MARK: - Helpers

    @MainActor
    private func makeModel(
        store: StateStore,
        channel: RecordingPreviewChannel
    ) -> TimerModel {
        TimerModel(
            store: store,
            focusSessionStore: SoundSettingsTestFocusStore(),
            notifications: SoundSettingsTestNotifications(),
            sounds: SoundPlayer(previewChannel: channel),
            ticker: SoundSettingsTestTicker(),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
    }

    private func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { return false }
            usleep(2_000)
        }
        return true
    }
}
