import AppKit
import SwiftUI

/// The current keys as a button: click it, then press the new ones.
struct ShortcutRecorder: View {
    let label: String
    let isDefault: Bool
    /// False when the keys can't be used; recording then goes on.
    let onRecord: (KeyShortcut) -> Bool
    let onReset: () -> Void

    @State private var monitor: Any?
    private var isRecording: Bool { monitor != nil }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                isRecording ? stop() : start()
            } label: {
                Text(isRecording ? localized("Press keys…") : label)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: 64)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        isRecording ? AnyShapeStyle(Color.accentColor.opacity(0.22)) : AnyShapeStyle(SettingsGlass.wash),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay {
                        if isRecording {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(localized("Shortcut"))
            .accessibilityValue(isRecording ? localized("Press keys…") : label)

            Button {
                stop()
                onReset()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(localized("Reset to Default"))
            .accessibilityLabel(localized("Reset to Default"))
            .disabled(isDefault)
            .opacity(isDefault ? 0.35 : 1)
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    /// The window has the keyboard, so its own events are enough, and none of
    /// them go further than this while recording.
    private func start() {
        MicShortcut.shared.isPaused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let shortcut = KeyShortcut(event: event)
            let isEscape = event.keyCode == 53 && shortcut.modifiers.isEmpty
            if isEscape || onRecord(shortcut) { stop() } else { NSSound.beep() }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        MicShortcut.shared.isPaused = false
    }
}
