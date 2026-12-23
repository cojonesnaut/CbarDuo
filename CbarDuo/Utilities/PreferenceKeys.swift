enum PreferenceKeys {
    static let showBatteryPercentage = "showBatteryPercentage"
    static let animationsEnabled = "animationsEnabled"
    static let menuBarIconScale = MenuBarIconSize.preferenceKey
    static let batteryColorCoding = "batteryColorCoding"
    static let adaptiveRingPriority = "adaptiveRingPriority"
    static let adaptiveRingColorCoding = "adaptiveRingColorCoding"
    /// MacBooks only: switch the ring from Battery to the Adaptive Ring once
    /// fully charged on power. Off by default.
    static let adaptiveRingWhenCharged = "cbarDuo.adaptiveRingWhenCharged"
    static let openOnHover = "cbarDuo.openOnHover"
    static let showInDock = "cbarDuo.showInDock"
    static let showBatteryPercentageInMenuBar = "showBatteryPercentageInMenuBar"
    static let appLanguage = "cbarDuo.appLanguage"
    static let showDesktopWidget = "cbarDuo.showDesktopWidget"
    static let desktopWidgetMode = "cbarDuo.desktopWidget.mode"
    static let desktopWidgetCustomDots = "cbarDuo.desktopWidget.customDots"
    static let desktopWidgetCustomCenter = "cbarDuo.desktopWidget.customCenter"
    static let desktopWidgetCustomRing = "cbarDuo.desktopWidget.customRing"
    static let desktopWidgetSize = "cbarDuo.desktopWidget.size"
    static let desktopWidgetFrameX = "cbarDuo.desktopWidget.frameX"
    static let desktopWidgetFrameY = "cbarDuo.desktopWidget.frameY"
    static let popoverTab = "cbarDuo.popoverTab"
    /// Stay on the current microphone when a Bluetooth headset connects. Off by default.
    static let keepsMicrophone = "cbarDuo.keepsMicrophone"
    /// Mute and unmute the microphone from any app. Off by default.
    static let micShortcut = "cbarDuo.micShortcut"
    /// The keys for it, as `KeyShortcut.rawValue`. Unset means the default, right ⌘M.
    static let micShortcutKeys = "cbarDuo.micShortcutKeys"
    static let appearance = "cbarDuo.appearance"
    static let iconThickness = "cbarDuo.iconThickness"
    static let barSlot = "cbarDuo.bar.slot"
    static let popoverHiddenTabs = "cbarDuo.popoverHiddenTabs"
    /// Network speeds in bits instead of bytes.
    static let networkSpeedInBits = "cbarDuo.networkSpeedInBits"
    /// `BlockedSitesConfig` as JSON. Off by default.
    static let blockedSites = "cbarDuo.blockedSites"
    static let barStyle = "cbarDuo.bar.style"
    static let barFill = "cbarDuo.bar.fill"

    #if DEBUG
    static let simulateDesktopMac = "debug.simulateDesktopMac"
    #endif
}
