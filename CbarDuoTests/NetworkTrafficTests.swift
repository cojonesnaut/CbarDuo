import XCTest
@testable import CbarDuo

final class TrafficMeterTests: XCTestCase {
    func testAddsUpAndGivesTheSpeedBetweenReadings() {
        var meter = TrafficMeter()
        meter.add(TrafficBytes(received: 5_000, sent: 100), at: 10)
        XCTAssertNil(meter.rate, "one reading says nothing about speed")
        XCTAssertEqual(meter.total, TrafficBytes(), "what came before doesn't count")
        meter.add(TrafficBytes(received: 9_000, sent: 300), at: 12)
        XCTAssertEqual(meter.rate, NetworkSpeed(downloadBytesPerSecond: 2_000, uploadBytesPerSecond: 100))
        XCTAssertEqual(meter.total, TrafficBytes(received: 4_000, sent: 200))
    }

    func testReadingsTooCloseTogetherLoseNothing() {
        var meter = TrafficMeter()
        meter.add(TrafficBytes(received: 0, sent: 0), at: 0)
        meter.add(TrafficBytes(received: 1_000, sent: 0), at: 1)
        meter.add(TrafficBytes(received: 1_500, sent: 0), at: 1.01)
        XCTAssertEqual(meter.rate?.downloadBytesPerSecond, 1_000)
        meter.add(TrafficBytes(received: 2_000, sent: 0), at: 2)
        XCTAssertEqual(meter.total.received, 2_000)
    }

    func testKeepsTheTotalAcrossConnections() {
        var meter = TrafficMeter()
        meter.add(TrafficBytes(received: 100, sent: 0), at: 0)
        meter.add(TrafficBytes(received: 600, sent: 0), at: 1)
        meter.pause()
        XCTAssertNil(meter.rate)
        meter.add(TrafficBytes(received: 9_000_000, sent: 0), at: 2)
        meter.add(TrafficBytes(received: 9_000_300, sent: 0), at: 3)
        XCTAssertEqual(meter.total.received, 800)
    }

    func testACounterThatStartsOverCountsAsNothing() {
        var meter = TrafficMeter()
        meter.add(TrafficBytes(received: 4_000_000_000, sent: 50), at: 0)
        meter.add(TrafficBytes(received: 10, sent: 80), at: 1)
        XCTAssertEqual(meter.total, TrafficBytes(received: 0, sent: 30))
        meter.add(TrafficBytes(received: 25, sent: 80), at: 2)
        XCTAssertEqual(meter.total, TrafficBytes(received: 15, sent: 30))
    }

    func testReadsARealInterface() {
        XCTAssertNotNil(TrafficBytes(interface: "lo0"))
        XCTAssertNil(TrafficBytes(interface: "nothere9"))
    }
}

final class AppTrafficTests: XCTestCase {
    private let sample = """
    ,bytes_in,bytes_out,
    launchd.1,0,0,
    tcp4 127.0.0.1:8021<->*:*,,,
    Helper, Inc. (GPU).500,700,60,
    tcp4 192.168.1.20:5000<->1.2.3.4:443,600,50,
    tcp6 fe80::1%en0.5001<->fe80::2%en0.443,100,10,
    tcp6 ::1.5002<->::1.9000,7777,7777,
    """

    func testParsesProcessesAndTheirConnections() {
        let connections = ConnectionList.parse(sample)
        XCTAssertEqual(connections.map(\.pid), [1, 500, 500, 500])
        XCTAssertEqual(connections.last?.process, "Helper, Inc. (GPU)")
        XCTAssertEqual(connections[1].bytes, TrafficBytes(received: 600, sent: 50))
        XCTAssertEqual(connections[0].bytes, TrafficBytes())
        XCTAssertEqual(ConnectionList.parse("").count, 0)
    }

    func testLeavesOutWhatStaysOnThisMac() {
        let kept = ConnectionList.creditingApps(in: ConnectionList.parse(sample), own: 42)
        XCTAssertEqual(kept.map(\.pid), [500, 500])
        XCTAssertEqual(kept.map(\.bytes.received), [600, 100])
    }

    func testSitesOpenedWithDPICountForTheirApp() {
        let connections = ConnectionList.parse("""
        CbarDuo.42,900,950,
        tcp4 127.0.0.1:63629<->127.0.0.1:58924,20,800,
        tcp4 127.0.0.1:63629<->*:*,,,
        tcp4 192.168.1.20:60830<->1.2.3.4:443,790,30,
        Discord.88,800,20,
        tcp4 127.0.0.1:58924<->127.0.0.1:63629,800,20,
        tcp4 127.0.0.1:58925<->127.0.0.1:7000,5,5,
        """)
        let kept = ConnectionList.creditingApps(in: connections, own: 42)
        XCTAssertEqual(kept.filter { !$0.isRelay }.map(\.pid), [88])
        XCTAssertEqual(kept.last?.bytes, TrafficBytes(received: 800, sent: 20))
        XCTAssertEqual(kept.filter(\.isRelay).map(\.bytes.received), [790])
    }

    /// The app hangs up first, and CbarDuo's connection to the site stays open
    /// a little longer: that is not a new download.
    func testAConnectionLeftOverFromDPIDoesNotCountForCbarDuo() throws {
        let listening = "CbarDuo.42,0,0,\ntcp4 127.0.0.1:63629<->*:*,,,\n"
        let site = "tcp4 192.168.1.20:60830<->1.2.3.4:443,"
        let looks = [
            listening,
            listening + "tcp4 127.0.0.1:63629<->127.0.0.1:58924,20,6000000,\n" + site + "6000000,20,\n"
                + "Discord.88,0,0,\ntcp4 127.0.0.1:58924<->127.0.0.1:63629,6000000,20,\n",
            listening + site + "6000100,20,\n"
        ]
        var meter = AppTrafficMeter()
        var last: [AppTraffic]?
        for (time, text) in looks.enumerated() {
            last = update(&meter, ConnectionList.creditingApps(in: ConnectionList.parse(text), own: 42), at: Double(time))
        }
        let apps = try XCTUnwrap(last)
        XCTAssertEqual(apps.first { $0.pid == 42 }?.speed.downloadBytesPerSecond, 100, "only what came afterwards")
        XCTAssertEqual(apps.first { $0.pid == 88 }?.speed, .zero)
    }

    func testCbarDuoIsListedForWhatItDownloadsItself() {
        let connections = ConnectionList.parse("""
        CbarDuo.42,900,30,
        tcp4 127.0.0.1:63629<->*:*,,,
        tcp4 192.168.1.20:60830<->1.2.3.4:443,900,30,
        """)
        XCTAssertEqual(ConnectionList.creditingApps(in: connections, own: 42).map(\.bytes.received), [900])
    }

    private func connection(_ pid: pid_t, _ name: String, _ received: UInt64, _ sent: UInt64 = 0) -> ConnectionList.Connection {
        .init(pid: pid, name: name, bytes: TrafficBytes(received: received, sent: sent))
    }

    private func update(_ meter: inout AppTrafficMeter, _ connections: [ConnectionList.Connection], at time: TimeInterval) -> [AppTraffic]? {
        // 11 is a helper of 10.
        meter.update(connections, at: time, owner: { $0 == 11 ? 10 : $0 }, name: { pid, _ in "app \(pid)" })
    }

    func testGivesEachAppItsSpeedWithItsHelpers() throws {
        var meter = AppTrafficMeter()
        XCTAssertNil(update(&meter, [connection(10, "a", 1_000), connection(11, "b", 500), connection(20, "c", 9_000)], at: 0))
        let apps = try XCTUnwrap(update(&meter, [
            connection(10, "a", 3_000, 200), connection(11, "b", 1_500), connection(20, "c", 9_000), connection(30, "new", 400)
        ], at: 2))
        XCTAssertEqual(apps.map(\.name), ["app 10", "app 30"], "20 moved nothing")
        XCTAssertEqual(apps[0].speed, NetworkSpeed(downloadBytesPerSecond: 1_500, uploadBytesPerSecond: 100))
        XCTAssertEqual(apps[1].speed.downloadBytesPerSecond, 200)
    }

    func testAppsStayListedAndClosedConnectionsAreNotNegative() throws {
        var meter = AppTrafficMeter()
        _ = update(&meter, [connection(10, "a", 0), connection(20, "c", 0)], at: 0)
        _ = update(&meter, [connection(10, "a", 5_000), connection(20, "c", 100)], at: 1)
        let apps = try XCTUnwrap(update(&meter, [connection(20, "c", 200)], at: 2))
        XCTAssertEqual(apps.map(\.pid), [20, 10], "the busy one first, the quiet one still there")
        XCTAssertEqual(apps[1].speed, .zero)
    }

    func testAsksThisMac() async throws {
        let connections = await ConnectionList.current()
        XCTAssertFalse(try XCTUnwrap(connections).isEmpty, "nettop's output has changed")
    }
}

/// Follows the format locale, so only what every language shares is checked.
final class NetworkRateFormatterTests: XCTestCase {
    func testUnitsFollowTheSize() {
        XCTAssertEqual(NetworkRateFormatter.rate(0), localized("%@ B/s", "0"))
        XCTAssertEqual(NetworkRateFormatter.rate(-5), localized("%@ B/s", "0"))
        XCTAssertEqual(NetworkRateFormatter.rate(999), localized("%@ B/s", "999"))
        XCTAssertEqual(NetworkRateFormatter.rate(999.7), localized("%@ KB/s", "1"))
    }

    func testBitsAreEightTimesAsMany() {
        XCTAssertEqual(NetworkRateFormatter.rate(100, inBits: true), localized("%@ b/s", "800"))
        XCTAssertEqual(NetworkRateFormatter.rate(2_000, inBits: true), localized("%@ Kb/s", "16"))
        XCTAssertEqual(NetworkRateFormatter.compact(8, inBits: true), "64b")
    }

    func testCompactAndAmounts() {
        XCTAssertEqual(NetworkRateFormatter.compact(8), "8B")
        XCTAssertEqual(NetworkRateFormatter.compact(640_000), "640K")
        XCTAssertEqual(NetworkRateFormatter.amount(0), localized("%@ KB", "0"))
        XCTAssertEqual(NetworkRateFormatter.amount(809_000), localized("%@ KB", "809"))
        XCTAssertEqual(NetworkRateFormatter.amount(27_000_000), localized("%@ MB", "27"))
    }
}

@MainActor
final class NetworkTrafficMonitorTests: XCTestCase {
    /// The list of apps runs a system tool, so it must stop with the tab, and
    /// with the popover: closed, that keeps its tab loaded for a while.
    func testOnlyFollowsWhileTheTabIsOnScreen() {
        let popover = PopoverPresentationState.shared
        popover.hide()
        defer { popover.hide() }
        let monitor = NetworkTrafficMonitor()
        monitor.start()
        monitor.viewAppeared()
        XCTAssertFalse(monitor.isFollowing, "the popover is closed")
        popover.show()
        XCTAssertTrue(monitor.isFollowing)
        popover.hide()
        XCTAssertFalse(monitor.isFollowing, "closed, with the tab still loaded")
        popover.show()
        XCTAssertTrue(monitor.isFollowing, "opened again")
        monitor.viewAppeared()
        monitor.viewDisappeared()
        XCTAssertTrue(monitor.isFollowing)
        monitor.viewDisappeared()
        XCTAssertFalse(monitor.isFollowing, "another tab")
    }
}
