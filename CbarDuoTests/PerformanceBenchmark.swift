import AppKit
import SwiftUI
import XCTest
@testable import CbarDuo

/// What the popover, Settings and the widget's glass cost. Skipped unless
/// asked for; run it with `Scripts/benchmark.sh`, which builds it at release
/// speed. Reads the saved settings and changes none.
///
/// The test runner itself uses about 0.5% CPU, so compare with the "closed"
/// lines. "Whole Mac" includes every other app: repeat before believing a jump.
@MainActor
final class PerformanceBenchmark: XCTestCase {
    private static var store: SystemStatusStore!

    override func setUp() async throws {
        guard ProcessInfo.processInfo.environment["CBARDUO_BENCHMARK"] == "1" else {
            throw XCTSkip("Run Scripts/benchmark.sh")
        }
        guard Self.store == nil else { return }
        // What AppDelegate starts, without the menu bar icon.
        Self.store = SystemStatusStore()
        SettingsPresenter.statusStore = Self.store
        SystemTabMonitor.shared.startHistory()
        NetworkTrafficMonitor.shared.start()
        PowerMonitor.shared.start()
        HistoryClock.shared.start()
        report("space-saving memory: \(ProcessInfo.processInfo.environment["MallocSpaceEfficient"] ?? "off")")
    }

    override func tearDown() async throws {
        use([:])
    }

    func test1Popover() async throws {
        try await pause(3)
        try await measure("closed", 10)
        for tab in PopoverTab.allCases {
            use([PreferenceKeys.popoverTab: tab.rawValue])
            openPopover()
            try await pause(2)
            try await measure("popover, \(tab.rawValue)", 6)
            closePopover()
            try await pause(0.5)
        }
    }

    func test2Settings() async throws {
        try await measure("closed", 4)
        for page in SettingsPage.allCases {
            openSettings(page)
            try await pause(2)
            try await measure("Settings, \(page.rawValue)", 5)
            closeSettings()
            try await pause(0.3)
        }
    }

    /// What visiting Settings leaves behind once it is closed.
    func test3Memory() async throws {
        try await reportMemory("at rest")
        for visit in 1...4 {
            openSettings(.indicator)
            try await pause(1.5)
            closeSettings()
            if visit == 1 || visit == 4 { try await reportMemory("after \(visit) Settings visits") }
        }
    }

    /// The widget over a moving picture; over a still one it costs nothing.
    func test4WidgetGlass() async throws {
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let area = NSRect(x: screen.midX - 200, y: screen.midY - 200, width: 400, height: 400)
        let picture = panel(area, level: .floating)
        let view = NSView()
        view.wantsLayer = true
        picture.contentView = view
        let colors = CAGradientLayer()
        colors.frame = CGRect(x: -400, y: 0, width: 1200, height: 400)
        colors.colors = [NSColor.systemRed, .systemBlue, .systemGreen, .systemOrange].map(\.cgColor)
        colors.startPoint = CGPoint(x: 0, y: 0.5)
        colors.endPoint = CGPoint(x: 1, y: 0.5)
        view.layer?.masksToBounds = true
        view.layer?.addSublayer(colors)
        let motion = CABasicAnimation(keyPath: "position.x")
        motion.fromValue = 0
        motion.toValue = 400
        motion.duration = 2
        motion.autoreverses = true
        motion.repeatCount = .infinity
        colors.add(motion, forKey: "motion")

        let widget = panel(NSRect(x: area.midX - 68, y: area.midY - 79, width: 136, height: 158), level: .statusBar)
        widget.contentView = NSHostingView(rootView: DesktopWidgetView(statusStore: Self.store))
        picture.orderFrontRegardless()
        for _ in 1...2 {
            try await pause(0.7)
            try await measure("moving picture", 4)
            widget.orderFrontRegardless()
            try await pause(0.7)
            try await measure("moving picture and widget", 4)
            widget.orderOut(nil)
        }
        close(widget)
        close(picture)
    }

    // MARK: Windows

    private var anchor: NSWindow?
    private var popover: NSPopover?
    private var settings: NSWindow?

    private func openPopover() {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        let anchor = anchor ?? panel(NSRect(x: screen.maxX - 260, y: screen.maxY - 6, width: 30, height: 6), level: .statusBar)
        self.anchor = anchor
        anchor.orderFrontRegardless()
        let content = NSHostingController(rootView: StatusPopoverView(statusStore: Self.store, onClose: {}))
        content.sizingOptions = [.preferredContentSize]
        let popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.contentViewController = content
        guard let view = anchor.contentView else { return }
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        self.popover = popover
        PopoverPresentationState.shared.show()
        Self.store.setPopoverActive(true)
    }

    private func closePopover() {
        popover?.close()
        popover?.contentViewController = nil
        popover = nil
        anchor?.orderOut(nil)
        PopoverPresentationState.shared.hide()
        Self.store.setPopoverActive(false)
    }

    /// Pools of their own, so that a closed window is let go of right away, as
    /// in the app, and not when the test ends.
    private func openSettings(_ page: SettingsPage) {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        autoreleasepool {
            let window = SettingsPresenter.makeWindow(initialPage: page)
            // Away from the pointer: macOS holds on to the contents of a window
            // that closes under it, about 6 MB.
            let isPointerRight = NSEvent.mouseLocation.x > screen.midX
            window.setFrameOrigin(NSPoint(x: isPointerRight ? screen.minX : screen.maxX - window.frame.width, y: screen.minY))
            window.orderFrontRegardless()
            settings = window
        }
    }

    private func closeSettings() {
        autoreleasepool {
            settings.map(close)
            settings = nil
        }
    }

    private func panel(_ frame: NSRect, level: NSWindow.Level) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = level
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        return panel
    }

    private func close(_ window: NSWindow) {
        window.close()
        window.contentView = nil
    }

    // MARK: Measuring

    private struct Reading {
        let date = Date()
        /// Seconds, millijoules and a count, all since the process started.
        let cpu, energy, wakeups: Double
        let megabytes: Double
        /// Millijoules since the Mac started, for every app together.
        let graphics: Double

        @MainActor init() {
            var usage = rusage_info_v6()
            _ = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0) }
            }
            var timebase = mach_timebase_info_data_t()
            mach_timebase_info(&timebase)
            cpu = Double(usage.ri_user_time + usage.ri_system_time) * Double(timebase.numer) / Double(timebase.denom) / 1e9
            energy = Double(usage.ri_energy_nj) / 1e6
            wakeups = Double(usage.ri_interrupt_wkups)
            megabytes = Double(usage.ri_phys_footprint) / 1_048_576
            graphics = GraphicsEnergy.shared?.read() ?? 0
        }
    }

    private func measure(_ label: String, _ seconds: Double) async throws {
        let start = Reading()
        try await pause(seconds)
        let end = Reading()
        let time = end.date.timeIntervalSince(start.date)
        report(String(
            format: "%@ | CPU %.2f%%, %.2f mW, %.1f wakeups/s, %.1f MB | whole Mac: GPU %.0f mW", padded(label),
            (end.cpu - start.cpu) / time * 100, (end.energy - start.energy) / time, (end.wakeups - start.wakeups) / time,
            end.megabytes, (end.graphics - start.graphics) / time
        ))
    }

    private func reportMemory(_ label: String) async throws {
        try await pause(2)
        malloc_zone_pressure_relief(nil, 0)
        try await pause(1)
        var heap = malloc_statistics_t()
        malloc_zone_statistics(nil, &heap)
        report(String(format: "%@ | %.1f MB, %.1f of it in use", padded(label), Reading().megabytes, Double(heap.size_in_use) / 1_048_576))
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    private func use(_ settings: [String: Any]) {
        UserDefaults.standard.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
    }

    private func padded(_ label: String) -> String { label.padding(toLength: 26, withPad: " ", startingAt: 0) }
    private func report(_ line: String) { print("BENCHMARK", line) }
}

/// The chip's own counter for graphics energy, which has no public interface.
private final class GraphicsEnergy {
    static let shared = GraphicsEnergy()

    private typealias Copy = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    private typealias Subscribe = @convention(c) (UnsafeMutableRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?) -> Unmanaged<CFTypeRef>?
    private typealias Sample = @convention(c) (CFTypeRef, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Value = @convention(c) (CFDictionary, Int32) -> Int64
    private typealias Name = @convention(c) (CFDictionary) -> Unmanaged<CFString>?

    private let subscription: CFTypeRef
    private let channels: CFMutableDictionary
    private let sample: Sample
    private let value: Value
    private let name: Name

    private init?() {
        let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW)
        func find<T>(_ symbol: String, _ type: T.Type) -> T? { dlsym(library, symbol).map { unsafeBitCast($0, to: type) } }
        guard let copy = find("IOReportCopyChannelsInGroup", Copy.self),
              let subscribe = find("IOReportCreateSubscription", Subscribe.self),
              let sample = find("IOReportCreateSamples", Sample.self),
              let value = find("IOReportSimpleGetIntegerValue", Value.self),
              let name = find("IOReportChannelGetChannelName", Name.self),
              let wanted = copy("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue()
        else { return nil }
        var given: Unmanaged<CFMutableDictionary>?
        guard let subscription = subscribe(nil, wanted, &given, 0, nil)?.takeRetainedValue(),
              let channels = given?.takeUnretainedValue()
        else { return nil }
        self.subscription = subscription
        self.channels = channels
        self.sample = sample
        self.value = value
        self.name = name
    }

    /// Millijoules; the counter is in nanojoules.
    func read() -> Double {
        let all = sample(subscription, channels, nil)?.takeRetainedValue() as? [String: Any]
        let graphics = (all?["IOReportChannels"] as? [CFDictionary])?.first { name($0)?.takeUnretainedValue() as String? == "GPU Energy" }
        return graphics.map { Double(value($0, 0)) / 1e6 } ?? 0
    }
}
