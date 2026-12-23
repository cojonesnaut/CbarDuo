import AppKit
import SwiftUI

/// Decides which scroll events move a slider and by how much.
///
/// A slider may sit in a scrolling list, which can carry it under the pointer
/// in the middle of a scroll. Only a scroll that starts on the slider moves it;
/// the rest of a list scroll never turns into a volume change.
struct SliderScrollTracker {
    struct Scroll {
        var deltaY: Double
        /// Trackpads and Magic Mouse report points, wheels report lines.
        var isPrecise = true
        /// Natural scrolling is on, so `deltaY` is opposite to the movement.
        var isInverted = false
        var phase: NSEvent.Phase = []
        var momentumPhase: NSEvent.Phase = []
        var timestamp: TimeInterval = 0
    }

    enum Outcome: Equatable {
        /// Someone else's scroll: let it through.
        case ignore
        /// Part of a scroll on this slider that changes nothing.
        case consume
        /// Move the level by this much (up is louder).
        case adjust(Double)
    }

    /// Wheels have no gesture phases, so a pause separates two scrolls.
    static let wheelPause: TimeInterval = 0.25
    static let maxWheelStep = 0.1

    private var ownsGesture = false
    private var lastWheelElsewhere = -TimeInterval.infinity

    mutating func handle(_ scroll: Scroll, isInside: Bool) -> Outcome {
        // After the fingers lift, the level stays where they left it.
        if !scroll.momentumPhase.isEmpty { return ownsGesture ? .consume : .ignore }

        if !scroll.phase.isEmpty {
            if !scroll.phase.isDisjoint(with: [.mayBegin, .began]) { ownsGesture = isInside }
            return ownsGesture ? outcome(for: scroll) : .ignore
        }

        guard isInside, scroll.timestamp - lastWheelElsewhere > Self.wheelPause else {
            lastWheelElsewhere = scroll.timestamp
            return .ignore
        }
        return outcome(for: scroll)
    }

    private func outcome(for scroll: Scroll) -> Outcome {
        guard scroll.deltaY != 0 else { return .consume }
        let up = scroll.isInverted ? -scroll.deltaY : scroll.deltaY
        // Wheel acceleration can report many lines at once; cap each step.
        return .adjust(scroll.isPrecise ? up / 120 : min(max(up / 12, -Self.maxWheelStep), Self.maxWheelStep))
    }
}

/// Reports scrolling over the area it backs, without taking clicks.
struct SliderScrollReader: NSViewRepresentable {
    /// Nil while the slider can't be changed: scrolling then passes through.
    let onScroll: ((Double) -> Void)?

    func makeNSView(context: Context) -> ReaderView { ReaderView() }

    func updateNSView(_ view: ReaderView, context: Context) { view.onScroll = onScroll }

    static func dismantleNSView(_ view: ReaderView, coordinator: ()) { view.stop() }

    final class ReaderView: NSView {
        var onScroll: ((Double) -> Void)?
        private var tracker = SliderScrollTracker()
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self else { return event }
                return handle(event) ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// Whether the event was this slider's.
        func handle(_ event: NSEvent) -> Bool {
            // visibleRect alone reaches past the bounds of a view that doesn't
            // clip; it is here to leave out what a list has scrolled away.
            let isInside = onScroll != nil && window != nil && event.window === window
                && bounds.intersection(visibleRect).contains(convert(event.locationInWindow, from: nil))
            let outcome = tracker.handle(
                .init(
                    deltaY: event.scrollingDeltaY,
                    isPrecise: event.hasPreciseScrollingDeltas,
                    isInverted: event.isDirectionInvertedFromDevice,
                    phase: event.phase,
                    momentumPhase: event.momentumPhase,
                    timestamp: event.timestamp
                ),
                isInside: isInside
            )
            switch outcome {
            case .ignore: return false
            case .consume: return true
            case let .adjust(delta):
                onScroll?(delta)
                return true
            }
        }
    }
}
