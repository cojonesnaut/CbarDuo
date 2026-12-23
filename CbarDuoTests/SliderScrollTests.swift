import AppKit
import SwiftUI
import XCTest
@testable import CbarDuo

final class SliderScrollTrackerTests: XCTestCase {
    private var tracker = SliderScrollTracker()

    override func setUp() { tracker = SliderScrollTracker() }

    func testTrackpadScrollStartedOnTheSliderMovesIt() {
        XCTAssertEqual(tracker.handle(.init(deltaY: 0, phase: .began), isInside: true), .consume)
        XCTAssertEqual(tracker.handle(.init(deltaY: 12, phase: .changed), isInside: true), .adjust(0.1))
        XCTAssertEqual(tracker.handle(.init(deltaY: -12, phase: .changed), isInside: true), .adjust(-0.1))
    }

    func testListScrollCarryingASliderUnderThePointerNeverMovesIt() {
        XCTAssertEqual(tracker.handle(.init(deltaY: 5, phase: .began), isInside: false), .ignore)
        XCTAssertEqual(tracker.handle(.init(deltaY: 40, phase: .changed), isInside: true), .ignore)
        XCTAssertEqual(tracker.handle(.init(deltaY: 0, phase: .ended), isInside: true), .ignore)
        XCTAssertEqual(tracker.handle(.init(deltaY: 90, momentumPhase: .changed), isInside: true), .ignore)
    }

    func testMomentumIsSwallowedWithoutMovingTheLevel() {
        _ = tracker.handle(.init(deltaY: 5, phase: .began), isInside: true)
        _ = tracker.handle(.init(deltaY: 0, phase: .ended), isInside: true)
        XCTAssertEqual(tracker.handle(.init(deltaY: 90, momentumPhase: .changed), isInside: true), .consume)
    }

    func testUpIsLouderWithAndWithoutNaturalScrolling() {
        XCTAssertEqual(tracker.handle(.init(deltaY: 1, isPrecise: false, timestamp: 10), isInside: true), .adjust(1.0 / 12))
        XCTAssertEqual(
            tracker.handle(.init(deltaY: -1, isPrecise: false, isInverted: true, timestamp: 11), isInside: true),
            .adjust(1.0 / 12)
        )
    }

    func testAcceleratedWheelStepIsCapped() {
        XCTAssertEqual(tracker.handle(.init(deltaY: 30, isPrecise: false, timestamp: 10), isInside: true), .adjust(0.1))
        XCTAssertEqual(tracker.handle(.init(deltaY: -30, isPrecise: false, timestamp: 11), isInside: true), .adjust(-0.1))
    }

    func testWheelListScrollMustPauseBeforeItMovesASlider() {
        XCTAssertEqual(tracker.handle(.init(deltaY: 1, isPrecise: false, timestamp: 10), isInside: false), .ignore)
        XCTAssertEqual(tracker.handle(.init(deltaY: 1, isPrecise: false, timestamp: 10.1), isInside: true), .ignore)
        XCTAssertEqual(tracker.handle(.init(deltaY: 1, isPrecise: false, timestamp: 10.3), isInside: true), .ignore)
        XCTAssertEqual(tracker.handle(.init(deltaY: 1, isPrecise: false, timestamp: 10.6), isInside: true), .adjust(1.0 / 12))
    }
}

/// Sends scroll events to the slider as it is really hosted in a window.
@MainActor
final class FaderSliderScrollTests: XCTestCase {
    private final class Model: ObservableObject {
        @Published var level = 0.5
        @Published var isEnabled = true
        var edits: [Bool] = []
    }

    private struct Host: View {
        @ObservedObject var model: Model

        var body: some View {
            FaderSlider(
                level: model.level,
                symbol: "speaker.fill",
                onChange: { model.level = $0 },
                onEditingChanged: { model.edits.append($0) }
            )
            .disabled(!model.isEnabled)
            .frame(width: 200)
            .padding(20)
        }
    }

    private final class FakeScroll: NSEvent {
        var fakeWindow: NSWindow?
        var location = NSPoint.zero
        var delta: CGFloat = 0
        var fakePhase: NSEvent.Phase = []
        override var window: NSWindow? { fakeWindow }
        override var locationInWindow: NSPoint { location }
        override var scrollingDeltaY: CGFloat { delta }
        override var hasPreciseScrollingDeltas: Bool { true }
        override var isDirectionInvertedFromDevice: Bool { false }
        override var phase: NSEvent.Phase { fakePhase }
        override var momentumPhase: NSEvent.Phase { [] }
        override var timestamp: TimeInterval { 0 }
    }

    private var model: Model!
    private var window: NSWindow!
    private var reader: SliderScrollReader.ReaderView!

    override func setUp() async throws {
        model = Model()
        let host = NSHostingView(rootView: Host(model: model))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        reader = try XCTUnwrap(find(in: host))
    }

    override func tearDown() async throws {
        window.contentView = nil
        window = nil
    }

    private func find(in view: NSView) -> SliderScrollReader.ReaderView? {
        (view as? SliderScrollReader.ReaderView) ?? view.subviews.lazy.compactMap { self.find(in: $0) }.first
    }

    private func scroll(_ delta: CGFloat, phase: NSEvent.Phase, inside: Bool = true) -> Bool {
        let event = FakeScroll()
        event.fakeWindow = window
        event.location = inside ? reader.convert(NSPoint(x: reader.bounds.midX, y: reader.bounds.midY), to: nil) : .zero
        event.delta = delta
        event.fakePhase = phase
        return reader.handle(event)
    }

    private func settle(_ milliseconds: Int) async throws {
        try await Task.sleep(for: .milliseconds(milliseconds))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    func testScrollIsOneInteraction() async throws {
        XCTAssertTrue(scroll(0, phase: .began))
        XCTAssertTrue(scroll(12, phase: .changed))
        XCTAssertTrue(scroll(12, phase: .changed))
        XCTAssertEqual(model.level, 0.7, accuracy: 0.0001)
        XCTAssertEqual(model.edits, [true])
        try await settle(500)
        XCTAssertEqual(model.edits, [true, false])
    }

    func testNextScrollStartsFromTheCurrentLevel() async throws {
        _ = scroll(12, phase: .began)
        try await settle(500)
        model.level = 0.2 // changed elsewhere, for example with the volume keys
        try await settle(50)
        _ = scroll(12, phase: .began)
        XCTAssertEqual(model.level, 0.3, accuracy: 0.0001)
        try await settle(500)
    }

    func testLevelStaysInRange() async throws {
        _ = scroll(1_000, phase: .began)
        XCTAssertEqual(model.level, 1)
        _ = scroll(-5_000, phase: .changed)
        XCTAssertEqual(model.level, 0)
        try await settle(500)
    }

    func testScrollOutsideOrOnADisabledSliderPassesThrough() async throws {
        XCTAssertFalse(scroll(12, phase: .began, inside: false))
        model.isEnabled = false
        try await settle(50)
        XCTAssertFalse(scroll(12, phase: .began))
        XCTAssertEqual(model.level, 0.5)
        XCTAssertEqual(model.edits, [])
    }

    func testSliderScrolledOutOfItsListIsNotHit() throws {
        let list = ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 150)
                Host(model: model)
            }
        }
        .frame(width: 260, height: 100)
        let host = NSHostingView(rootView: list.padding(.bottom, 200))
        host.frame = NSRect(x: 0, y: 0, width: 260, height: 300)
        window.setContentSize(host.frame.size)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        reader = try XCTUnwrap(find(in: host))
        XCTAssertTrue(host.bounds.contains(reader.convert(reader.bounds, to: host)), "in the window, below the list")
        XCTAssertFalse(scroll(12, phase: .began))
        XCTAssertEqual(model.level, 0.5)
    }

    func testReaderNeverTakesClicks() {
        XCTAssertNil(reader.hitTest(NSPoint(x: reader.frame.midX, y: reader.frame.midY)))
    }
}
