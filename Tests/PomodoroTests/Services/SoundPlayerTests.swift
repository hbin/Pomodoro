import CryptoKit
import Foundation
import PomodoroCore
import XCTest
@testable import Pomodoro

final class SoundPlayerTests: XCTestCase {
    func testSyntheticChimeStaysByteIdenticalToTheBaseline() {
        let focus = SoundPlayer.chimeData(for: .synthetic, isBreak: false)
        let breakTime = SoundPlayer.chimeData(for: .synthetic, isBreak: true)

        XCTAssertEqual(
            sha256(focus),
            "f2a1f2fe3e3aa94cd12a22278b596bea945001d4236699846286e4ed2617734c"
        )
        XCTAssertEqual(
            sha256(breakTime),
            "d6f4b4fd44408972d28c364dfce3cfb904c6c0fd9904952a1e18eb7bf153168d"
        )
    }

    func testEveryChimeKeepsTheFixedCompletionDurations() {
        for sound in ChimeSound.allCases {
            let focus = wavInfo(SoundPlayer.chimeData(for: sound, isBreak: false))
            let breakTime = wavInfo(SoundPlayer.chimeData(for: sound, isBreak: true))

            XCTAssertEqual(focus.sampleRate, 44_100, "\(sound)")
            XCTAssertEqual(focus.channels, 1, "\(sound)")
            XCTAssertEqual(focus.bitsPerSample, 16, "\(sound)")
            XCTAssertEqual(focus.frames, 43_218, "\(sound) focus")
            XCTAssertEqual(breakTime.frames, 41_454, "\(sound) break")
        }
    }

    func testTickVoicesMatchTheDesignDurations() throws {
        let expectedFrames: [(TickSound, Int)] = [
            (.synthetic, 2_425),
            (.wood, 2_425),
            (.drop, 1_984),
            (.soft, 1_764),
            (.mechanical, 1_411),
            (.ticktock, 1_323)
        ]

        for (sound, frames) in expectedFrames {
            let data = try XCTUnwrap(SoundPlayer.tickData(for: sound))
            let info = wavInfo(data)
            XCTAssertEqual(info.sampleRate, 44_100, "\(sound)")
            XCTAssertEqual(info.frames, frames, "\(sound)")
        }
    }

    func testTickTockHasTwoDistinctVoices() throws {
        let tick = try XCTUnwrap(SoundPlayer.tickData(for: .ticktock, isB: false))
        let tock = try XCTUnwrap(SoundPlayer.tickData(for: .ticktock, isB: true))

        XCTAssertNotEqual(tick, tock)
        XCTAssertEqual(wavInfo(tick).frames, wavInfo(tock).frames)
    }

    func testPixabayRecordingIsUnavailableWithoutTheAppBundle() {
        XCTAssertFalse(SoundPlayer.isPixabayClockAvailable)
        XCTAssertFalse(SoundPlayer.availableTickSounds.contains(.pixabayClock))
        XCTAssertEqual(SoundPlayer.availableTickSounds.count, TickSound.allCases.count - 1)
        XCTAssertNil(SoundPlayer.tickData(for: .pixabayClock))
    }

    func testMissingPixabayRecordingResolvesToSyntheticPlayback() {
        XCTAssertEqual(SoundPlayer.resolvedTickSound(.pixabayClock), .synthetic)
        XCTAssertEqual(SoundPlayer.resolvedTickSound(.wood), .wood)
    }

    func testTickVoiceLevelsFollowTheDesign() throws {
        let expected: [(sound: TickSound, isB: Bool, peak: Double)] = [
            (.synthetic, false, -14.27),
            (.wood, false, -12.86),
            (.drop, false, -13.03),
            (.soft, false, -13.18),
            (.mechanical, false, -13.91),
            (.ticktock, false, -13.92),
            (.ticktock, true, -14.69)
        ]

        for entry in expected {
            let data = try XCTUnwrap(SoundPlayer.tickData(for: entry.sound, isB: entry.isB))
            let peak = peakDBFS(data, frames: wavInfo(data).frames)
            XCTAssertEqual(peak, entry.peak, accuracy: 2.0, "\(entry.sound) isB=\(entry.isB)")
        }
    }

    func testVoiceLocalizationKeysAreStable() {
        XCTAssertEqual(
            TickSound.allCases.map(\.localizationKey),
            [
                "settings.sound.tick_sound.synthetic",
                "settings.sound.tick_sound.wood",
                "settings.sound.tick_sound.drop",
                "settings.sound.tick_sound.soft",
                "settings.sound.tick_sound.mechanical",
                "settings.sound.tick_sound.ticktock",
                "settings.sound.tick_sound.pixabay"
            ]
        )
        XCTAssertEqual(
            ChimeSound.allCases.map(\.localizationKey),
            [
                "settings.sound.chime_sound.synthetic",
                "settings.sound.chime_sound.wood",
                "settings.sound.chime_sound.glass",
                "settings.sound.chime_sound.low_mallet",
                "settings.sound.chime_sound.breath"
            ]
        )
    }

    // MARK: - Helpers

    private func peakDBFS(_ data: Data, frames: Int) -> Double {
        let bytes = [UInt8](data)
        var peak = 0.0
        for frame in 0..<frames {
            let offset = 44 + frame * 2
            let raw = UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
            peak = max(peak, abs(Double(Int16(bitPattern: raw)) / Double(Int16.max)))
        }
        return 20 * log10(peak)
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Reads the fixed 44-byte PCM WAV header written by `SoundPlayer`.
    private func wavInfo(_ data: Data) -> (
        sampleRate: Int,
        channels: Int,
        bitsPerSample: Int,
        frames: Int
    ) {
        let bytes = [UInt8](data)
        let channels = Int(bytes[22]) | Int(bytes[23]) << 8
        let sampleRate = Int(bytes[24]) | Int(bytes[25]) << 8
            | Int(bytes[26]) << 16 | Int(bytes[27]) << 24
        let bits = Int(bytes[34]) | Int(bytes[35]) << 8
        let dataSize = Int(bytes[40]) | Int(bytes[41]) << 8
            | Int(bytes[42]) << 16 | Int(bytes[43]) << 24
        return (sampleRate, channels, bits, dataSize / (channels * bits / 8))
    }
}
