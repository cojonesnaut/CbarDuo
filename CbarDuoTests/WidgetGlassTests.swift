import AppKit
import XCTest
@testable import CbarDuo

/// The desktop widget's glass against what macOS's own Battery widget showed
/// over the same colors.
@MainActor
final class WidgetGlassTests: XCTestCase {
    private let pink = NSColor(srgbRed: 0.858824, green: 0.203922, blue: 0.94902, alpha: 1)

    private func through(_ glass: WidgetGlass, _ color: [Double]) -> [Double] {
        let m = glass.matrix.map(Double.init)
        return (0..<3).map { row in
            let mixed = (0..<3).reduce(0.0) { $0 + m[row * 5 + $1] * color[$1] / 255 } + m[row * 5 + 4]
            return min(max(mixed, 0), 1) * 255
        }
    }

    func testGlassMatchesTheMeasuredWidgets() {
        let behind: [[Double]] = [[0, 0, 0], [128, 128, 128], [255, 255, 255], [204, 51, 51], [51, 77, 204]]
        let dark: [[Double]] = [[13, 13, 13], [45, 45, 45], [77, 77, 77], [130, 8, 8], [9, 30, 131]]
        let light: [[Double]] = [[31, 31, 31], [118, 118, 118], [204, 204, 204], [232, 48, 48], [50, 81, 233]]
        let measured: [(WidgetStyle, [[Double]])] = [
            (.clear(isDark: true), dark),
            (.regular(isDark: true), dark),
            (.clear(isDark: false), light),
            (.tinted(isDark: true, tint: pink), [[15, 13, 16], [47, 43, 47], [78, 74, 79], [125, 9, 12], [13, 29, 126]]),
            (.tinted(isDark: false, tint: pink), [[33, 17, 35], [139, 111, 143], [246, 204, 252], [218, 48, 74], [72, 73, 223]]),
        ]
        for (style, seen) in measured {
            let glass = WidgetGlass(style: style)
            for (color, expected) in zip(behind, seen) {
                for (value, wanted) in zip(through(glass, color), expected) {
                    XCTAssertEqual(value, wanted, accuracy: 4, "\(style) over \(color)")
                }
            }
        }
    }

    func testStyleFollowsTheMacOSSetting() {
        func style(_ theme: String?, dark: Bool = true) -> WidgetStyle { .parse(theme: theme, tint: pink, systemIsDark: dark) }
        XCTAssertEqual(style("ClearDark", dark: false), .clear(isDark: true))
        XCTAssertEqual(style("ClearLight"), .clear(isDark: false))
        XCTAssertEqual(style("TintedLight"), .tinted(isDark: false, tint: pink))
        XCTAssertEqual(style("RegularDark", dark: false), .regular(isDark: true))
        // Auto, Default and anything new follow the system.
        for theme in ["ClearAutomatic", nil, "SomethingNew"] as [String?] {
            XCTAssertNotEqual(style(theme, dark: true), style(theme, dark: false))
        }
        XCTAssertEqual(style(nil), .regular(isDark: true))
        XCTAssertFalse(style(nil, dark: false).contentIsLight)
        XCTAssertTrue(style("ClearLight", dark: false).contentIsLight)
    }

    func testBlurGrowsAlongTheLiquidGlassSlider() {
        let radii = stride(from: 0.0, through: 1, by: 0.05).map(WidgetGlass.blurRadius(glassTint:))
        XCTAssertEqual(radii, radii.sorted())
        XCTAssertEqual(WidgetGlass.blurRadius(glassTint: -1), radii.first)
        XCTAssertEqual(WidgetGlass.blurRadius(glassTint: 2), radii.last)
    }

    /// The glass relies on parts of the system blur that aren't public. If a
    /// macOS update changes them, the widget falls back and this says so.
    func testSystemBlurStillTakesTheGlass() async throws {
        guard #available(macOS 26, *) else { throw XCTSkip("plain material before macOS 26") }
        let view = WidgetBackdropView(frame: NSRect(x: 0, y: 0, width: 136, height: 158))
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.blurRadius = 7
        view.wantsLayer = true
        let panel = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = view
        panel.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        panel.orderFrontRegardless()
        defer { panel.close() }

        func layers(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers) }
        var filters: [NSObject]?
        for _ in 0..<40 where filters == nil {
            try await Task.sleep(for: .milliseconds(50))
            filters = view.layer.flatMap { layers($0).compactMap { $0.filters as? [NSObject] }.first { !$0.isEmpty } }
        }
        let types = try XCTUnwrap(filters).map { $0.value(forKey: "type") as? String ?? "" }
        XCTAssertTrue(types.contains("colorMatrix"), "\(types)")
        XCTAssertFalse(types.contains("colorSaturate"), "\(types)")
        let blur = try XCTUnwrap(filters?.first { $0.value(forKey: "type") as? String == "gaussianBlur" })
        XCTAssertEqual(blur.value(forKey: "inputRadius") as? Double, 7)
    }
}
