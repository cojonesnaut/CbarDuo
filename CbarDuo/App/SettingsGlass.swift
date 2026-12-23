// Adapted from Lithe (https://github.com/aliakpoyraz/lithe).
// Copyright (c) 2026 Ali Akpoyraz. MIT License — see THIRD_PARTY_NOTICES.md.

import AppKit
import SwiftUI

/// The glass the Settings window and the popover are made of: a slab for the window itself,
/// and the sidebar and cards floating in it. Liquid Glass on macOS 26 and
/// later, materials of the same shape before that, and solid fills with
/// Reduce Transparency on.
enum SettingsGlass {
    enum Role {
        /// Something content sits on: a card, the sidebar.
        case surface
        /// The selection that slides between options.
        case lens
    }

    static let sidebarRadius: CGFloat = 16
    static let cardRadius: CGFloat = 20

    /// The quiet fill behind a segment's channel.
    static let wash = Color.adaptive(light: NSColor(white: 0, alpha: 0.07), dark: NSColor(white: 1, alpha: 0.07))

    /// Keeps the desktop behind the glass soft, and text on it readable.
    static func tint(isDark: Bool) -> NSColor {
        if reducesTransparency { return .windowBackgroundColor }
        return isDark ? .black.withAlphaComponent(0.4) : .white.withAlphaComponent(0.45)
    }

    static var reducesTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    /// The window's backdrop, holding `content`. The window itself is clear.
    ///
    /// The glass fills the window to its corners and macOS rounds them. Glass with
    /// corners of its own leaves the window's border and shadow to be traced around
    /// it, which comes out jagged.
    @MainActor
    static func backdrop(holding content: NSView) -> NSView {
        if #available(macOS 26, *) {
            let slab = SettingsSlabView()
            slab.cornerRadius = 0
            slab.style = .regular
            slab.contentView = content
            return slab
        }
        let material = NSVisualEffectView()
        material.material = .underWindowBackground
        material.blendingMode = .behindWindow
        material.state = .active
        content.frame = material.bounds
        content.autoresizingMask = [.width, .height]
        material.addSubview(content)
        return material
    }
}

/// The window's slab of glass.
///
/// Left alone, glass takes its light or dark from whatever is behind the
/// window, which can turn text unreadable. This follows the app's appearance
/// instead, with a tint of that appearance to keep the desktop soft.
@available(macOS 26, *)
private final class SettingsSlabView: NSGlassEffectView {
    private var appearanceObservation: NSKeyValueObservation?
    private var optionsObserver: NSObjectProtocol?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopFollowing()
        guard window != nil else { return }
        follow()
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.follow() }
        }
        optionsObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.follow() }
        }
    }

    private func stopFollowing() {
        appearanceObservation = nil
        optionsObserver.map(NSWorkspace.shared.notificationCenter.removeObserver)
        optionsObserver = nil
    }

    private func follow() {
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        // macOS draws a hard black line around a dark window, which shows up against
        // the glass. A light one only gets the soft shadow, so the frame stays light
        // and just the glass and what is on it turn dark.
        window?.appearance = NSAppearance(named: .aqua)
        tintColor = SettingsGlass.tint(isDark: isDark)
    }
}

extension View {
    /// Puts this view on glass of the given shape.
    func settingsGlass<S: Shape>(_ shape: S, role: SettingsGlass.Role = .surface) -> some View {
        modifier(SettingsGlassModifier(shape: shape, role: role))
    }

    /// A push button that matches the glass around it.
    @ViewBuilder
    func settingsButtonStyle() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }
}

private struct SettingsGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let role: SettingsGlass.Role

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background {
                shape.fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(shape.stroke(Color.primary.opacity(contrast == .increased ? 0.55 : 0.18), lineWidth: 1))
            }
        } else if #available(macOS 26, *) {
            content
                .glassEffect(.regular.interactive(role == .lens), in: shape)
                .overlay {
                    if contrast == .increased { shape.stroke(Color.primary.opacity(0.55), lineWidth: 1) }
                }
        } else {
            content.background {
                switch role {
                case .surface: shape.fill(.regularMaterial).overlay(shape.stroke(rim, lineWidth: 0.5))
                case .lens: shape.fill(.thickMaterial).shadow(color: .black.opacity(0.12), radius: 2, y: 0.5)
                }
            }
        }
    }

    private var rim: Color {
        if contrast == .increased { return .primary.opacity(0.55) }
        return .white.opacity(colorScheme == .dark ? 0.14 : 0.6)
    }
}

/// Cards in two columns when there is room and one when there is not. Each
/// goes to the shorter column; a card marked `settingsFullWidth()` spans both.
struct SettingsCardGrid: Layout {
    static let spacing: CGFloat = 16
    static let minColumnWidth: CGFloat = 440

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? Self.minColumnWidth
        return CGSize(width: width, height: frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        Self.arrange(width: width, items: subviews.map { subview in
            (subview[SettingsFullWidthKey.self], { width in
                subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            })
        })
    }

    static func arrange(width: CGFloat, items: [(fullWidth: Bool, height: (CGFloat) -> CGFloat)]) -> [CGRect] {
        let twoColumns = width >= minColumnWidth * 2 + spacing
        let columnWidth = twoColumns ? (width - spacing) / 2 : width
        // Where the next card in each column starts.
        var tops: [CGFloat] = [0, 0]
        return items.map { item in
            if item.fullWidth || !twoColumns {
                let frame = CGRect(x: 0, y: max(tops[0], tops[1]), width: width, height: item.height(width))
                tops = [frame.maxY + spacing, frame.maxY + spacing]
                return frame
            }
            let column = tops[1] < tops[0] ? 1 : 0
            let frame = CGRect(
                x: column == 0 ? 0 : columnWidth + spacing, y: tops[column],
                width: columnWidth, height: item.height(columnWidth)
            )
            tops[column] = frame.maxY + spacing
            return frame
        }
    }
}

private struct SettingsFullWidthKey: LayoutValueKey {
    static let defaultValue = false
}

extension View {
    /// Spans both columns of a `SettingsCardGrid`.
    func settingsFullWidth() -> some View {
        layoutValue(key: SettingsFullWidthKey.self, value: true)
    }
}
