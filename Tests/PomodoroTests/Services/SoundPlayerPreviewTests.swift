import Foundation
import PomodoroCore
import XCTest
@testable import Pomodoro

final class RecordingPreviewChannel: SoundPreviewChannel, @unchecked Sendable {
    private let lock = NSLock()
    private var plays: [Data] = []
    private var stops = 0

    var playCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return plays.count
    }

    var stopCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return stops
    }

    var playedData: [Data] {
        lock.lock()
        defer { lock.unlock() }
        return plays
    }

    func play(data: Data, volume: Float) -> Bool {
        lock.lock()
        plays.append(data)
        lock.unlock()
        return true
    }

    func stop() {
        lock.lock()
        stops += 1
        lock.unlock()
    }
}

private final class ManualPreviewScheduler: SoundPreviewScheduling, @unchecked Sendable {
    private let lock = NSLock()
    private var actions: [@Sendable () -> Void] = []

    var pendingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return actions.count
    }

    func schedule(after delay: TimeInterval, _ action: @escaping @Sendable () -> Void) {
        lock.lock()
        actions.append(action)
        lock.unlock()
    }

    func runPending() {
        lock.lock()
        let pending = actions
        actions.removeAll()
        lock.unlock()
        pending.forEach { $0() }
    }
}

final class SoundPlayerPreviewTests: XCTestCase {
    private let tickA = Data([0x01, 0x02, 0x03])
    private let tickB = Data([0x04, 0x05, 0x06])

    /// A real completion chime must take the whole preview channel, including
    /// the alternating tick's delayed B.
    func testRealChimeDropsTheDelayedSecondTick() {
        let channel = RecordingPreviewChannel()
        let scheduler = ManualPreviewScheduler()
        let player = makePlayer(channel: channel, scheduler: scheduler)

        player.previewTick(.pixabayClock)
        XCTAssertTrue(
            waitUntil { channel.playCount == 1 && scheduler.pendingCount == 1 },
            "preview A did not start"
        )

        player.playChime(for: .focus, sound: .synthetic)
        XCTAssertTrue(waitUntil { channel.stopCount > 1 }, "chime did not take the channel")

        scheduler.runPending()

        XCTAssertEqual(channel.playedData, [tickA], "tick B played over the chime")
    }

    /// Control: without a chime the delayed B is expected to play, so the
    /// assertion above cannot pass vacuously.
    func testDelayedSecondTickPlaysWhenNothingInterruptsIt() {
        let channel = RecordingPreviewChannel()
        let scheduler = ManualPreviewScheduler()
        let player = makePlayer(channel: channel, scheduler: scheduler)

        player.previewTick(.pixabayClock)
        XCTAssertTrue(waitUntil { channel.playCount == 1 && scheduler.pendingCount == 1 })

        scheduler.runPending()

        XCTAssertEqual(channel.playedData, [tickA, tickB])
    }

    func testStopPreviewDropsTheDelayedSecondTick() {
        let channel = RecordingPreviewChannel()
        let scheduler = ManualPreviewScheduler()
        let player = makePlayer(channel: channel, scheduler: scheduler)

        player.previewTick(.pixabayClock)
        XCTAssertTrue(waitUntil { channel.playCount == 1 })
        let stopsBefore = channel.stopCount

        player.stopPreview()
        XCTAssertTrue(waitUntil { channel.stopCount > stopsBefore })
        scheduler.runPending()

        XCTAssertEqual(channel.playedData, [tickA])
    }

    /// A newer preview supersedes the previous one, including its delayed B.
    func testNewPreviewDropsTheOlderDelayedSecondTick() {
        let channel = RecordingPreviewChannel()
        let scheduler = ManualPreviewScheduler()
        let player = makePlayer(channel: channel, scheduler: scheduler)

        player.previewTick(.pixabayClock)
        XCTAssertTrue(waitUntil { channel.playCount == 1 })
        player.previewTick(.pixabayClock)
        XCTAssertTrue(waitUntil { channel.playCount == 2 && scheduler.pendingCount == 2 })

        scheduler.runPending()

        XCTAssertEqual(channel.playedData, [tickA, tickA, tickB])
    }

    func testNoneDoesNotPreview() {
        let channel = RecordingPreviewChannel()
        let scheduler = ManualPreviewScheduler()
        let player = makePlayer(channel: channel, scheduler: scheduler)

        player.previewTick(.none)
        player.previewChime(.none)

        XCTAssertEqual(channel.playCount, 0)
        XCTAssertEqual(scheduler.pendingCount, 0)
    }

    // MARK: - Helpers

    private func makePlayer(
        channel: RecordingPreviewChannel,
        scheduler: ManualPreviewScheduler
    ) -> SoundPlayer {
        SoundPlayer(
            previewChannel: channel,
            previewScheduler: scheduler,
            previewDelay: 0.5,
            availableTickVoices: TickSound.allCases,
            tickData: { [tickA, tickB] sound, isB in
                guard sound == .pixabayClock else { return nil }
                return isB ? tickB : tickA
            }
        )
    }

    private func waitUntil(
        timeout: TimeInterval = 3,
        _ condition: () -> Bool
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { return false }
            usleep(2_000)
        }
        return true
    }
}
