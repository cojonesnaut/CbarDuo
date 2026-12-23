import AppKit
import SwiftUI
import XCTest
@testable import CbarDuo

final class VPNTests: XCTestCase {
    private func active(_ routed: String?, _ services: [VPNMonitor.Service] = []) -> Bool {
        VPNMonitor.isActive(routedInterface: routed, services: services)
    }

    func testOrdinaryConnectionsAreNotAVPN() {
        XCTAssertFalse(active("en0", [.init(interface: "en0"), .init(interface: "en5")]))
        XCTAssertFalse(active(nil))
        // A virtual bridge is "other" to the system too, but no VPN.
        XCTAssertFalse(active("bridge100", [.init(interface: "bridge100")]))
    }

    func testAllTrafficThroughATunnelIsAVPN() {
        for tunnel in ["utun6", "ipsec0", "tun0", "tap0"] { XCTAssertTrue(active(tunnel), tunnel) }
    }

    func testAVPNCarryingOnlySomeTrafficCounts() {
        XCTAssertTrue(active("en0", [.init(interface: "en0"), .init(interface: "utun6")]))
    }

    func testL2TPIsAVPNButADSLLineIsNot() {
        XCTAssertTrue(active("ppp0", [.init(interface: "ppp0", pppType: "L2TP")]))
        XCTAssertFalse(active("ppp0", [.init(interface: "ppp0", pppType: "PPPoE")]))
    }

    /// Compares the live reading with macOS's own routing table view of IPv4
    /// services, whether or not a VPN is on while the tests run.
    @MainActor
    func testLiveReadingMatchesTheSystem() throws {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/scutil")
        process.arguments = ["--nwi"]
        process.standardOutput = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        let ipv4 = try XCTUnwrap(output.components(separatedBy: "IPv6 network interface").first)
        let hasTunnel = ipv4.range(of: #"\b(utun|ipsec)\d+ :"#, options: .regularExpression) != nil

        let monitor = VPNMonitor()
        monitor.start()
        XCTAssertEqual(monitor.isActive(routedInterface: nil), hasTunnel)
    }

    func testSystemHasTheVPNSymbolAndTheFallback() {
        XCTAssertNotNil(DuoVPNGlyph.systemBundle)
        XCTAssertNotNil(NSImage(systemSymbolName: DuoVPNGlyph.fallbackSymbol, accessibilityDescription: nil))
    }

    @MainActor
    private func glyph(vpn: Bool, percentage: Bool, scale: Double = 1) -> DuoGlyphView {
        var network = DebugNetworkState.strong.status
        network.isVPNActive = vpn
        let status = SystemStatus(
            battery: BatteryStatus(percentage: 80, isCharging: false, isPluggedIn: false, isFullyCharged: false, isAvailable: true),
            network: network,
            audio: DebugAudioDeviceState.builtIn.status,
            bluetooth: .unavailable
        )
        return DuoGlyphView(
            status: status,
            metrics: DuoGlyphMetrics.standard.scaled(by: scale),
            animationsEnabled: false,
            showBatteryPercentage: percentage
        )
    }

    /// Measures the drawn glyph: the icon must stay clear of the battery
    /// percentage above and the dots below, and sit in the middle.
    @MainActor
    func testVPNIconHasRoomAndIsCenteredAtEveryIconSize() throws {
        for scale in [0.8, 1, 1.05, 1.2] {
            let renderer = ImageRenderer(content: glyph(vpn: true, percentage: true, scale: scale).environment(\.colorScheme, .dark))
            renderer.scale = 20
            let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            let unit = Double(bitmap.pixelsWide) / 32 // pixels per design point
            let middle = bitmap.pixelsWide / 2
            func hasInk(_ x: Int, _ y: Int) -> Bool { (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 }

            // Runs of rows with ink in the middle columns: number, icon, dots.
            let band = Int(3 * unit)
            var runs: [ClosedRange<Int>] = []
            for y in 0..<bitmap.pixelsHigh where (middle - band...middle + band).contains(where: { hasInk($0, y) }) {
                if let last = runs.last, last.upperBound == y - 1 { runs[runs.count - 1] = last.lowerBound...y } else { runs.append(y...y) }
            }
            // The first run is the number itself, not a sliver of the ring above it.
            XCTAssertGreaterThan(Double(try XCTUnwrap(runs.first).count) / unit, 3, "nothing above the number at \(scale)")
            // The globe's own grid lines can split it; join runs that nearly touch.
            runs = runs.reduce(into: []) { joined, run in
                if joined.count > 1, let last = joined.last, Double(run.lowerBound - last.upperBound) / unit < 0.5 {
                    joined[joined.count - 1] = last.lowerBound...run.upperBound
                } else {
                    joined.append(run)
                }
            }
            let positions = runs.map { String(format: "%.2f–%.2f", Double($0.lowerBound) / unit - 16, Double($0.upperBound + 1) / unit - 16) }
            XCTAssertEqual(runs.count, 3, "only number, icon and dots at \(scale), found \(positions)")
            guard runs.count == 3 else { continue }
            XCTAssertGreaterThan(Double(runs[1].lowerBound - runs[0].upperBound) / unit, 1.5, "gap to the number at \(scale)")
            XCTAssertGreaterThan(Double(runs[2].lowerBound - runs[1].upperBound) / unit, 1.5, "gap to the dots at \(scale)")

            let reach = Int(7 * unit)
            let columns = (middle - reach...middle + reach).filter { x in runs[1].contains { hasInk(x, $0) } }
            let center = Double(try XCTUnwrap(columns.first) + XCTUnwrap(columns.last) + 1) / 2
            XCTAssertEqual(center / unit, 16, accuracy: 0.25, "centered at \(scale)")
        }
    }

    @MainActor
    func testRenderVPNGlyph() throws {
        func row(_ scheme: ColorScheme) -> some View {
            HStack(spacing: 12) {
                self.glyph(vpn: true, percentage: true, scale: 1.2).scaleEffect(5).frame(width: 160, height: 160)
                ForEach([1, 5] as [CGFloat], id: \.self) { zoom in
                    ForEach([true, false], id: \.self) { percentage in
                        ForEach([false, true], id: \.self) { vpn in
                            self.glyph(vpn: vpn, percentage: percentage, scale: 1.05)
                                .scaleEffect(zoom)
                                .frame(width: 27 * zoom, height: 27 * zoom)
                        }
                    }
                }
            }
            .padding(12)
            .background(scheme == .dark ? Color(red: 0.42, green: 0.42, blue: 0.58) : Color(red: 0.8, green: 0.9, blue: 1))
            .environment(\.colorScheme, scheme)
        }
        let renderer = ImageRenderer(content: VStack(spacing: 0) { row(.dark); row(.light) })
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("CbarDuo-VPN.png"), options: .atomic)
    }
}
