import AppKit
import SwiftUI

/// The window policy every regular CbarDuo window should have. SwiftUI's
/// Settings scene creates its window fixed to the content size: no
/// resizable flag, and content size limits that clamp resizing even if the
/// flag is added. Both have to be lifted, and AppDelegate re-applies this
/// whenever a non-panel window becomes key in case the scene's layout
/// pass strips it again.
enum SettingsWindowPolicy {
    static func configure(_ window: NSWindow) {
        window.styleMask.insert(.resizable)
        window.styleMask.insert(.miniaturizable)
        window.minSize = SettingsPresenter.minimumSize
        window.contentMinSize = SettingsPresenter.minimumSize
        window.contentMaxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        // The decisive part: SettingsView observes live objects
        // (AdaptiveRingMonitor), so the scene re-renders on its own while
        // the window sits open — and every render makes the hosting
        // controller push the view's preferred content size back into the
        // window, silently re-locking it. That is why resizing worked
        // briefly after opening (and once per resize) and then died.
        // Empty sizingOptions stops the hosting view from pushing sizes at
        // all; the frame minimums above remain the only floor.
        // (`SettingsPresenter` does that for the window it creates.)
        if window.identifier == SettingsPresenter.windowIdentifier { applyChrome(to: window) }
    }

    /// No visible title: the sidebar runs under the traffic lights, and the window is clear
    /// so its glass is all there is. The empty toolbar makes the title bar tall enough for
    /// the traffic lights to sit inside the sidebar.
    static func applyChrome(to window: NSWindow) {
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isOpaque = false
        window.backgroundColor = .clear
        if window.toolbar == nil {
            window.toolbar = NSToolbar(identifier: "CbarDuoSettings")
            window.toolbarStyle = .unified
        }
    }
}

/// Owns the app's real Settings window, created and managed by hand.
///
/// The SwiftUI Settings scene cannot be used for this window: its scene
/// machinery re-asserts the window's style mask after the view's frequent
/// re-renders (SettingsView observes AdaptiveRingMonitor), silently
/// stripping `.resizable` — visibly, the green traffic-light button
/// disappears a little while after the window opens and resizing dies
/// with it. Policy re-application from outside could never win that
/// fight reliably, so the window the app actually presents is this one;
/// the declared Settings scene remains only as structural plumbing.
@MainActor
enum SettingsPresenter {
    static let minimumSize = NSSize(width: 700, height: 480)
    static let defaultSize = NSSize(width: 800, height: 640)
    static let windowIdentifier = NSUserInterfaceItemIdentifier("CbarDuoSettings")

    /// The app's live status, handed to the Indicator preview. Set once at launch.
    static weak var statusStore: SystemStatusStore?
    private static var window: NSWindow?
    private static var closeObserver: NSObjectProtocol?

    static func show() {
        NSApp.activate(ignoringOtherApps: true)
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = makeWindow()
        if !window.setFrameUsingName("CbarDuoSettingsWindowV3") {
            window.center()
        }
        window.setFrameAutosaveName("CbarDuoSettingsWindowV3")
        self.window = window
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { releaseWindow() }
        }
        window.makeKeyAndOrderFront(nil)
    }

    static func makeWindow(initialPage: SettingsPage = .indicator) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: defaultSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.identifier = windowIdentifier
        window.title = localized("CbarDuo Settings")
        SettingsWindowPolicy.applyChrome(to: window)
        window.isMovableByWindowBackground = true
        window.minSize = minimumSize
        window.isReleasedWhenClosed = false
        let hosting = SettingsHostingView(rootView: SettingsRoot(statusStore: statusStore, initialPage: initialPage))
        hosting.sizingOptions = []
        window.contentView = SettingsGlass.backdrop(holding: hosting)
        window.setContentSize(defaultSize)
        return window
    }

    /// Drops the closed window and its SwiftUI view tree. Keeping it around
    /// would hold the whole Settings view graph (and its live observers) in
    /// memory for the rest of the session; reopening rebuilds it, and the
    /// frame autosave name restores its size and position.
    private static func releaseWindow() {
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
            self.closeObserver = nil
        }
        guard let window else { return }
        self.window = nil
        // Detach the content after the close finishes, so AppKit is not
        // tearing down the view it is still closing.
        DispatchQueue.main.async {
            window.contentView = nil
            MemoryRelief.releaseFreedPages()
        }
    }
}

/// Settings, and nothing at all once its window is gone.
private struct SettingsRoot: View {
    let statusStore: SystemStatusStore?
    let initialPage: SettingsPage
    var isClosed = false

    var body: some View {
        if !isClosed { SettingsView(statusStore: statusStore, initialPage: initialPage) }
    }
}

/// Lets tests find the view below.
protocol SettingsContents: NSView {}

/// Empties itself when it leaves its window. macOS sometimes holds on to the
/// view of a closed window, and with it would stay every control on the page.
private final class SettingsHostingView: NSHostingView<SettingsRoot>, SettingsContents {
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        guard newWindow == nil, window != nil else { return }
        rootView.isClosed = true
        layoutSubtreeIfNeeded()
    }
}

/// Applies the policy from inside the Settings view as a first pass (the
/// AppDelegate observer is the persistent one). The configuration must
/// happen when the view actually enters the window
/// (`viewDidMoveToWindow`): configuring from `makeNSView` races window
/// assignment and silently no-ops.
struct SettingsWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> ConfiguratorView {
        ConfiguratorView()
    }

    func updateNSView(_ nsView: ConfiguratorView, context: Context) {
        nsView.configure()
    }

    final class ConfiguratorView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configure()
        }

        func configure() {
            guard let window else { return }
            SettingsWindowPolicy.configure(window)
        }
    }
}
