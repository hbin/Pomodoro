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

    func testNewStateDefaultsToSyntheticVoices() {
        let state = PersistedState()

        XCTAssertEqual(state.tickSound, .synthetic)
        XCTAssertEqual(state.chimeSound, .synthetic)
    }

    func testLegacyStateWithoutSoundKeysDecodesSyntheticVoices() throws {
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
        XCTAssertEqual(result.state.tickSound, .synthetic)
        XCTAssertEqual(result.state.chimeSound, .synthetic)
    }

    func testUnknownSoundValuesFallBackToSyntheticWithoutResettingState() throws {
        let store = StateStore(directory: directory)
        let json = """
        {
          "timer": { "selectedFocusMinutes": 45, "runState": "idle" },
          "tickSound": "bogus",
          "chimeSound": 17,
          "chimeEnabled": false
        }
        """
        try Data(json.utf8).write(to: store.stateURL)

        let result = store.load()

        XCTAssertNil(result.recoveryIssue)
        XCTAssertNil(result.backupURL)
        XCTAssertEqual(result.state.timer.selectedFocusMinutes, 45)
        XCTAssertFalse(result.state.chimeEnabled)
        XCTAssertEqual(result.state.tickSound, .synthetic)
        XCTAssertEqual(result.state.chimeSound, .synthetic)
    }

    func testKnownSoundValuesRoundTrip() throws {
        let store = StateStore(directory: directory)
        var state = PersistedState()
        state.tickSound = .pixabayClock
        state.chimeSound = .glass

        try store.save(state)
        let result = store.load()

        XCTAssertNil(result.recoveryIssue)
        XCTAssertEqual(result.state, state)
        XCTAssertEqual(result.state.tickSound, .pixabayClock)
        XCTAssertEqual(result.state.chimeSound, .glass)
    }

    func testSoundRawValuesMatchStoredKeys() {
        XCTAssertEqual(
            TickSound.allCases.map(\.rawValue),
            ["synthetic", "wood", "drop", "soft", "mechanical", "ticktock", "pixabayClock"]
        )
        XCTAssertEqual(
            ChimeSound.allCases.map(\.rawValue),
            ["synthetic", "wood", "glass", "lowMallet", "breath"]
        )
    }
}
