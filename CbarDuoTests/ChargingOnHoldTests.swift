import AppKit
import SwiftUI
import XCTest
@testable import CbarDuo

/// The desktop widget shows a pause symbol while charging is on hold; the menu
/// bar icon and everything else keep the bolt.
@MainActor
final class ChargingOnHoldTests: XCTestCase {
    private func battery(_ percentage: Int = 85, charging: Bool = false, pluggedIn: Bool = true, full: Bool = false) -> BatteryStatus {
        BatteryStatus(percentage: percentage, isCharging: charging, isPluggedIn: pluggedIn, isFullyCharged: full, isAvailable: true)
    }

    private func image(_ battery: BatteryStatus, pause: Bool) throws -> Data {
        var status = SettingsView.sampleStatus
        status.battery = battery
        let renderer = ImageRenderer(content: DuoGlyphView(
            status: status, metrics: DuoGlyphMetrics.standard.sized(80), animationsEnabled: false, showsPauseOnHold: pause
        ))
        renderer.scale = 2
        return try XCTUnwrap(renderer.nsImage?.tiffRepresentation)
    }

    func testOnHoldMeansConnectedButNeitherChargingNorFull() {
        XCTAssertTrue(battery().isChargingOnHold)
        XCTAssertFalse(battery(charging: true).isChargingOnHold)
        XCTAssertFalse(battery(100, full: true).isChargingOnHold)
        XCTAssertFalse(battery(pluggedIn: false).isChargingOnHold)
        XCTAssertFalse(BatteryStatus.unavailable.isChargingOnHold)
        // The same moment the popover calls it that.
        XCTAssertEqual(BatteryStatusRow(battery: battery(), showPercentage: true).detail, localized("Charging On Hold"))
    }

    func testWidgetPausesOnlyWhileOnHold() throws {
        XCTAssertNotEqual(try image(battery(), pause: true), try image(battery(charging: true), pause: true))
        for other in [battery(charging: true), battery(100, full: true), battery(pluggedIn: false)] {
            XCTAssertEqual(try image(other, pause: true), try image(other, pause: false))
        }
    }

    func testMenuBarIconKeepsTheBoltOnHold() throws {
        XCTAssertEqual(try image(battery(), pause: false), try image(battery(charging: true), pause: false))
        XCTAssertFalse(DuoGlyphView(status: SettingsView.sampleStatus).showsPauseOnHold)
    }

    /// White rows of the pause bars and green rows of the ring's ends beside
    /// them share a middle, so the symbol doesn't stick out of the ring's top.
    func testPauseSitsLevelBetweenTheRingsEnds() throws {
        var status = SettingsView.sampleStatus
        status.battery = battery()
        let renderer = ImageRenderer(content: DuoGlyphView(
            status: status, metrics: DuoGlyphMetrics.standard.sized(100), animationsEnabled: false, showsPauseOnHold: true
        ).background(.black).environment(\.colorScheme, .dark))
        renderer.scale = 4
        let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        func rows(_ x: Int, _ matches: (NSColor) -> Bool) -> [Int] {
            (0..<bitmap.pixelsHigh / 3).filter { y in bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB).map(matches) ?? false }
        }
        let isWhite: (NSColor) -> Bool = { min($0.redComponent, $0.greenComponent, $0.blueComponent) > 0.7 }
        let isGreen: (NSColor) -> Bool = { $0.greenComponent > 0.6 && $0.redComponent < 0.5 }
        let middle = bitmap.pixelsWide / 2
        XCTAssertTrue(rows(middle, isWhite).isEmpty, "the bars are apart")
        let bar = try XCTUnwrap((1..<40).map { rows(middle + $0, isWhite) }.max { $0.count < $1.count })
        // The outermost column of the ring's end is at its middle.
        let end = try XCTUnwrap((1..<120).map { rows(middle + $0, isGreen) }.first { !$0.isEmpty })
        func center(_ rows: [Int]) -> Double { Double(rows[0] + rows[rows.count - 1]) / 2 }
        XCTAssertEqual(center(bar), center(end), accuracy: 4)
    }
}
