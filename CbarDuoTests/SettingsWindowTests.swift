import AppKit
import SwiftUI
import XCTest
@testable import CbarDuo

@MainActor
final class SettingsWindowTests: XCTestCase {
    func testWindowKeepsItsGlassAndStaysResizableWhenThePolicyIsReapplied() {
        let window = SettingsPresenter.makeWindow()
        defer { window.contentView = nil; window.close() }
        var minimums: [NSSize] = []
        for _ in 0..<3 {
            SettingsWindowPolicy.configure(window)
            minimums.append(window.contentMinSize)
            XCTAssertTrue(window.styleMask.isSuperset(of: [.resizable, .miniaturizable, .closable, .fullSizeContentView]))
            XCTAssertEqual(window.titleVisibility, .hidden)
            XCTAssertFalse(window.isOpaque)
        }
        // AppKit adds the title bar to the height; that must not add up.
        XCTAssertEqual(Set(minimums.map(\.height)).count, 1)
        XCTAssertEqual(minimums[0].width, SettingsPresenter.minimumSize.width)
        XCTAssertGreaterThanOrEqual(minimums[0].height, SettingsPresenter.minimumSize.height)
    }

    /// Glass with corners of its own makes the window's border jagged.
    func testMacOSRoundsTheWindowNotTheGlass() throws {
        guard #available(macOS 26, *) else { throw XCTSkip("no glass before macOS 26") }
        let window = SettingsPresenter.makeWindow()
        defer { window.contentView = nil; window.close() }
        XCTAssertEqual(try XCTUnwrap(window.contentView as? NSGlassEffectView).cornerRadius, 0)
    }

    /// A dark window gets a black outline from macOS; only its content may be dark.
    func testDarkModeDarkensTheContentButNotTheFrame() throws {
        guard #available(macOS 26, *) else { throw XCTSkip("no glass before macOS 26") }
        let saved = NSApp.appearance
        defer { NSApp.appearance = saved }
        for name in [NSAppearance.Name.darkAqua, .aqua] {
            NSApp.appearance = NSAppearance(named: name)
            let window = SettingsPresenter.makeWindow()
            XCTAssertEqual(window.effectiveAppearance.name, .aqua)
            XCTAssertEqual(window.contentView?.effectiveAppearance.name, name)
            window.contentView = nil
            window.close()
        }
    }

    /// Switching System/Light/Dark while the window is open.
    func testOpenWindowFollowsAnAppearanceChange() async throws {
        guard #available(macOS 26, *) else { throw XCTSkip("no glass before macOS 26") }
        let saved = NSApp.appearance
        NSApp.appearance = NSAppearance(named: .aqua)
        let window = SettingsPresenter.makeWindow()
        defer { window.contentView = nil; window.close(); NSApp.appearance = saved }
        NSApp.appearance = NSAppearance(named: .darkAqua)
        for _ in 0..<20 where window.contentView?.effectiveAppearance.name != .darkAqua { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(window.contentView?.effectiveAppearance.name, .darkAqua)
        XCTAssertEqual(window.effectiveAppearance.name, .aqua)
    }

    /// macOS can hold on to the view of a closed window; nothing may stay in it.
    func testClosedWindowKeepsNothingInMemory() throws {
        func everything(in view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + everything(in: $0) } }
        for page in SettingsPage.allCases {
            let window = SettingsPresenter.makeWindow(initialPage: page)
            let content = try XCTUnwrap(window.contentView)
            content.layoutSubtreeIfNeeded()
            let settings = try XCTUnwrap(everything(in: content).first { $0 is any SettingsContents })
            XCTAssertFalse(settings.subviews.isEmpty, page.rawValue)
            window.close()
            window.contentView = nil
            XCTAssertTrue(settings.subviews.isEmpty, page.rawValue)
        }
    }

    func testPolicyLeavesOtherWindowsOpaque() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        SettingsWindowPolicy.configure(window)
        XCTAssertTrue(window.isOpaque)
        XCTAssertNil(window.toolbar)
        window.close()
    }

    func testEveryPageFitsTheSmallestWindow() {
        for page in SettingsPage.allCases {
            let window = SettingsPresenter.makeWindow(initialPage: page)
            window.setContentSize(SettingsPresenter.minimumSize)
            window.contentView?.layoutSubtreeIfNeeded()
            XCTAssertEqual(window.contentView?.frame.size, SettingsPresenter.minimumSize, "\(page)")
            XCTAssertFalse(page.subtitle.isEmpty)
            window.contentView = nil
            window.close()
        }
    }

    /// The window is rebuilt each time it opens, so a closed one must not stay in memory.
    func testClosedWindowIsFreed() async throws {
        weak var content: NSView?
        weak var closed: NSWindow?
        autoreleasepool {
            let window = SettingsPresenter.makeWindow()
            window.contentView?.layoutSubtreeIfNeeded()
            content = window.contentView
            closed = window
            XCTAssertNotNil(content)
            window.close()
            window.contentView = nil
        }
        for _ in 0..<40 where content != nil || closed != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNil(content)
        XCTAssertNil(closed)
    }

    func testCardsStackInOneColumnUntilThereIsRoomForTwo() {
        let items: [(fullWidth: Bool, height: (CGFloat) -> CGFloat)] = [
            (false, { _ in 200 }), (false, { _ in 50 }), (false, { _ in 60 }), (true, { _ in 40 }),
        ]
        let narrow = SettingsCardGrid.arrange(width: 500, items: items)
        XCTAssertEqual(narrow.map(\.minX), [0, 0, 0, 0])
        XCTAssertEqual(narrow.map(\.minY), [0, 216, 282, 358])

        let wide = SettingsCardGrid.arrange(width: 916, items: items)
        XCTAssertEqual(wide.map(\.width), [450, 450, 450, 916])
        // Each card goes to the shorter column; the full-width one goes below both.
        XCTAssertEqual(wide.map(\.minX), [0, 466, 466, 0])
        XCTAssertEqual(wide.map(\.minY), [0, 0, 66, 216])
    }
}
