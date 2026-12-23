import AppKit
import CoreAudio
import SwiftUI
import XCTest
@testable import CbarDuo

final class MicMuteTests: XCTestCase {
    private func microphone(_ level: Double?, muted: Bool = false, settable: Bool = true, muteSettable: Bool = true) -> OutputVolumeStatus {
        OutputVolumeStatus(level: level, isMuted: muted, isSettable: settable, isMuteSettable: muteSettable)
    }

    func testDevicesOwnMuteLeavesTheLevelAlone() {
        XCTAssertEqual(MicMutePlan.make(muted: true, microphone: microphone(0.7), levelBefore: nil), MicMutePlan(mute: true))
        XCTAssertEqual(MicMutePlan.make(muted: false, microphone: microphone(0.7, muted: true), levelBefore: 0.7), MicMutePlan(mute: false))
    }

    func testMicrophoneWithoutAMuteUsesItsLevel() {
        XCTAssertEqual(MicMutePlan.make(muted: true, microphone: microphone(0.7, muteSettable: false), levelBefore: nil), MicMutePlan(level: 0))
        XCTAssertEqual(MicMutePlan.make(muted: false, microphone: microphone(0, muteSettable: false), levelBefore: 0.7), MicMutePlan(level: 0.7))
    }

    func testUnmutingNeverLeavesTheLevelAtZero() {
        for before in [nil, 0] as [Double?] {
            XCTAssertEqual(
                MicMutePlan.make(muted: false, microphone: microphone(0, muted: true), levelBefore: before),
                MicMutePlan(mute: false, level: MicMutePlan.fallbackLevel)
            )
        }
    }

    func testMicrophoneWithOnlyAMuteOrNothing() {
        XCTAssertEqual(MicMutePlan.make(muted: true, microphone: microphone(nil, settable: false), levelBefore: nil), MicMutePlan(mute: true))
        XCTAssertNil(MicMutePlan.make(muted: true, microphone: microphone(nil, settable: false, muteSettable: false), levelBefore: nil))
    }

    func testSilentCoversMuteAndZero() {
        XCTAssertTrue(microphone(0.7, muted: true).isSilent)
        XCTAssertTrue(microphone(0).isSilent)
        XCTAssertFalse(microphone(0.7).isSilent)
        XCTAssertFalse(microphone(nil, settable: false).isSilent)
    }

    /// Clicks 12 points in from the left, where the glyph is in both layouts.
    @MainActor
    private func clickGlyph(_ microphone: OutputVolumeStatus) async throws -> (mutes: [Bool], levels: [Double]) {
        var mutes: [Bool] = [], levels: [Double] = []
        let host = NSHostingView(rootView: MicLevelRow(
            microphone: microphone,
            onSetVolume: { levels.append($0) },
            onSetMuted: { mutes.append($0) }
        ).frame(width: 270))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // SwiftUI buttons only answer in a window that is on screen; this one
        // is outside every display.
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: 12, y: host.bounds.midY), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0
            )))
            try await Task.sleep(for: .milliseconds(50))
        }
        window.contentView = nil
        window.close()
        return (mutes, levels)
    }

    @MainActor
    func testClickingTheGlyphMutesWithoutMovingTheLevel() async throws {
        let cases: [(OutputVolumeStatus, Bool)] = [
            (microphone(0.6), true),
            (microphone(0.6, muted: true), false),
            (microphone(0), false),
            (microphone(nil, settable: false), true),
        ]
        for (state, expected) in cases {
            let clicked = try await clickGlyph(state)
            XCTAssertEqual(clicked.mutes, [expected], "\(state)")
            XCTAssertEqual(clicked.levels, [], "\(state)")
        }
    }

    /// How much clearly red there is in the icon's lower part, where only the bar is.
    @MainActor
    private func redPixels(volume: Double?, microphone: OutputVolumeStatus, style: IndicatorBarStyle, fill: IndicatorBarFill, scheme: ColorScheme = .dark) throws -> Int {
        let saved = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        UserDefaults.standard.setVolatileDomain(
            saved.merging([PreferenceKeys.barStyle: style.rawValue, PreferenceKeys.barFill: fill.rawValue]) { $1 },
            forName: UserDefaults.argumentDomain
        )
        var status = SettingsView.sampleStatus
        status.audio.volume = OutputVolumeStatus(level: volume, isMuted: false, isSettable: true)
        status.audio.inputVolume = microphone
        let renderer = ImageRenderer(content: DuoGlyphView(status: status, metrics: DuoGlyphMetrics.standard.sized(44), animationsEnabled: false)
            .background(scheme == .dark ? Color.black : .white)
            .environment(\.colorScheme, scheme))
        renderer.scale = 2
        let image = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        var count = 0
        for y in image.pixelsHigh * 2 / 3..<image.pixelsHigh {
            for x in 0..<image.pixelsWide {
                guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.redComponent > 0.3, color.redComponent > color.greenComponent * 1.5, color.redComponent > color.blueComponent * 1.5 { count += 1 }
            }
        }
        return count
    }

    @MainActor
    func testBottomDotsAreRedOnlyWhileTheMicrophoneIsMuted() throws {
        for style in IndicatorBarStyle.allCases {
            for fill in IndicatorBarFill.allCases {
                // Also with the sound off or unknown, when no dot is lit.
                let volumes: [Double?] = [0.6, 0, nil]
                for volume in volumes {
                    let muted = try redPixels(volume: volume, microphone: microphone(0.7, muted: true), style: style, fill: fill)
                    let live = try redPixels(volume: volume, microphone: microphone(0.7), style: style, fill: fill)
                    let name = "\(style) \(fill) \(String(describing: volume))"
                    XCTAssertGreaterThan(muted, 20, name)
                    XCTAssertEqual(live, 0, name)
                }
            }
        }
        // Turned all the way down counts as muted, as in the Mic tab; no microphone doesn't.
        XCTAssertGreaterThan(try redPixels(volume: 0.6, microphone: microphone(0), style: .dotted, fill: .classic), 20)
        XCTAssertEqual(try redPixels(volume: 0.6, microphone: .unavailable, style: .dotted, fill: .classic), 0)
        XCTAssertGreaterThan(try redPixels(volume: 0.6, microphone: microphone(0.7, muted: true), style: .dotted, fill: .classic, scheme: .light), 20)
    }

    @MainActor
    func testRenderMicTab() throws {
        let savedTab = UserDefaults.standard.string(forKey: PreferenceKeys.popoverTab)
        defer { UserDefaults.standard.set(savedTab, forKey: PreferenceKeys.popoverTab) }
        let states: [(String, OutputVolumeStatus)] = [
            ("live", microphone(0.6)),
            ("muted", microphone(0.6, muted: true)),
            ("mute-only", microphone(nil, muted: true, settable: false)),
        ]
        for (name, state) in states {
            let store = SystemStatusStore(startServices: false)
            var audio = DebugAudioDeviceState.builtIn.status
            let input = AudioDeviceStatus(uid: "mic", name: "MacBook Air Microphone", transport: .builtIn, isAlive: true)
            audio.defaultInput = input
            audio.availableInputs = [input]
            audio.inputVolume = state
            store.applyDebugAudioStatus(audio)
            let view = NSHostingView(rootView: StatusPopoverView(statusStore: store, initialTab: .mic, onClose: {})
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, .dark))
            view.appearance = NSAppearance(named: .darkAqua)
            view.frame = NSRect(origin: .zero, size: view.fittingSize)
            view.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            try png.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("CbarDuo-Mic-\(name).png"))
            XCTAssertGreaterThan(png.count, 1_000)
        }
    }
}
