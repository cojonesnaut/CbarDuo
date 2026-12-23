import AppKit
import SwiftUI

// Building blocks for the Settings window: glass cards of plain rows, a sidebar
// with a sliding lens, and capsule segments. Color says what is on or selected;
// everything else is monochrome. The layout follows Lithe's window — see
// THIRD_PARTY_NOTICES.md.

/// The accent and switch used in the popover.
enum SettingsStyle {
    static let accent = Color(red: 0.64, green: 0.29, blue: 0.75)
}

extension Color {
    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}

/// A glass card: a heading with the card's symbol, rows with hairlines between
/// them, and an optional line of explanation.
struct SettingsCard<Content: View>: View {
    let title: String
    let symbol: String
    var footer: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.top, 8)
            .padding(.bottom, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row.frame(maxWidth: .infinity, alignment: .leading)
                    if row.id != rows.last?.id { Divider() }
                }
            }

            if let footer {
                Text(footer)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsGlass(RoundedRectangle(cornerRadius: SettingsGlass.cardRadius, style: .continuous))
    }
}

/// One setting: its name, an optional explanation, and its control.
struct SettingsRow<Control: View>: View {
    let title: String
    var hint: String?
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                if let hint {
                    Text(hint)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control
        }
        .padding(.vertical, 6)
        .frame(minHeight: 40)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

struct SettingsToggleRow: View {
    let title: String
    var hint: String?
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title: title, hint: hint) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}

/// Two to four choices in a capsule, with a glass lens that slides to the one
/// picked. Becomes a menu where the names don't fit.
struct SettingsSegmentedControl<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]

    /// Set once the names didn't fit. A menu that is only there in case would
    /// take its memory in every language.
    @State private var needsMenu = false
    @Namespace private var lens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ViewThatFits(in: .horizontal) {
            capsule
            if needsMenu {
                Picker("", selection: $selection) {
                    ForEach(options.indices, id: \.self) { Text(options[$0].title).tag(options[$0].value) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            } else {
                Color.clear
                    .frame(width: 1, height: 1)
                    .onAppear { needsMenu = true }
            }
        }
    }

    private var capsule: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { segment(options[$0]) }
        }
        .padding(3)
        .frame(height: 32)
        .background(SettingsGlass.wash, in: Capsule())
        .fixedSize()
        // So that a label on the control names the group, not every choice in it.
        .accessibilityElement(children: .contain)
    }

    private func segment(_ option: (value: Value, title: String)) -> some View {
        let isSelected = option.value == selection
        return Button {
            withAnimation(reduceMotion ? nil : .settingsLens) { selection = option.value }
        } label: {
            Text(option.title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(maxHeight: .infinity)
                .background {
                    if isSelected {
                        Color.clear
                            .settingsGlass(Capsule(), role: .lens)
                            .matchedGeometryEffect(id: "lens", in: lens)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension Animation {
    /// For the lens sliding to a new choice.
    static let settingsLens = Animation.spring(response: 0.42, dampingFraction: 0.8)
}

/// The floating glass column: the pages, and which app and version this is.
struct SettingsSidebar: View {
    @Binding var page: SettingsPage
    let version: String

    @Namespace private var lens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // The title bar draws the traffic lights here.
            Color.clear.frame(height: 40)
            ForEach(SettingsPage.allCases) { row($0) }
            Spacer(minLength: 16)
            Divider()
            HStack(spacing: 8) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "CbarDuo")
                        .font(.system(size: 13, weight: .semibold))
                    Text(version)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .settingsGlass(RoundedRectangle(cornerRadius: SettingsGlass.sidebarRadius, style: .continuous))
    }

    private func row(_ item: SettingsPage) -> some View {
        let isSelected = page == item
        return Button {
            withAnimation(reduceMotion ? nil : .settingsLens) { page = item }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.symbol)
                    .font(.system(size: 15))
                    .symbolVariant(isSelected ? .fill : .none)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(width: 20)
                Text(item.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background {
                if isSelected {
                    Color.clear
                        .settingsGlass(Capsule(), role: .lens)
                        .matchedGeometryEffect(id: "lens", in: lens)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A page's large title and the line saying what is on it.
struct SettingsPageHeader: View {
    let page: SettingsPage

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(page.title)
                .font(.system(size: 28, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(page.subtitle)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }
}

/// App-wide light/dark choice.
enum AppAppearance: String, CaseIterable {
    case system
    case light
    case dark

    var title: String {
        switch self {
        case .system: localized("System")
        case .light: localized("Light")
        case .dark: localized("Dark")
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    static var current: AppAppearance {
        AppAppearance(rawValue: UserDefaults.standard.string(forKey: PreferenceKeys.appearance) ?? "") ?? .system
    }

    @MainActor
    static func applyCurrent() {
        let target = current.nsAppearance
        if NSApp.appearance?.name != target?.name {
            NSApp.appearance = target
        }
    }
}

/// Row of bar styles or fill styles, each with a small live preview and the
/// name, and a glass lens on the selected one.
struct BarOptionPicker: View {
    struct Option: Identifiable {
        let id: String
        let title: String
        let style: IndicatorBarStyle
        let fill: IndicatorBarFill
    }

    @Binding var selection: String
    let options: [Option]

    @Namespace private var lens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                let isSelected = option.id == selection
                Button {
                    withAnimation(reduceMotion ? nil : .settingsLens) { selection = option.id }
                } label: {
                    VStack(spacing: 2) {
                        BarPreviewGlyph(style: option.style, fill: option.fill)
                            .opacity(isSelected ? 1 : 0.5)
                        Text(option.title)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.vertical, 5)
                    .padding(.horizontal, 4)
                    .frame(width: 72)
                    .background {
                        if isSelected {
                            Color.clear
                                .settingsGlass(RoundedRectangle(cornerRadius: 11, style: .continuous), role: .lens)
                                .matchedGeometryEffect(id: "lens", in: lens)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(3)
        .background(SettingsGlass.wash, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// A small ring with its bar at about 60%, drawn by the real bar code.
struct BarPreviewGlyph: View {
    let style: IndicatorBarStyle
    let fill: IndicatorBarFill
    private let size: CGFloat = 38

    var body: some View {
        let metrics = DuoGlyphMetrics.standard
        ZStack {
            DuoArcShape(startDegrees: metrics.arcStartDegrees, endDegrees: metrics.arcEndDegrees, progress: 1)
                .stroke(Color.primary, style: StrokeStyle(lineWidth: metrics.arcLineWidth, lineCap: .round))
                .frame(width: metrics.ringPathDiameter, height: metrics.ringPathDiameter)
                .offset(y: metrics.ringYOffset)
            DuoDotRow(
                value: IndicatorBarValue(level: 0.62),
                diameter: metrics.dotDiameter,
                ringDiameter: metrics.ringDiameter,
                rowCenterYOffset: metrics.ringYOffset,
                animationsEnabled: false,
                styleOverride: style,
                fillOverride: fill
            )
        }
        .frame(width: DuoGlyphMetrics.canvasSize, height: DuoGlyphMetrics.canvasSize)
        .scaleEffect(size / DuoGlyphMetrics.canvasSize)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
