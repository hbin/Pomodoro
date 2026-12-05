import AppKit
import XCTest
@testable import Pomodoro

/// The app is a menu-bar accessory with no Edit menu, so the standard editing
/// chords never reach the field editor unless `TimerPanel` forwards them. These
/// cases pin the chord-to-selector table that forwarding depends on.
final class EditingKeyEquivalentTests: XCTestCase {
    private func action(
        _ characters: String?,
        _ flags: NSEvent.ModifierFlags = .command
    ) -> String? {
        EditingKeyEquivalent.action(
            forCharacters: characters,
            modifierFlags: flags
        ).map(NSStringFromSelector)
    }

    func testCommandAIsSelectAll() {
        XCTAssertEqual(action("a"), "selectAll:")
        XCTAssertEqual(action("A"), "selectAll:")
    }

    func testClipboardChordsMapToStandardSelectors() {
        XCTAssertEqual(action("c"), "copy:")
        XCTAssertEqual(action("v"), "paste:")
        XCTAssertEqual(action("x"), "cut:")
    }

    func testCommandZUndoesAndCommandShiftZRedoes() {
        XCTAssertEqual(action("z"), "undo:")
        XCTAssertEqual(action("z", [.command, .shift]), "redo:")
    }

    func testModifiedOrUnmodifiedChordsAreLeftAlone() {
        XCTAssertNil(action("a", []))
        XCTAssertNil(action("a", [.shift]))
        XCTAssertNil(action("a", [.command, .option]))
        XCTAssertNil(action("a", [.command, .control]))
        XCTAssertNil(action("c", [.command, .shift]))
        XCTAssertNil(action("v", [.command, .shift]))
        XCTAssertNil(action("x", [.command, .shift]))
    }

    func testUnmappedKeysAreLeftAlone() {
        XCTAssertNil(action("q"))
        XCTAssertNil(action("1"))
        XCTAssertNil(action(nil))
        XCTAssertNil(action(""))
    }

    func testCapsLockDoesNotBlockTheChords() {
        XCTAssertEqual(action("a", [.command, .capsLock]), "selectAll:")
    }
}
