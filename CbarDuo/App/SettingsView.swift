import ServiceManagement
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case indicator
    case popover
    case desktopWidget
    case network
    case general
    #if DEBUG
    case debug
    #endif

    var id: String { rawValue }

    var title: String {
        switch self {
        case .indicator: localized("Indicator")
        case .popover: localized("Popover")
        case .desktopWidget: localized("Desktop Widget")
        case .network: localized("Network")
        case .general: localized("General")
        #if DEBUG
        case .debug: "Debug"
        #endif
        }
    }

    var symbol: String {
        switch self {
        case .indicator: "sparkles"
        case .popover: "list.bullet.rectangle"
        case .desktopWidget: "macwindow"
        case .network: "network"
        case .general: "gearshape"
        #if DEBUG
        case .debug: "ladybug"
        #endif
        }
    }

    var subtitle: String {
        switch self {
        case .indicator: localized("The ring, the bar and the icon in your menu bar.")
        case .popover: localized("What you see when you open CbarDuo.")
        case .desktopWidget: localized("CbarDuo on your desktop.")
        case .network: localized("Open blocked sites and choose a DNS server.")
        case .general: localized("Startup, microphone, language and updates.")
        #if DEBUG
        case .debug: "Development diagnostics."
        #endif
        }
    }
}

struct SettingsView: View {
    /// The app's live status, used by the Indicator preview. Nil falls back to sample data.
    var statusStore: SystemStatusStore?

    @AppStorage(PreferenceKeys.showBatteryPercentage) private var showBatteryPercentage = true
    @AppStorage(PreferenceKeys.animationsEnabled) private var animationsEnabled = true
    @AppStorage(PreferenceKeys.menuBarIconScale) private var menuBarIconScale = MenuBarIconSize.defaultScale
    @AppStorage(PreferenceKeys.batteryColorCoding) private var batteryColorCoding = false
    @AppStorage(PreferenceKeys.adaptiveRingPriority) private var adaptiveRingPriorityRaw = PerformancePreference.automatic.rawValue
    @AppStorage(PreferenceKeys.adaptiveRingColorCoding) private var adaptiveRingColorCoding = false
    @AppStorage(PreferenceKeys.adaptiveRingWhenCharged) private var adaptiveRingWhenCharged = false
    @AppStorage(PreferenceKeys.openOnHover) private var openOnHover = false
    @AppStorage(PreferenceKeys.showInDock) private var showInDock = false
    @AppStorage(PreferenceKeys.micShortcut) private var micShortcutEnabled = false
    @AppStorage(PreferenceKeys.micShortcutKeys) private var micShortcutKeys = ""
    @State private var micShortcutRejected = false
    @AppStorage(PreferenceKeys.showDesktopWidget) private var showDesktopWidget = false
    @AppStorage(PreferenceKeys.desktopWidgetCustomDots) private var desktopWidgetCustomDots = DesktopWidgetDotsSource.volume.rawValue
    @AppStorage(PreferenceKeys.desktopWidgetCustomCenter) private var desktopWidgetCustomCenter = DesktopWidgetCenterSource.network.rawValue
    @AppStorage(PreferenceKeys.desktopWidgetCustomRing) private var desktopWidgetCustomRing = DesktopWidgetRingSource.battery.rawValue
    @AppStorage(PreferenceKeys.desktopWidgetSize) private var desktopWidgetSize = DesktopWidgetSize.medium.rawValue
    @AppStorage(PreferenceKeys.showBatteryPercentageInMenuBar) private var showBatteryPercentageInMenuBar = false
    @AppStorage(PreferenceKeys.appLanguage) private var appLanguage = ""
    @AppStorage(PreferenceKeys.appearance) private var appearanceRaw = AppAppearance.system.rawValue
    @AppStorage(PreferenceKeys.iconThickness) private var iconThicknessRaw = IconThickness.regular.rawValue
    @AppStorage(PreferenceKeys.barSlot) private var barSlotRaw = IndicatorBarSlot.volume.rawValue
    @AppStorage(PreferenceKeys.popoverHiddenTabs) private var hiddenTabsRaw = ""
    @AppStorage(PreferenceKeys.barStyle) private var barStyleRaw = IndicatorBarStyle.dotted.rawValue
    @AppStorage(PreferenceKeys.barFill) private var barFillRaw = IndicatorBarFill.classic.rawValue
    @ObservedObject private var usageMonitor = SystemUsageMonitor.shared
    @ObservedObject private var updateController = UpdateController.shared
    @ObservedObject private var micShortcut = MicShortcut.shared
    @StateObject private var launchAtLogin = LaunchAtLoginService()
    @ObservedObject private var adaptiveRingMonitor = AdaptiveRingMonitor.shared
    @State private var page: SettingsPage
    private let deviceContextService = DeviceContextService()
    #if DEBUG
    @AppStorage(PreferenceKeys.simulateDesktopMac) private var simulateDesktopMac = false
    #endif

    init(statusStore: SystemStatusStore? = nil, initialPage: SettingsPage = .indicator) {
        self.statusStore = statusStore
        _page = State(initialValue: initialPage)
    }

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(page: $page, version: appVersion)
                .frame(width: 220)
                .padding([.top, .bottom, .leading], 10)
            detail
        }
        .frame(
            minWidth: SettingsPresenter.minimumSize.width, maxWidth: .infinity,
            minHeight: SettingsPresenter.minimumSize.height, maxHeight: .infinity
        )
        .ignoresSafeArea()
        .focusRingsDisabled()
        .background(SettingsWindowConfigurator())
        .onAppear {
            NSApp.activate(ignoringOtherApps: true)
            launchAtLogin.refresh()
            if showsAdaptiveRingSettings {
                adaptiveRingMonitor.setPreference(adaptiveRingPriority.wrappedValue)
            }
        }
        .onChange(of: adaptiveRingPriorityRaw) {
            if showsAdaptiveRingSettings {
                adaptiveRingMonitor.setPreference(adaptiveRingPriority.wrappedValue)
            }
        }
        .onChange(of: appearanceRaw) {
            AppAppearance.applyCurrent()
        }
    }

    // MARK: - Detail

    private static let previewFade: CGFloat = 16

    private var detail: some View {
        VStack(spacing: 0) {
            // The preview stays in view while the settings that change it scroll.
            if page == .indicator {
                HStack(alignment: .top, spacing: 16) {
                    SettingsPageHeader(page: page)
                    Spacer(minLength: 0)
                    indicatorPreview.padding(.top, -14)
                }
                .settingsPageWidth()
                .padding(.top, 52)
                .padding(.bottom, 6)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if page != .indicator { SettingsPageHeader(page: page) }
                    SettingsCardGrid {
                        switch page {
                        case .indicator: indicatorPage
                        case .popover: popoverPage
                        case .desktopWidget: desktopWidgetPage
                        case .network: NetworkSettingsPage()
                        case .general: generalPage
                        #if DEBUG
                        case .debug: debugPage.settingsFullWidth()
                        #endif
                        }
                    }
                }
                .settingsPageWidth()
                .padding(.top, page == .indicator ? Self.previewFade : 52)
                .padding(.bottom, 24)
            }
            // Cards fade out under the preview instead of being cut off in a line.
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: page == .indicator ? Self.previewFade : 0)
                    Color.black
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Indicator

    private var indicatorPreview: some View {
        HStack(spacing: 22) {
            if let statusStore {
                LiveIndicatorPreviewTile(statusStore: statusStore, style: previewStyle, usageMonitor: usageMonitor)
            } else {
                IndicatorPreviewTile(title: localized("Live"), status: Self.sampleStatus, style: previewStyle, barValue: sampleBarValue)
            }
            IndicatorPreviewTile(title: localized("Charging"), status: previewStatus(percentage: 64, pluggedIn: true), style: previewStyle, barValue: sampleBarValue)
            IndicatorPreviewTile(title: localized("Low"), status: previewStatus(percentage: 12, pluggedIn: false), style: previewStyle, barValue: sampleBarValue)
        }
        .fixedSize()
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
        .settingsGlass(RoundedRectangle(cornerRadius: SettingsGlass.cardRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("Preview"))
    }

    @ViewBuilder
    private var indicatorPage: some View {
        SettingsCard(title: localized("Ring"), symbol: "circle.dashed") {
            SettingsToggleRow(
                title: localized("Show Percentage"),
                hint: localized("Show the battery level above the menu bar icon."),
                isOn: $showBatteryPercentageInMenuBar
            )
            if showsBatteryRingSettings {
                SettingsToggleRow(
                    title: localized("Battery Color Coding"),
                    hint: localized("Yellow in Low Power Mode and red below 20%. The ring is always green on power."),
                    isOn: $batteryColorCoding
                )
                SettingsToggleRow(
                    title: localized("Adaptive Ring When Charged"),
                    hint: localized("Once fully charged on power, show system activity instead of the battery."),
                    isOn: $adaptiveRingWhenCharged
                )
            }
        }

        if showsAdaptiveRingSettings {
            SettingsCard(
                title: localized("Adaptive Ring"),
                symbol: "gauge.medium",
                footer: localized("Used only when multiple system conditions need attention. Critical conditions can still take priority.")
            ) {
                SettingsRow(title: localized("Adaptive Ring Priority")) {
                    Picker(localized("Adaptive Ring Priority"), selection: adaptiveRingPriority) {
                        ForEach(PerformancePreference.allCases, id: \.self) { preference in
                            Text(preference.localizedDisplayName).tag(preference)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                SettingsToggleRow(
                    title: localized("Adaptive Ring Color Coding"),
                    isOn: $adaptiveRingColorCoding
                )
            }
        }

        barSection

        SettingsCard(
            title: localized("Icon"),
            symbol: "menubar.rectangle",
            footer: localized("Choose a preset or fine-tune CbarDuo to better match your menu bar.")
        ) {
            SettingsRow(title: localized("Thickness")) {
                SettingsSegmentedControl(
                    selection: $iconThicknessRaw,
                    options: IconThickness.allCases.map { ($0.rawValue, $0.title) }
                )
                .accessibilityLabel(localized("Ring thickness"))
            }
            SettingsRow(title: localized("Icon Size")) {
                SettingsSegmentedControl(
                    selection: iconSizePreset,
                    options: [
                        (MenuBarIconSize.minimumScale, localized("Small")),
                        (MenuBarIconSize.defaultScale, localized("Default")),
                        (MenuBarIconSize.largeScale, localized("Large")),
                        (MenuBarIconSize.extraLargeScale, localized("Extra Large"))
                    ]
                )
                .accessibilityLabel(localized("Menu bar icon size"))
            }
            SettingsRow(title: localized("Fine-tune")) {
                HStack(spacing: 10) {
                    Slider(
                        value: resolvedMenuBarIconScale,
                        in: MenuBarIconSize.minimumScale...MenuBarIconSize.maximumScale,
                        step: MenuBarIconSize.step
                    )
                    .frame(width: 170)
                    .accessibilityLabel(localized("Menu bar icon size"))
                    .accessibilityValue(iconScalePercentText)
                    Text(iconScalePercentText)
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
            }
            SettingsToggleRow(
                title: localized("Enable animations"),
                isOn: $animationsEnabled
            )
        }
    }

    // MARK: Bar

    @ViewBuilder
    private var barSection: some View {
        SettingsCard(
            title: localized("Bar"),
            symbol: "circle.bottomhalf.filled",
            footer: localized("The bar under the ring. Network Activity, Memory and Disk are measured only while chosen.")
        ) {
            SettingsRow(title: localized("Slot")) {
                Picker(localized("Slot"), selection: $barSlotRaw) {
                    ForEach(IndicatorBarSlot.allCases, id: \.self) { slot in
                        Label(slot.title, systemImage: slot.symbol).tag(slot.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
            SettingsRow(title: localized("Style")) {
                BarOptionPicker(
                    selection: $barStyleRaw,
                    options: IndicatorBarStyle.allCases.map { style in
                        BarOptionPicker.Option(id: style.rawValue, title: style.title, style: style, fill: .classic)
                    }
                )
            }
            SettingsRow(title: localized("Fill Style")) {
                BarOptionPicker(
                    selection: $barFillRaw,
                    options: IndicatorBarFill.allCases.map { fill in
                        BarOptionPicker.Option(
                            id: fill.rawValue,
                            title: fill.title,
                            style: IndicatorBarStyle(rawValue: barStyleRaw) ?? .dotted,
                            fill: fill
                        )
                    }
                )
            }
        }
    }

    /// Bar shown in the sample preview tiles when the slot is not Volume.
    private var sampleBarValue: IndicatorBarValue? {
        (IndicatorBarSlot(rawValue: barSlotRaw) ?? .volume) == .volume ? nil : IndicatorBarValue(level: 0.62)
    }

    // MARK: Popover

    @ViewBuilder
    private var popoverPage: some View {
        SettingsCard(title: localized("Rows"), symbol: "list.bullet", footer: localized("Choose which sections the popover shows.")) {
            ForEach(Array(PopoverTab.allCases.enumerated()), id: \.element) { index, tab in
                popoverRowToggle(tab)
            }
        }

        SettingsCard(title: localized("Content"), symbol: "textformat") {
            SettingsToggleRow(
                title: localized("Show battery percentage in popover"),
                isOn: $showBatteryPercentage
            )
        }

        SettingsCard(title: localized("Behavior"), symbol: "cursorarrow") {
            SettingsToggleRow(
                title: localized("Open on Hover"),
                hint: localized("Open CbarDuo when the pointer moves over the menu bar icon."),
                isOn: $openOnHover
            )
        }
    }

    private func popoverRowToggle(_ tab: PopoverTab) -> some View {
        let hidden = Set(hiddenTabsRaw.split(separator: ",").map(String.init))
        let isVisible = !hidden.contains(tab.rawValue)
        let isLastVisible = isVisible && PopoverTab.visible(hiddenRaw: hiddenTabsRaw) == [tab]
        return HStack(spacing: 12) {
            PopoverTabIcon(tab: tab, size: 14)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(tab.title)
                .font(.system(size: 13))
            Spacer(minLength: 12)
            Toggle(tab.title, isOn: Binding(
                get: { isVisible },
                set: { show in
                    var updated = hidden
                    if show { updated.remove(tab.rawValue) } else { updated.insert(tab.rawValue) }
                    hiddenTabsRaw = PopoverTab.allCases.map(\.rawValue).filter(updated.contains).joined(separator: ",")
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .disabled(isLastVisible)
            .help(isLastVisible ? localized("At least one section stays visible.") : "")
        }
        .padding(.vertical, 4)
        .frame(minHeight: 40)
    }

    // MARK: Desktop Widget

    @ViewBuilder
    private var desktopWidgetPage: some View {
        SettingsCard(title: localized("General"), symbol: "macwindow") {
            SettingsToggleRow(
                title: localized("Show on Desktop"),
                hint: localized("Show CbarDuo on the desktop. Click it to switch modes, drag it to move it."),
                isOn: $showDesktopWidget
            )
            if showDesktopWidget {
                SettingsRow(title: localized("Widget Size")) {
                    SettingsSegmentedControl(
                        selection: $desktopWidgetSize,
                        options: DesktopWidgetSize.allCases.map { ($0.rawValue, $0.title) }
                    )
                }
            }
        }

        if showDesktopWidget, DesktopWidgetMode.releasedModes.contains(.custom) {
            SettingsCard(title: localized("Custom Mode"), symbol: "slider.horizontal.3") {
                SettingsRow(title: localized("Custom Mode Ring")) {
                    menuPicker(localized("Custom Mode Ring"), selection: $desktopWidgetCustomRing) {
                        ForEach(DesktopWidgetRingSource.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                    }
                }
                SettingsRow(title: localized("Custom Mode Center")) {
                    menuPicker(localized("Custom Mode Center"), selection: $desktopWidgetCustomCenter) {
                        ForEach(DesktopWidgetCenterSource.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                    }
                }
                SettingsRow(title: localized("Custom Mode Dots")) {
                    menuPicker(localized("Custom Mode Dots"), selection: $desktopWidgetCustomDots) {
                        ForEach(DesktopWidgetDotsSource.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                    }
                }
            }
        }
    }

    // MARK: General

    @ViewBuilder
    private var generalPage: some View {
        SettingsCard(title: "CbarDuo", symbol: "gearshape") {
            SettingsRow(title: localized("Language")) {
                menuPicker(localized("Language"), selection: $appLanguage) {
                    ForEach(AppLanguage.allCases, id: \.self) { Text($0.displayName).tag($0.rawValue) }
                }
            }
            SettingsRow(title: localized("Appearance")) {
                SettingsSegmentedControl(
                    selection: $appearanceRaw,
                    options: AppAppearance.allCases.map { ($0.rawValue, $0.title) }
                )
                .accessibilityLabel(localized("Appearance"))
            }
            SettingsToggleRow(
                title: localized("Launch CbarDuo at login"),
                hint: launchAtLogin.requiresApproval
                    ? localized("Approval is required in System Settings → General → Login Items.")
                    : nil,
                isOn: Binding(get: { launchAtLogin.isEnabled }, set: launchAtLogin.setEnabled)
            )
            if let errorMessage = launchAtLogin.errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .padding(.vertical, 8)
            }
            SettingsToggleRow(
                title: localized("Show in Dock"),
                hint: localized("Show the CbarDuo icon in the Dock. Clicking it opens Settings."),
                isOn: $showInDock
            )
        }

        SettingsCard(title: localized("Microphone"), symbol: "mic") {
            SettingsToggleRow(
                title: localized("Mute Shortcut"),
                hint: micShortcut.isUnavailable
                    ? localized("%@ is already used by another app.", micShortcutLabel)
                    : localized("Press %@ in any app to mute or unmute the microphone.", micShortcutLabel),
                isOn: $micShortcutEnabled
            )
            if micShortcutEnabled {
                SettingsRow(
                    title: localized("Shortcut"),
                    hint: micShortcutRejected
                        ? localized("That would block a key other apps use. Add ⌃ or ⌥, or use the right ⌘.")
                        : localized("Click the keys, then press new ones. Esc cancels.")
                ) {
                    ShortcutRecorder(
                        label: micShortcutLabel,
                        isDefault: KeyShortcut(rawValue: micShortcutKeys) == nil,
                        onRecord: { shortcut in
                            micShortcutRejected = !shortcut.isAllowed
                            // Recording the default goes back to it, so it keeps following the layout.
                            if shortcut.isAllowed { micShortcutKeys = shortcut == .micDefault ? "" : shortcut.rawValue }
                            return shortcut.isAllowed
                        },
                        onReset: {
                            micShortcutRejected = false
                            micShortcutKeys = ""
                        }
                    )
                }
            }
        }

        SettingsCard(title: localized("Updates"), symbol: "arrow.down.circle") {
            SettingsToggleRow(
                title: localized("Automatically check for updates"),
                isOn: automaticUpdatesBinding
            )
            SettingsRow(title: localized("Version %@", appVersion)) {
                Button(localized("Check for Updates…")) {
                    updateController.checkForUpdates()
                }
                .settingsButtonStyle()
                .disabled(!updateController.canCheckForUpdates)
            }
        }
    }

    #if DEBUG
    private var debugPage: some View {
        Form {
            if !MarketingCaptureMode.isEnabled {
                DebugPerformanceDiagnosticsView()
                DebugDuoGlyphTuningView()
            }
        }
        .formStyle(.grouped)
        .frame(minHeight: 700)
    }
    #endif

    // MARK: - Helpers

    private func menuPicker<Value: Hashable, Options: View>(
        _ title: String,
        selection: Binding<Value>,
        @ViewBuilder options: () -> Options
    ) -> some View {
        Picker(title, selection: selection, content: options)
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
    }

    private var previewStyle: IndicatorPreviewStyle {
        IndicatorPreviewStyle(
            showPercentage: showBatteryPercentageInMenuBar,
            colorCoding: batteryColorCoding
        )
    }

    private func previewStatus(percentage: Int, pluggedIn: Bool) -> SystemStatus {
        var status = statusStore?.status ?? Self.sampleStatus
        status.battery = BatteryStatus(
            percentage: percentage,
            isCharging: pluggedIn,
            isPluggedIn: pluggedIn,
            isFullyCharged: false,
            isAvailable: true
        )
        return status
    }

    static let sampleStatus = SystemStatus(
        battery: BatteryStatus(percentage: 80, isCharging: false, isPluggedIn: false, isFullyCharged: false, isAvailable: true),
        network: NetworkStatus(isAvailable: true, isConnected: true, transport: .wifi, interfaceName: "en0", isWiFiPoweredOn: true, ssid: nil, rssi: -45),
        audio: AudioStatus(
            isAvailable: true,
            defaultOutput: AudioDeviceStatus(uid: "preview", name: "Speakers", transport: .builtIn, isAlive: true),
            volume: OutputVolumeStatus(level: 0.6, isMuted: false, isSettable: true),
            connectedBluetoothOutputs: []
        ),
        bluetooth: BluetoothStatus(isAvailable: true, isPoweredOn: true)
    )

    private var micShortcutLabel: String {
        (KeyShortcut(rawValue: micShortcutKeys) ?? .micDefault).label
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    private var iconScalePercentText: String {
        localized("%d%%", Int((MenuBarIconSize.resolve(menuBarIconScale) * 100).rounded()))
    }

    private var iconSizePreset: Binding<Double> {
        Binding(
            get: { MenuBarIconSize.resolve(menuBarIconScale) },
            set: { menuBarIconScale = MenuBarIconSize.resolve($0) }
        )
    }

    private var automaticUpdatesBinding: Binding<Bool> {
        Binding(
            get: { updateController.automaticallyChecksForUpdates },
            set: { updateController.automaticallyChecksForUpdates = $0 }
        )
    }

    private var adaptiveRingPriority: Binding<PerformancePreference> {
        Binding(
            get: { PerformancePreference(rawValue: adaptiveRingPriorityRaw) ?? .automatic },
            set: { adaptiveRingPriorityRaw = $0.rawValue }
        )
    }

    private var resolvedMenuBarIconScale: Binding<Double> {
        Binding(
            get: { MenuBarIconSize.resolve(menuBarIconScale) },
            set: { menuBarIconScale = MenuBarIconSize.resolve($0) }
        )
    }

    private var showsAdaptiveRingSettings: Bool {
        #if DEBUG
        AdaptiveRingSettingsEligibility.isEligible(
            for: deviceContextService.current(),
            simulateDesktop: simulateDesktopMac
        )
        #else
        AdaptiveRingSettingsEligibility.isEligible(for: deviceContextService.current())
        #endif
    }

    private var showsBatteryRingSettings: Bool {
        #if DEBUG
        deviceContextService.current(simulateDesktop: simulateDesktopMac).ringBehavior == .batteryRing
        #else
        deviceContextService.current().ringBehavior == .batteryRing
        #endif
    }
}

private extension View {
    /// Pages stop growing here and center, as a reading column does.
    func settingsPageWidth() -> some View {
        padding(.horizontal, 28)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - Indicator preview

struct IndicatorPreviewStyle: Equatable {
    var showPercentage: Bool
    var colorCoding: Bool
}

struct IndicatorPreviewTile: View {
    let title: String
    let status: SystemStatus
    let style: IndicatorPreviewStyle
    var barValue: IndicatorBarValue?

    var body: some View {
        VStack(spacing: 4) {
            DuoGlyphView(
                status: status,
                metrics: DuoGlyphMetrics.standard.sized(42),
                animationsEnabled: false,
                batteryColorCodingEnabled: style.colorCoding,
                showBatteryPercentage: style.showPercentage,
                barValue: barValue
            )
            .frame(width: 42, height: 42)
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

/// The "Live" preview tile, following the app's real status as it changes.
private struct LiveIndicatorPreviewTile: View {
    @ObservedObject var statusStore: SystemStatusStore
    let style: IndicatorPreviewStyle
    @ObservedObject var usageMonitor: SystemUsageMonitor
    @AppStorage(PreferenceKeys.barSlot) private var barSlotRaw = IndicatorBarSlot.volume.rawValue

    var body: some View {
        IndicatorPreviewTile(
            title: localized("Live"),
            status: statusStore.status,
            style: style,
            barValue: IndicatorBarValue.make(
                slot: IndicatorBarSlot(rawValue: barSlotRaw) ?? .volume,
                networkSpeed: statusStore.networkSpeed,
                memoryUsed: usageMonitor.memoryUsed,
                diskUsed: usageMonitor.diskUsed
            )
        )
    }
}
