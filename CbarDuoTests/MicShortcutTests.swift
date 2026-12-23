import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCTest
@testable import CbarDuo

@MainActor
final class MicShortcutTests: XCTestCase {
    private let shortcut = MicShortcut.shared

    private let threeKeys = KeyShortcut(keyCode: UInt32(kVK_ANSI_M), modifiers: [.control, .option, .command])
    /// What an event says while the right or the left ⌘ is held.
    private let rightCommand = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.command.rawValue | 0x10)
    private let leftCommand = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.command.rawValue | 0x08)

    override func tearDown() async throws {
        shortcut.isPaused = false
        shortcut.configure(isEnabled: false, shortcut: nil)
        shortcut.onPress = nil
    }

    /// Delivers what macOS sends when the registered keys are pressed.
    private func press() throws {
        var event: EventRef?
        XCTAssertEqual(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event), noErr)
        let pressed = try XCTUnwrap(event)
        SendEventToEventTarget(pressed, GetApplicationEventTarget())
        ReleaseEvent(pressed)
    }

    func testEachPressCallsOnce() throws {
        var presses = 0
        shortcut.onPress = { presses += 1 }
        shortcut.configure(isEnabled: true, shortcut: threeKeys)
        shortcut.configure(isEnabled: true, shortcut: threeKeys)
        XCTAssertTrue(shortcut.isArmed)
        XCTAssertFalse(shortcut.isUnavailable)
        try press()
        XCTAssertEqual(presses, 1)
    }

    func testDefaultIsRightCommandMAndIsOnlyTakenWhileThatKeyIsHeld() {
        XCTAssertEqual(shortcut.shortcut, .micDefault)
        XCTAssertEqual(KeyShortcut.micDefault.modifiers, .command)
        XCTAssertEqual(KeyShortcut.micDefault.rightSide, .command)

        shortcut.configure(isEnabled: true, shortcut: nil)
        // Otherwise ⌘M would stop minimizing windows.
        XCTAssertFalse(shortcut.isArmed)
        shortcut.modifiersChanged(leftCommand)
        XCTAssertFalse(shortcut.isArmed)
        shortcut.modifiersChanged(rightCommand)
        XCTAssertTrue(shortcut.isArmed)
        shortcut.modifiersChanged([])
        XCTAssertFalse(shortcut.isArmed)
    }

    func testOffOrPausedTakesNothing() {
        shortcut.modifiersChanged(rightCommand)
        XCTAssertFalse(shortcut.isArmed)

        shortcut.configure(isEnabled: true, shortcut: threeKeys)
        shortcut.isPaused = true
        XCTAssertFalse(shortcut.isArmed)
        shortcut.isPaused = false
        XCTAssertTrue(shortcut.isArmed)
        shortcut.configure(isEnabled: false, shortcut: threeKeys)
        XCTAssertFalse(shortcut.isArmed)
    }

    func testChangingTheKeysReplacesTheOldOnes() {
        shortcut.configure(isEnabled: true, shortcut: threeKeys)
        let other = KeyShortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: [.control, .command])
        shortcut.configure(isEnabled: true, shortcut: other)
        XCTAssertEqual(shortcut.shortcut, other)
        XCTAssertTrue(shortcut.isArmed)
        // The old keys are free again.
        var old: EventHotKeyRef?
        XCTAssertEqual(RegisterEventHotKey(threeKeys.keyCode, threeKeys.carbonModifiers, EventHotKeyID(signature: 1, id: 1), GetApplicationEventTarget(), 0, &old), noErr)
        old.map { _ = UnregisterEventHotKey($0) }
    }

    func testTakenKeysAreReported() throws {
        var other: EventHotKeyRef?
        XCTAssertEqual(RegisterEventHotKey(threeKeys.keyCode, threeKeys.carbonModifiers, EventHotKeyID(signature: 1, id: 1), GetApplicationEventTarget(), 0, &other), noErr)
        defer { other.map { _ = UnregisterEventHotKey($0) } }
        shortcut.configure(isEnabled: true, shortcut: threeKeys)
        XCTAssertTrue(shortcut.isUnavailable)
        XCTAssertFalse(shortcut.isArmed)
        shortcut.configure(isEnabled: false, shortcut: threeKeys)
        XCTAssertFalse(shortcut.isUnavailable)
    }

    func testRecordedKeysKnowTheirSide() throws {
        func event(_ flags: NSEvent.ModifierFlags) throws -> KeyShortcut {
            KeyShortcut(event: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: "m", charactersIgnoringModifiers: "m", isARepeat: false, keyCode: UInt16(kVK_ANSI_M)
            )))
        }
        XCTAssertEqual(try event(rightCommand), KeyShortcut(keyCode: UInt32(kVK_ANSI_M), modifiers: .command, rightSide: .command))
        XCTAssertEqual(try event(leftCommand), KeyShortcut(keyCode: UInt32(kVK_ANSI_M), modifiers: .command))
        XCTAssertEqual(try event([.control, .option, .command]), threeKeys)
    }

    func testKeysOtherAppsNeedAreRefused() {
        let m = UInt32(kVK_ANSI_M)
        for refused in [KeyShortcut(keyCode: m, modifiers: []), KeyShortcut(keyCode: m, modifiers: .shift), KeyShortcut(keyCode: m, modifiers: .command)] {
            XCTAssertFalse(refused.isAllowed, refused.label)
            XCTAssertNil(KeyShortcut(rawValue: refused.rawValue))
        }
        for allowed in [.micDefault, threeKeys, KeyShortcut(keyCode: UInt32(kVK_F6), modifiers: []), KeyShortcut(keyCode: m, modifiers: [.shift, .command])] {
            XCTAssertTrue(allowed.isAllowed, allowed.label)
            XCTAssertEqual(KeyShortcut(rawValue: allowed.rawValue), allowed)
        }
        for broken in ["", "46", "a:b:c", "900:8:8", "46:8:8:1"] { XCTAssertNil(KeyShortcut(rawValue: broken), broken) }
    }

    func testLabels() {
        XCTAssertEqual(threeKeys.label, "⌃⌥⌘M")
        XCTAssertEqual(KeyShortcut.micDefault.label, localized("Right %@", "⌘") + " M")
        XCTAssertEqual(KeyShortcut(keyCode: UInt32(kVK_Space), modifiers: [.option]).label, "⌥␣")
        XCTAssertEqual(KeyShortcut(keyCode: UInt32(kVK_F6), modifiers: []).label, "F6")
    }

    func testFindsTheKeyInTheCurrentLayout() {
        XCTAssertNotNil(KeyboardLayout.keyCode(for: "m"))
        XCTAssertNotEqual(KeyboardLayout.keyCode(for: "m"), KeyboardLayout.keyCode(for: "n"))
        XCTAssertNil(KeyboardLayout.keyCode(for: "語"))
    }

    func testRenderGeneralSettings() throws {
        let view = NSHostingView(rootView: SettingsView(initialPage: .general).environment(\.colorScheme, .dark))
        view.appearance = NSAppearance(named: .darkAqua)
        view.frame = NSRect(x: 0, y: 0, width: 720, height: 640)
        view.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        try png.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("CbarDuo-Settings-General.png"))
        XCTAssertGreaterThan(png.count, 1_000)
    }
}
