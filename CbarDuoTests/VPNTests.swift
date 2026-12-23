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
    func testRenderVPNGlyph() throws {
        func glyph(_ vpn: Bool, size: CGFloat) -> some View {
            var network = DebugNetworkState.strong.status
            network.isVPNActive = vpn
            let status = SystemStatus(
                battery: BatteryStatus(percentage: 75, isCharging: false, isPluggedIn: false, isFullyCharged: false, isAvailable: true),
                network: network,
                audio: DebugAudioDeviceState.builtIn.status,
                bluetooth: .unavailable
            )
            return DuoGlyphView(status: status, animationsEnabled: false).scaleEffect(size).frame(width: 30 * size, height: 28 * size)
        }
        func row(_ scheme: ColorScheme) -> some View {
            HStack(spacing: 12) {
                glyph(false, size: 1)
                glyph(true, size: 1)
                glyph(false, size: 5)
                glyph(true, size: 5)
            }
            .padding(12)
            .background(scheme == .dark ? Color(red: 0.1, green: 0.2, blue: 0.4) : Color(red: 0.8, green: 0.9, blue: 1))
            .environment(\.colorScheme, scheme)
        }
        let renderer = ImageRenderer(content: VStack(spacing: 0) { row(.dark); row(.light) })
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("CbarDuo-VPN.png"), options: .atomic)
    }
}
