import AppKit
import Carbon.HIToolbox
import Combine

/// A system-wide shortcut that mutes and unmutes the microphone.
///
/// A registered hot key needs no permission and is taken out of the keyboard
/// stream, so it never also types into the app in front. macOS can't tell left
/// from right in one, so a shortcut that needs a right-hand modifier is only
/// registered while that modifier is held.
@MainActor
final class MicShortcut: ObservableObject {
    static let shared = MicShortcut()

    @Published private(set) var shortcut = KeyShortcut.micDefault
    /// macOS refused the keys, usually because another app has them.
    @Published private(set) var isUnavailable = false
    var onPress: (() -> Void)?

    /// Set while new keys are recorded, so the current ones can be pressed too.
    var isPaused = false {
        didSet { if isPaused != oldValue { restart() } }
    }

    private(set) var isEnabled = false
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var modifierMonitors: [Any] = []
    private var layoutObserver: NSObjectProtocol?

    /// The hot key is registered right now.
    var isArmed: Bool { hotKey != nil }

    /// Nil `shortcut` means the default, which follows the keyboard layout.
    func configure(isEnabled: Bool, shortcut custom: KeyShortcut?) {
        let shortcut = custom ?? .micDefault
        observeLayout(isEnabled && custom == nil)
        guard isEnabled != self.isEnabled || shortcut != self.shortcut else { return }
        self.isEnabled = isEnabled
        self.shortcut = shortcut
        restart()
    }

    private func restart() {
        modifierMonitors.forEach(NSEvent.removeMonitor)
        modifierMonitors = []
        unregister()
        isUnavailable = false
        guard isEnabled, !isPaused else { return }

        installHandler()
        isUnavailable = !register()
        guard !shortcut.rightSide.isEmpty else { return }
        unregister()
        // One sees other apps' events, the other this app's own.
        modifierMonitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { event in
                MainActor.assumeIsolated { MicShortcut.shared.modifiersChanged(event.modifierFlags) }
            },
            NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
                MainActor.assumeIsolated { MicShortcut.shared.modifiersChanged(event.modifierFlags) }
                return event
            },
        ].compactMap { $0 }
    }

    func modifiersChanged(_ flags: NSEvent.ModifierFlags) {
        guard isEnabled, !isPaused, !shortcut.rightSide.isEmpty else { return }
        if shortcut.rightSide.isSubset(of: KeyShortcut.Modifiers(rightSideOf: flags)) {
            if hotKey == nil { _ = register() }
        } else {
            unregister()
        }
    }

    private func register() -> Bool {
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            EventHotKeyID(signature: 0x4362_4475, id: 1), // "CbDu"
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
        if status != noErr { hotKey = nil }
        return status == noErr
    }

    private func unregister() {
        hotKey.map { _ = UnregisterEventHotKey($0) }
        hotKey = nil
    }

    private func installHandler() {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // This is the app's only hot key, so there is no telling them apart.
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { MicShortcut.shared.onPress?() }
            return noErr
        }, 1, &pressed, nil, &handler)
    }

    /// M is on another key in some layouts, such as French.
    private func observeLayout(_ observe: Bool) {
        guard observe != (layoutObserver != nil) else { return }
        let center = DistributedNotificationCenter.default()
        if observe {
            layoutObserver = center.addObserver(
                forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
                object: nil,
                queue: .main
            ) { _ in
                Task { @MainActor in
                    guard MicShortcut.shared.layoutObserver != nil else { return }
                    MicShortcut.shared.configure(isEnabled: true, shortcut: nil)
                }
            }
        } else {
            layoutObserver.map(center.removeObserver)
            layoutObserver = nil
        }
    }
}
