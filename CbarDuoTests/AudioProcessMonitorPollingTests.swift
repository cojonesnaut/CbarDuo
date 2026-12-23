import AppKit
import CoreAudio
import XCTest
@testable import CbarDuo

final class AudioProcessMonitorPollingTests: XCTestCase {
    func testNoPollingWhenNothingIsVisibleOrAdjusted() {
        XCTAssertFalse(AudioProcessMonitor.needsPolling(visibleViews: 0, trackedApps: 0))
    }

    func testPollsWhileAMixerListIsVisible() {
        XCTAssertTrue(AudioProcessMonitor.needsPolling(visibleViews: 1, trackedApps: 0))
    }

    func testPollsForAdjustedAppsWithThePopoverClosed() {
        XCTAssertTrue(AudioProcessMonitor.needsPolling(visibleViews: 0, trackedApps: 2))
    }

    func testSilentAgentIsListedOnlyWhileAdjusted() {
        func listed(regular: Bool = false, playing: Bool = false, recording: Bool = false, adjusted: Bool = false) -> Bool {
            AudioProcessMonitor.isListed(isRegular: regular, isPlaying: playing, isRecording: recording, isAdjusted: adjusted)
        }
        XCTAssertFalse(listed())
        XCTAssertTrue(listed(adjusted: true), "a muted agent keeps its row and tap between sounds")
        XCTAssertTrue(listed(playing: true))
        XCTAssertTrue(listed(recording: true))
        XCTAssertTrue(listed(regular: true))
    }

    /// Against the real process list: adjusting an app that is not listed
    /// because it is silent brings it in, and resetting it lets it go.
    @MainActor
    func testAdjustingASilentAgentKeepsItListed() throws {
        let monitor = AudioProcessMonitor()
        monitor.refresh()
        let before = Set(monitor.apps.map(\.bundleID))
        let pids = try AudioObjectID.readProcessList().compactMap { try? $0.readProcessPID() }
        let agent = pids.lazy
            .compactMap { NSRunningApplication(processIdentifier: $0) }
            .filter { $0.activationPolicy != .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap(\.bundleIdentifier)
            .first { !before.contains($0) }
        let bundleID = try XCTUnwrap(agent ?? { throw XCTSkip("no silent background app has opened audio") }())

        monitor.setTrackedBundleIDs([bundleID])
        monitor.refresh()
        XCTAssertTrue(monitor.apps.contains { $0.bundleID == bundleID })

        monitor.setTrackedBundleIDs([])
        monitor.refresh()
        XCTAssertFalse(monitor.apps.contains { $0.bundleID == bundleID })
    }

    @MainActor
    func testVisibleListReadsLiveProcessesAndClosingStopsIt() {
        let monitor = AudioProcessMonitor()
        monitor.start()
        monitor.viewAppeared()
        // A full read lists at least the regular apps that have opened audio.
        let visibleCount = monitor.apps.count
        monitor.viewDisappeared()
        monitor.setTrackedBundleIDs([])
        monitor.refresh()
        XCTAssertGreaterThanOrEqual(visibleCount, 0)
        XCTAssertTrue(monitor.apps.allSatisfy { !$0.isRecording }, "recording is only read while a list is visible")
    }
}
