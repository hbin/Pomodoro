import XCTest
@testable import PomodoroCore

final class SoundPreferenceTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PomodoroSoundTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testNewStateDefaultsToChimeOnAndTickOff() {
        let state = PersistedState()

        XCTAssertEqual(state.chimeSound, .synthetic)
        XCTAssertEqual(state.tickSound, .none)
        XCTAssertTrue(state.chimeEnabled)
        XCTAssertFalse(state.tickEnabled)
    }

    func testLegacyStateWithoutSoundKeysDerivesNoneFromDisabledSwitches() throws {
        let store = StateStore(directory: directory)
        let json = """
        {
          "timer": { "selectedFocusMinutes": 25, "runState": "idle" },
          "chimeEnabled": true,
          "tickEnabled": false
        }
        """
        try Data(json.utf8).write(to: store.stateURL)

        let result = store.load()

        XCTAssertNil(result.recoveryIssue)
        XCTAssertEqual(result.state.chimeSound, .synthetic)
        XCTAssertEqual(result.state.tickSound, .none)
        XCTAssertTrue(result.state.chimeEnabled)
        XCTAssertFalse(result.state.tickEnabled)
    }

    func testLegacyEnabledTickWithoutVoiceMigratesToSynthetic() throws {
        let store = StateStore(directory: directory)
        let json = """
        {
          "timer": { "selectedFocusMinutes": 25, "runState": "idle" },
          "chimeEnabled": false,
          "tickEnabled": true
        }
        """
        try Data(json.utf8).write(to: store.stateURL)

        let result = store.load()

        XCTAssertEqual(result.state.chimeSound, .none)
        XCTAssertEqual(result.state.tickSound, .synthetic)
        XCTAssertFalse(result.state.chimeEnabled)
        XCTAssertTrue(result.state.tickEnabled)
    }

    func testDisabledSoundWinsOverAStoredVoice() throws {
        let store = StateStore(directory: directory)
        let json = """
        {
          "timer": { "selectedFocusMinutes": 45, "runState": "idle" },
          "tickSound": "wood",
          "tickEnabled": false,
          "chimeSound": "clockAlarm",
          "chimeEnabled": false
        }
        """
        try Data(json.utf8).write(to: store.stateURL)

        let result = store.load()

        XCTAssertNil(result.recoveryIssue)
        XCTAssertEqual(result.state.timer.selectedFocusMinutes, 45)
        XCTAssertEqual(result.state.tickSound, .none)
        XCTAssertEqual(result.state.chimeSound, .none)
        XCTAssertFalse(result.state.tickEnabled)
        XCTAssertFalse(result.state.chimeEnabled)
    }

    func testInvalidSoundFallsBackToSyntheticWhenEnabled() throws {
        let store = StateStore(directory: directory)
        let json = """
        {
          "timer": { "selectedFocusMinutes": 45, "runState": "idle" },
          "tickSound": "bogus",
          "tickEnabled": true,
          "chimeSound": 17,
          "chimeEnabled": true
        }
        """
        try Data(json.utf8).write(to: store.stateURL)

        let result = store.load()

        XCTAssertNil(result.recoveryIssue)
        XCTAssertNil(result.backupURL)
        XCTAssertEqual(result.state.tickSound, .synthetic)
        XCTAssertEqual(result.state.chimeSound, .synthetic)
        XCTAssertTrue(result.state.tickEnabled)
        XCTAssertTrue(result.state.chimeEnabled)
    }

    func testInvalidSoundStaysOffWhenDisabled() throws {
        let store = StateStore(directory: directory)
        let json = """
        {
          "timer": { "selectedFocusMinutes": 45, "runState": "idle" },
          "tickSound": "bogus",
          "tickEnabled": false,
          "chimeSound": 17,
          "chimeEnabled": false
        }
        """
        try Data(json.utf8).write(to: store.stateURL)

        let result = store.load()

        XCTAssertNil(result.recoveryIssue)
        XCTAssertEqual(result.state.tickSound, .none)
        XCTAssertEqual(result.state.chimeSound, .none)
        XCTAssertFalse(result.state.tickEnabled)
        XCTAssertFalse(result.state.chimeEnabled)
    }

    func testExplicitNoneDecodesAsOff() throws {
        let store = StateStore(directory: directory)
        let json = """
        {
          "timer": { "selectedFocusMinutes": 25, "runState": "idle" },
          "tickSound": "none",
          "chimeSound": "none",
          "chimeEnabled": true,
          "tickEnabled": true
        }
        """
        try Data(json.utf8).write(to: store.stateURL)

        let result = store.load()

        XCTAssertEqual(result.state.tickSound, .none)
        XCTAssertEqual(result.state.chimeSound, .none)
        XCTAssertFalse(result.state.tickEnabled)
        XCTAssertFalse(result.state.chimeEnabled)
    }

    func testKnownSoundValuesRoundTrip() throws {
        let store = StateStore(directory: directory)
        var state = PersistedState()
        state.tickSound = .pixabayClock
        state.tickEnabled = true
        state.chimeSound = .clockAlarm
        state.chimeEnabled = true

        try store.save(state)
        let result = store.load()

        XCTAssertNil(result.recoveryIssue)
        XCTAssertEqual(result.state, state)
        XCTAssertEqual(result.state.tickSound, .pixabayClock)
        XCTAssertEqual(result.state.chimeSound, .clockAlarm)
    }

    func testSoundRawValuesMatchStoredKeys() {
        XCTAssertEqual(
            TickSound.allCases.map(\.rawValue),
            ["none", "synthetic", "wood", "pixabayClock"]
        )
        XCTAssertEqual(
            ChimeSound.allCases.map(\.rawValue),
            ["none", "synthetic", "wood", "clockAlarm"]
        )
    }
}
