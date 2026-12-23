import AppKit
import SwiftUI

/// macOS's own VPN icon, a globe on a network line. Apple keeps this symbol out
/// of the public SF Symbols set, so it is read from the system's symbol bundle.
struct DuoVPNGlyph: View {
    let size: CGFloat

    static let symbol = "network.connected.to.line.below.fill"
    /// Used if a macOS version no longer has the symbol.
    static let fallbackSymbol = "network.badge.shield.half.filled"

    /// The bundle holding the symbol, nil when it isn't there.
    static let systemBundle: Bundle? = {
        let bundle = Bundle(path: "/System/Library/CoreServices/CoreGlyphsPrivate.bundle")
        return bundle?.image(forResource: symbol) == nil ? nil : bundle
    }()

    var body: some View {
        Group {
            if let bundle = Self.systemBundle {
                Image(Self.symbol, bundle: bundle)
            } else {
                Image(systemName: Self.fallbackSymbol)
            }
        }
        // Taller than the other network icons, so it is drawn smaller to stay
        // clear of the battery percentage, and lower so that the globe, not the
        // globe and its line together, sits in the middle of the ring.
        .font(.system(size: size * 0.66, weight: .medium))
        .symbolRenderingMode(.monochrome)
        .offset(y: size * 0.115)
    }
}
