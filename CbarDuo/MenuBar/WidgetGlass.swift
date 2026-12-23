import AppKit
import SwiftUI

/// What the glass of macOS's own desktop widgets does to the wallpaper behind
/// it: blur it, change its saturation, then scale and lift each color.
///
/// Measured on the Battery widget over solid colors and hard edges on macOS
/// 27.3, in every Icon & widget style and along the Liquid Glass slider. The
/// Default and Dark styles use the same glass as Clear; only the widget's
/// content is colored differently.
struct WidgetGlass: Equatable {
    var saturation: Double
    /// Red, green and blue, 0…1.
    var gain: [Double]
    var lift: [Double]

    init(style: WidgetStyle) {
        switch style {
        case .regular(isDark: true), .clear(isDark: true):
            self.init(saturation: 3.2, gain: 0.249, lift: 13)
        case .regular(isDark: false), .clear(isDark: false):
            self.init(saturation: 1.77, gain: 0.678, lift: 31)
        case .tinted(isDark: true, let tint):
            self.init(saturation: 3.0, gain: 0.2365, lift: 12.4, tint: tint, tintGain: 0.012, tintLift: 3.2)
        case .tinted(isDark: false, let tint):
            self.init(saturation: 1.15, gain: 0.701, lift: 12, tint: tint, tintGain: 0.156, tintLift: 24.4)
        }
    }

    /// `lift` is in 255ths, as measured. The tint adds to both in proportion
    /// to its own red, green and blue.
    private init(saturation: Double, gain: Double, lift: Double, tint: NSColor = .black, tintGain: Double = 0, tintLift: Double = 0) {
        let color = tint.usingColorSpace(.sRGB) ?? .black
        let parts = [color.redComponent, color.greenComponent, color.blueComponent].map(Double.init)
        self.saturation = saturation
        self.gain = parts.map { gain + tintGain * $0 }
        self.lift = parts.map { (lift + tintLift * $0) / 255 }
    }

    /// The same as one 4×5 color matrix, row by row: red, green, blue, alpha.
    var matrix: [Float] {
        let luma = [0.2126, 0.7152, 0.0722]
        let rows = (0..<3).flatMap { row -> [Double] in
            let mix = (0..<3).map { gain[row] * ((1 - saturation) * luma[$0] + ($0 == row ? saturation : 0)) }
            return mix + [0, lift[row]]
        }
        return (rows + [0, 0, 0, 1, 0]).map(Float.init)
    }

    /// Blur radius in points for the Liquid Glass slider, 0 (Clear) to 1
    /// (Tinted): the radii that blur an edge as widely as the real widget does.
    static func blurRadius(glassTint: Double) -> Double {
        let radii = [(0.0, 2.3), (0.3, 4.3), (0.5, 6.1), (0.6, 10.1), (0.7245, 11.8), (0.85, 14.3), (1.0, 17.4)]
        let position = min(max(glassTint, 0), 1)
        for (low, high) in zip(radii, radii.dropFirst()) where position <= high.0 {
            return low.1 + (high.1 - low.1) * (position - low.0) / (high.0 - low.0)
        }
        return radii[radii.count - 1].1
    }
}

extension View {
    /// The widget's card, matched to the system's own desktop widgets. Earlier
    /// systems keep the translucent material.
    @ViewBuilder
    func widgetSurface(cornerRadius: CGFloat, style: WidgetStyle, glassTint: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            background {
                WidgetBackdrop(glass: WidgetGlass(style: style), blurRadius: WidgetGlass.blurRadius(glassTint: glassTint))
                    .clipShape(shape)
                WidgetGlint(shape: shape, cornerRadius: cornerRadius)
            }
        } else {
            background { shape.fill(.ultraThinMaterial) }
        }
    }
}

/// The light macOS's widgets catch along their top and bottom: half a point
/// wide, softening over the next few and gone where the corners turn down the
/// sides, which have no edge at all.
private struct WidgetGlint: View {
    let shape: RoundedRectangle
    let cornerRadius: CGFloat

    /// Stroke widths with their strength; together they give the falloff.
    private static let layers: [(width: CGFloat, opacity: Double)] = [
        (0.5, 0.14), (1, 0.125), (2, 0.022), (3, 0.018), (4.5, 0.012), (6.5, 0.012),
    ]

    var body: some View {
        ZStack {
            ForEach(Self.layers, id: \.width) { layer in
                shape.strokeBorder(.white.opacity(layer.opacity), lineWidth: layer.width)
            }
        }
        .mask {
            VStack(spacing: 0) {
                fade(from: .top, to: .bottom)
                Color.clear
                fade(from: .bottom, to: .top)
            }
        }
        .allowsHitTesting(false)
    }

    /// Follows how far the edge still faces up (or down) around the corner.
    private func fade(from start: UnitPoint, to end: UnitPoint) -> some View {
        LinearGradient(
            stops: stride(from: 0.0, through: 1, by: 0.125).map { .init(color: .black.opacity(pow(1 - $0, 4)), location: $0) },
            startPoint: start,
            endPoint: end
        )
        .frame(height: cornerRadius)
    }
}

/// The wallpaper behind the window, blurred and recolored.
private struct WidgetBackdrop: NSViewRepresentable {
    let glass: WidgetGlass
    let blurRadius: Double

    func makeNSView(context: Context) -> WidgetBackdropView {
        let view = WidgetBackdropView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        // Always active: the widget's panel is never the key window.
        view.state = .active
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: WidgetBackdropView, context: Context) {
        view.glass = glass
        view.blurRadius = blurRadius
        view.needsLayout = true
    }
}

/// A system material with its own colors taken out and the widget glass put in.
///
/// The material is a backdrop layer that blurs and saturates, under plain
/// layers that tint. Those are hidden, and the backdrop keeps its blur at the
/// wanted radius followed by the glass's color matrix. None of this structure
/// is public: if any of it is missing, the view stays the plain material.
final class WidgetBackdropView: NSVisualEffectView {
    var glass = WidgetGlass(style: .clear(isDark: true))
    var blurRadius = 10.0

    // The material repaints its layers in both, so the glass goes back in.
    override func updateLayer() {
        super.updateLayer()
        applyGlass()
    }

    override func layout() {
        super.layout()
        applyGlass()
    }

    private func applyGlass() {
        guard let layer, let backdrop = Self.find(in: layer, where: { Self.filter("gaussianBlur", in: $0) != nil }),
              let blur = Self.filter("gaussianBlur", in: backdrop)?.copy() as? NSObject,
              let color = Self.colorMatrixFilter(glass.matrix)
        else { return }
        blur.setValue(blurRadius, forKey: "inputRadius")
        let others = (backdrop.filters as? [NSObject] ?? []).filter {
            !["gaussianBlur", "colorSaturate", "colorMatrix"].contains(Self.type(of: $0))
        }
        backdrop.filters = others + [blur, color]
        // A wide blur is worked out on a small copy, a narrow one needs detail.
        if backdrop.responds(to: NSSelectorFromString("setScale:")) {
            backdrop.setValue(blurRadius < 8 ? 0.5 : 0.25, forKey: "scale")
        }
        backdrop.superlayer?.sublayers?.forEach { if $0 !== backdrop { $0.isHidden = true } }
    }

    private static func type(of filter: NSObject) -> String {
        filter.responds(to: NSSelectorFromString("type")) ? filter.value(forKey: "type") as? String ?? "" : ""
    }

    private static func filter(_ type: String, in layer: CALayer) -> NSObject? {
        (layer.filters as? [NSObject])?.first { Self.type(of: $0) == type }
    }

    private static func find(in layer: CALayer, where matches: (CALayer) -> Bool) -> CALayer? {
        if matches(layer) { return layer }
        for sublayer in layer.sublayers ?? [] {
            if let found = find(in: sublayer, where: matches) { return found }
        }
        return nil
    }

    private static func colorMatrixFilter(_ matrix: [Float]) -> NSObject? {
        let create = NSSelectorFromString("filterWithType:")
        guard let filterClass = NSClassFromString("CAFilter") as? NSObject.Type, filterClass.responds(to: create),
              let filter = filterClass.perform(create, with: "colorMatrix")?.takeUnretainedValue() as? NSObject
        else { return nil }
        let value = matrix.withUnsafeBytes {
            NSValue(bytes: $0.baseAddress!, objCType: "{CAColorMatrix=ffffffffffffffffffff}")
        }
        filter.setValue(value, forKey: "inputColorMatrix")
        return filter
    }
}
