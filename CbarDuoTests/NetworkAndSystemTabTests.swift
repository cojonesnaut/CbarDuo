import SwiftUI
import XCTest
@testable import CbarDuo

final class NetworkAndSystemTabTests: XCTestCase {
    func testRateUsesKilobytesUntilAMegabyte() {
        XCTAssertTrue(NetworkRateFormatter.rate(0).hasPrefix("0 "), NetworkRateFormatter.rate(0))
        XCTAssertTrue(NetworkRateFormatter.rate(640_000).contains("640"))
        XCTAssertTrue(NetworkRateFormatter.rate(640_000).contains("KB/s"))
        let mega = NetworkRateFormatter.rate(2_400_000)
        XCTAssertTrue(mega.contains("2") && mega.contains("4") && mega.contains("MB/s"), mega)
    }

    func testMegabytesKeepOneDecimalLikeVorssaint() {
        let value = SystemFormat.bytes(UInt64(702.5 * 1_048_576))
        XCTAssertTrue(value.contains("702") && value.contains("5 MB"), value)
        XCTAssertFalse(SystemFormat.bytes(499 * 1_048_576).contains(","))
    }

    func testIPv4LookupForLoopback() {
        XCTAssertEqual(NetworkTrafficMonitor.ipv4Address(for: "lo0"), "127.0.0.1")
    }

    @MainActor
    func testRenderNetworkAndSystemTabs() throws {
        // Live readings for the System tab (temperatures, usage, memory).
        SystemTabMonitor.shared.viewAppeared()
        SystemTabMonitor.shared.wantsProcesses = true
        RunLoop.main.run(until: Date().addingTimeInterval(3.5))
        defer {
            SystemTabMonitor.shared.wantsProcesses = false
            SystemTabMonitor.shared.viewDisappeared()
        }
        for tab in [PopoverTab.network, .system] {
            let store = SystemStatusStore(startServices: false)
            store.applyDebugBatteryLevel(.full)
            store.applyDebugNetworkState(.strong)
            let view = StatusPopoverView(statusStore: store, initialTab: tab, onClose: {})
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, .dark)
            let hostingView = NSHostingView(rootView: view)
            hostingView.appearance = NSAppearance(named: .darkAqua)
            hostingView.frame = NSRect(origin: .zero, size: hostingView.fittingSize)
            hostingView.layoutSubtreeIfNeeded()
            let representation = try XCTUnwrap(hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds))
            hostingView.cacheDisplay(in: hostingView.bounds, to: representation)
            let png = try XCTUnwrap(representation.representation(using: .png, properties: [:]))
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("CbarDuo-Tab-\(tab.rawValue).png")
            try png.write(to: url, options: .atomic)
            print("RENDERED \(url.path)")
        }
    }
}

final class GPUProcessSamplerTests: XCTestCase {
    func testCreatorStringParsesPid() {
        XCTAssertEqual(GPUProcessSampler.pid(fromCreator: "pid 437, WindowServer"), 437)
        XCTAssertNil(GPUProcessSampler.pid(fromCreator: "WindowServer"))
    }

    func testLiveGPUAppsAfterTwoSamples() {
        var sampler = GPUProcessSampler()
        XCTAssertNil(sampler.sample(), "first call only primes")
        Thread.sleep(forTimeInterval: 1.5)
        let apps = sampler.sample() ?? []
        print("LIVE GPU APPS \(apps.prefix(8).map { "\($0.name)=\(String(format: "%.1f", $0.percent))" })")
        XCTAssertFalse(GPUProcessSampler.gpuTimePerPid().isEmpty, "GPU clients should publish AppUsage")
        XCTAssertTrue(apps.allSatisfy { $0.percent >= 0 && $0.percent <= 100 })
    }
}
