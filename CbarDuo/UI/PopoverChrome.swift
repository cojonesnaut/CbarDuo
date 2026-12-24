import AppKit
import SwiftUI

// Popover look (inside a system NSPopover, which supplies the Liquid Glass,
// arrow and shadow): the same glass cards, tint and sliding lens as the
// Settings window, a size smaller.

enum PopoverStyle {
    static let width: CGFloat = 330
    static let padding: CGFloat = 14
    static let spacing: CGFloat = 12
}

/// Type scale for the popover. Headings are as large as in Settings; the rows
/// under them are the same size on every tab, like System's and Battery's.
enum PopoverFont {
    /// Card headings ("Network", "Output") and the Battery and Bluetooth rows.
    static let title = Font.system(size: 13, weight: .semibold)
    /// Bluetooth devices.
    static let body = Font.system(size: 13)
    /// Details beside or under a `title`.
    static let detail = Font.system(size: 11)
    /// Rows in a card: a device, "Download", "Enable DPI".
    static let row = Font.system(size: 11)
    /// Values at the end of a row.
    static let value = Font.system(size: 11, weight: .medium)
    /// Explanations under a row.
    static let note = Font.system(size: 10.5)
    /// The name of a switch, and what it does.
    static let toggle = Font.system(size: 12, weight: .semibold)
    static let toggleNote = Font.system(size: 10)
    /// Headings inside a card: "Memory", "Apps using network".
    static let subheading = Font.system(size: 10.5, weight: .semibold)
    /// The buttons under the cards.
    static let footer = Font.system(size: 10.5, weight: .semibold)
    static let footerIcon = Font.system(size: 11, weight: .medium)
    /// Icons in rows.
    static let listIcon = Font.system(size: 11, weight: .regular)
    /// Disclosure chevrons and checkmarks.
    static let accessory = Font.system(size: 9, weight: .semibold)
}

/// Text colors, the same on every tab. Not SwiftUI's own `.secondary`, which
/// glass makes much fainter.
enum PopoverColor {
    /// The figures a tab is about, and names of apps, devices and switches.
    /// Not quite solid: glass turns solid text pure white, which glares.
    static let text = Color.primary.opacity(0.99)
    /// Labels beside figures, details, notes, icons and buttons.
    static let secondary = Color.primary.opacity(0.79)
    /// What is only there for reference on the Network tab, and empty lists.
    static let tertiary = Color.primary.opacity(0.395)
    static let divider = Color.primary.opacity(0.12)
}

/// Hairline between the parts of a card.
struct PopoverDivider: View {
    var body: some View {
        PopoverColor.divider.frame(height: 1)
    }
}

/// The soft tint Settings has on its glass, over the popover's own.
struct PopoverBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Color(nsColor: SettingsGlass.tint(isDark: colorScheme == .dark))
            .ignoresSafeArea()
    }
}

/// A glass card like the ones in Settings: an optional heading with the card's
/// symbol and a value, then its content.
struct PopoverCard<Content: View>: View {
    var title: String?
    var symbol: String?
    var value: String?
    var spacing: CGFloat = 10
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            if let title {
                HStack(spacing: 8) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 20)
                    }
                    Text(title)
                        .font(PopoverFont.title)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if let value {
                        Text(value)
                            .font(PopoverFont.value)
                            .foregroundStyle(PopoverColor.secondary)
                            .monospacedDigit()
                    }
                }
            }
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsGlass(RoundedRectangle(cornerRadius: SettingsGlass.cardRadius, style: .continuous))
    }
}

/// Small capsule with a colored dot, e.g. "● Ethernet", under the header.
struct PopoverStatusPill: View {
    let text: String
    let isActive: Bool

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isActive ? Color.green : Color.secondary)
                .frame(width: 6, height: 6)
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(PopoverColor.secondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(SettingsGlass.wash, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// The buttons under the cards: Settings and Quit, or the one that ends a page.
struct PopoverFooterButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(PopoverFont.footerIcon)
                Text(title)
                    .font(PopoverFont.footer)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(PopoverColor.secondary)
            .frame(maxWidth: .infinity)
        }
        .settingsButtonStyle()
        .controlSize(.large)
    }
}

// MARK: - Category tabs

/// The categories the popover switches between with its icon bar.
enum PopoverTab: String, CaseIterable, Identifiable {
    case network
    case volume
    case mic
    case battery
    case bluetooth
    case system

    var id: String { rawValue }

    /// Tabs left after hiding the ones in `hiddenRaw` (comma-separated
    /// raw values, Settings → Popover → Rows). Never empty.
    static func visible(hiddenRaw: String) -> [PopoverTab] {
        let hidden = Set(hiddenRaw.split(separator: ",").map(String.init))
        let tabs = allCases.filter { !hidden.contains($0.rawValue) }
        return tabs.isEmpty ? [.network] : tabs
    }

    var title: String {
        switch self {
        case .network: localized("Network")
        case .volume: localized("Volume")
        case .mic: localized("Microphone")
        case .battery: localized("Battery")
        case .bluetooth: localized("Bluetooth")
        case .system: localized("System")
        }
    }

    /// SF Symbol for the tab; Bluetooth has none, so it is drawn by `BluetoothGlyph`.
    var symbol: String? {
        switch self {
        case .network: "network"
        case .volume: "speaker.wave.2"
        case .mic: "mic"
        case .battery: "battery.75"
        case .bluetooth: nil
        case .system: "cpu"
        }
    }
}

/// The Bluetooth rune, drawn because SF Symbols has no Bluetooth logo. Its
/// diagonals cross the stem halfway, and it looks right a bit over half as
/// wide as it is high.
struct BluetoothGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        var path = Path()
        path.move(to: pt(0, 0.25))
        path.addLine(to: pt(1, 0.75))
        path.addLine(to: pt(0.5, 1))
        path.addLine(to: pt(0.5, 0))
        path.addLine(to: pt(1, 0.25))
        path.addLine(to: pt(0, 0.75))
        return path
    }
}

/// Icon for a tab: its SF Symbol, or the drawn Bluetooth rune.
struct PopoverTabIcon: View {
    let tab: PopoverTab
    var size: CGFloat = 15
    var weight: Font.Weight = .regular

    var body: some View {
        if let symbol = tab.symbol {
            Image(systemName: symbol)
                .font(.system(size: size, weight: weight))
        } else {
            BluetoothGlyph()
                .stroke(style: StrokeStyle(lineWidth: size * 0.095, lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.54, height: size * 0.97)
        }
    }
}

/// The categories in a glass capsule, each a solid icon. A dark pill sunk into
/// the glass slides to the one picked, and can be dragged there too.
struct PopoverTabBar: View {
    @Binding var selection: PopoverTab
    var tabs: [PopoverTab] = PopoverTab.allCases

    /// Where the pointer holds the pill, from the left of the first tab.
    @State private var held: CGFloat?
    @State private var width: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private static let inset: CGFloat = 4
    private static let pillFill = Color.adaptive(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 0, alpha: 0.5))

    var body: some View {
        let shown = held.map { Self.tab(at: $0, width: width, tabs: tabs) } ?? selection
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                PopoverTabButton(tab: tab, isSelected: tab == shown) { selection = tab }
            }
        }
        .background(alignment: .leading) { pill }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(Self.inset)
        .settingsGlass(Capsule())
        .simultaneousGesture(
            DragGesture(minimumDistance: 5)
                .onChanged { held = $0.location.x - Self.inset }
                .onEnded {
                    selection = Self.tab(at: $0.location.x - Self.inset, width: width, tabs: tabs)
                    held = nil
                }
        )
    }

    private var pill: some View {
        let slot = width / CGFloat(max(tabs.count, 1))
        let resting = CGFloat(tabs.firstIndex(of: selection) ?? 0) * slot
        let x = held.map { min(max($0 - slot / 2, 0), max(width - slot, 0)) } ?? resting
        return Capsule()
            .fill(Self.pillFill)
            .overlay {
                if contrast == .increased { Capsule().strokeBorder(Color.primary.opacity(0.55)) }
            }
            .frame(width: slot)
            .offset(x: x)
            // Only the pill: switching tabs also resizes the popover, and
            // animating the icons along with it would make them bounce.
            .animation(reduceMotion ? nil : held == nil ? .settingsLens : .interactiveSpring, value: x)
    }

    /// The tab under a point of the bar, or the nearest one beside it.
    static func tab(at x: CGFloat, width: CGFloat, tabs: [PopoverTab]) -> PopoverTab {
        guard width > 0, let last = tabs.last else { return tabs.first ?? .network }
        let index = Int(x / width * CGFloat(tabs.count))
        return x < 0 ? tabs[0] : index < tabs.count ? tabs[index] : last
    }
}

private struct PopoverTabButton: View {
    let tab: PopoverTab
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PopoverTabIcon(tab: tab, size: 16, weight: .medium)
                .symbolVariant(.fill)
                // The accent color from System Settings.
                .foregroundStyle(isSelected ? Color.accentColor : PopoverColor.text)
                .frame(maxWidth: .infinity, minHeight: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tab.title)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

extension View {
    /// No square focus rings around the rounded custom controls.
    func focusRingsDisabled() -> some View {
        focusEffectDisabled()
    }
}
