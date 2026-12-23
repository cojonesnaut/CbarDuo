import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let isRunningTests: Bool
    private var instanceLock: ApplicationInstanceLock?
    private var statusStore: SystemStatusStore?
    private var desktopWidgetController: DesktopWidgetController?
    private var menuBarController: MenuBarController?
    private var wakeObserver: NSObjectProtocol?
    private var networkNameObserver: AnyCancellable?
    private var dockPreferenceObserver: NSObjectProtocol?
    private var windowPolicyObserver: NSObjectProtocol?
    private var windowResizeObserver: NSObjectProtocol?
    private var hasPresentedDiskImageInstallHelp = false

    #if DEBUG
    private var marketingCaptureObserver: NSObjectProtocol?
    private var marketingPopoverObserver: NSObjectProtocol?
    #endif

    override init() {
        isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        UserDefaults.standard.register(defaults: [
            PreferenceKeys.showBatteryPercentage: true,
            PreferenceKeys.animationsEnabled: true,
            PreferenceKeys.menuBarIconScale: MenuBarIconSize.defaultScale,
            PreferenceKeys.batteryColorCoding: false,
            PreferenceKeys.adaptiveRingWhenCharged: false,
            PreferenceKeys.openOnHover: false,
            PreferenceKeys.keepsMicrophone: false,
            PreferenceKeys.micShortcut: false,
            PreferenceKeys.showInDock: false,
            PreferenceKeys.showBatteryPercentageInMenuBar: false
        ])
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !isRunningTests else { return }
        guard menuBarController == nil else { return }

        let instanceLock = ApplicationInstanceLock()
        guard instanceLock.acquire() else {
            #if DEBUG
            NSLog("[CbarDuo] another instance already owns the menu-bar item")
            #endif
            NSApp.terminate(nil)
            return
        }
        self.instanceLock = instanceLock

        // A menu-bar app with no open window is among the first that macOS
        // quits to free disk space, and the icon then stays gone until the
        // next login. This makes that less likely; it is not a guarantee.
        ProcessInfo.processInfo.disableSuddenTermination()
        ProcessInfo.processInfo.disableAutomaticTermination("CbarDuo stays in the menu bar")

        applyDockPolicy()
        AppAppearance.applyCurrent()
        dockPreferenceObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.applyDockPolicy()
                self?.applyDesktopWidgetPolicy()
                self?.applyMicShortcut()
                AppAppearance.applyCurrent()
            }
        }
        // The SwiftUI Settings scene creates its window outside our control
        // and leaves it non-resizable; re-apply the window policy every time
        // a regular (non-panel) window becomes key, in case the scene's own
        // layout pass strips the flags again.
        windowPolicyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { notification in
            Task { @MainActor in
                guard let window = notification.object as? NSWindow,
                      !(window is NSPanel) else { return }
                SettingsWindowPolicy.configure(window)
            }
        }
        // The Settings scene re-asserts its fixed content size once a live
        // resize ends (the window resizes once, then locks again), so
        // re-apply the policy after every live resize — immediately and
        // once more on the next runloop turn, after the scene's own
        // layout pass has run.
        windowResizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didEndLiveResizeNotification,
            object: nil,
            queue: .main
        ) { notification in
            Task { @MainActor in
                guard let window = notification.object as? NSWindow,
                      !(window is NSPanel) else { return }
                SettingsWindowPolicy.configure(window)
                DispatchQueue.main.async {
                    SettingsWindowPolicy.configure(window)
                }
            }
        }
        let statusStore = SystemStatusStore()
        self.statusStore = statusStore
        SettingsPresenter.statusStore = statusStore
        MicShortcut.shared.onPress = { [weak statusStore] in
            // Nothing was muted: say so rather than leave the microphone live.
            if statusStore?.toggleInputMute() != true { NSSound.beep() }
        }
        applyMicShortcut()
        BlockedSites.shared.start()
        networkNameObserver = statusStore.$status.map(\.network.ssid).removeDuplicates().sink { BlockedSites.shared.network = $0 }
        SystemUsageMonitor.shared.start()
        SystemTabMonitor.shared.startHistory()
        let network = statusStore.status.network
        NetworkTrafficMonitor.shared.setInterface(network.isConnected ? network.interfaceName : nil)
        NetworkTrafficMonitor.shared.start()
        PowerMonitor.shared.start()
        // Drives the history graphs and traffic counter above; started after they subscribe.
        HistoryClock.shared.start()
        PerAppVolumeEngine.shared.start()
        desktopWidgetController = DesktopWidgetController(statusStore: statusStore)
        applyDesktopWidgetPolicy()

        #if DEBUG
        if MarketingCaptureMode.isEnabled {
            statusStore.applyMarketingCaptureState(MarketingCaptureMode.initialState)
            marketingCaptureObserver = DistributedNotificationCenter.default().addObserver(
                forName: MarketingCaptureMode.stateNotification,
                object: nil,
                queue: .main
            ) { [weak statusStore] notification in
                guard let state = notification.userInfo?["state"] as? String else { return }
                Task { @MainActor in
                    statusStore?.applyMarketingCaptureState(state)
                }
            }
        }
        #endif

        let menuBarController = MenuBarController(statusStore: statusStore)
        self.menuBarController = menuBarController
        // Only now, so that the icon doesn't wait for an answer.
        statusStore.requestBluetoothAccess()

        #if DEBUG
        FilmTimelinePlayer.shared.startIfConfigured(store: statusStore, menuBarController: menuBarController)
        #endif

        presentDiskImageInstallHelpIfNeeded()

        #if DEBUG
        if MarketingCaptureMode.isEnabled, MarketingCaptureMode.opensPopover {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak menuBarController] in
                menuBarController?.setPopoverVisibleForMarketingCapture(true)
            }
        }
        if MarketingCaptureMode.isEnabled {
            marketingPopoverObserver = DistributedNotificationCenter.default().addObserver(
                forName: MarketingCaptureMode.popoverNotification,
                object: nil,
                queue: .main
            ) { [weak menuBarController] notification in
                guard let visible = notification.userInfo?["visible"] as? Bool else { return }
                Task { @MainActor in
                    menuBarController?.setPopoverVisibleForMarketingCapture(visible)
                }
            }
        }
        #endif

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak statusStore] _ in
            Task { @MainActor in
                statusStore?.refresh()
            }
        }
    }

    private func applyDesktopWidgetPolicy() {
        let visible = UserDefaults.standard.bool(forKey: PreferenceKeys.showDesktopWidget)
        desktopWidgetController?.setVisible(visible)
    }

    private func applyMicShortcut() {
        MicShortcut.shared.configure(
            isEnabled: UserDefaults.standard.bool(forKey: PreferenceKeys.micShortcut),
            shortcut: UserDefaults.standard.string(forKey: PreferenceKeys.micShortcutKeys).flatMap(KeyShortcut.init)
        )
    }

    private func applyDockPolicy() {
        let wantsDock = UserDefaults.standard.bool(forKey: PreferenceKeys.showInDock)
        let target: NSApplication.ActivationPolicy = wantsDock ? .regular : .accessory
        guard NSApp.activationPolicy() != target else { return }
        NSApp.setActivationPolicy(target)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard UserDefaults.standard.bool(forKey: PreferenceKeys.showInDock) else { return true }
        openSettingsWindow()
        return false
    }

    private func openSettingsWindow() {
        SettingsPresenter.show()
    }

    private func presentDiskImageInstallHelpIfNeeded() {
        guard InstallationLocation.shouldOfferApplicationsHelp(
            bundleURL: Bundle.main.bundleURL,
            hasPresentedThisLaunch: hasPresentedDiskImageInstallHelp
        ) else { return }

        hasPresentedDiskImageInstallHelp = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let alert = NSAlert()
            alert.messageText = localized("CbarDuo is running from the disk image.")
            alert.informativeText = localized("Move CbarDuo to Applications to keep it installed after ejecting the disk image.")
            alert.addButton(withTitle: localized("Open Applications"))
            alert.addButton(withTitle: localized("Not Now"))

            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications", isDirectory: true))
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Ramp adjusted apps back to full before their taps go, so none jumps.
        PerAppVolumeEngine.shared.fadeOutAndStop()
        statusStore?.unmuteInputs()
        BlockedSites.shared.shutdown()
        #if DEBUG
        if let marketingCaptureObserver {
            DistributedNotificationCenter.default().removeObserver(marketingCaptureObserver)
            self.marketingCaptureObserver = nil
        }
        if let marketingPopoverObserver {
            DistributedNotificationCenter.default().removeObserver(marketingPopoverObserver)
            self.marketingPopoverObserver = nil
        }
        #endif

        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let dockPreferenceObserver {
            NotificationCenter.default.removeObserver(dockPreferenceObserver)
            self.dockPreferenceObserver = nil
        }
        menuBarController?.invalidate()
        menuBarController = nil
        statusStore = nil
        instanceLock?.release()
        instanceLock = nil
    }
}
