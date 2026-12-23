import SwiftUI

/// The microphone's level; clicking the glyph mutes it, like the speaker glyph
/// in the Volume tab.
struct MicLevelRow: View {
    let microphone: OutputVolumeStatus
    let onSetVolume: (Double) -> Void
    let onSetMuted: (Bool) -> Void

    var body: some View {
        if microphone.isSettable, let level = microphone.level {
            FaderSlider(
                level: level,
                isMuted: microphone.isMuted,
                symbol: symbol,
                onChange: onSetVolume,
                onIconTap: toggleMute
            )
            .help(muteTitle)
            .accessibilityLabel(localized("Input volume"))
            .accessibilityValue(microphone.isSilent
                ? localized("Microphone muted")
                : localized("%d%%", Int((level * 100).rounded())))
            .accessibilityAction(named: muteTitle, toggleMute)
        } else {
            HStack(spacing: 8) {
                if microphone.canBeSilenced {
                    Button(action: toggleMute) {
                        Image(systemName: symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .background(.primary.opacity(0.12), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(muteTitle)
                    .accessibilityLabel(muteTitle)
                }
                Text(microphone.isSilent ? localized("Microphone muted") : localized("Controlled by device"))
                    .font(PopoverFont.detail)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        }
    }

    private var symbol: String { microphone.isSilent ? "mic.slash.fill" : "mic.fill" }

    private var muteTitle: String {
        microphone.isSilent ? localized("Unmute microphone") : localized("Mute microphone")
    }

    private func toggleMute() {
        onSetMuted(!microphone.isSilent)
    }
}

/// Turns the microphone lock on or off.
struct KeepMicrophoneRow: View {
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(localized("Keep This Microphone"))
                    .font(PopoverFont.body)
                Text(localized("When Bluetooth headphones connect, keep using this microphone so they play in full quality."))
                    .font(PopoverFont.detail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityHidden(true)
            Spacer(minLength: 8)
            Toggle(localized("Keep This Microphone"), isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityHint(localized("When Bluetooth headphones connect, keep using this microphone so they play in full quality."))
        }
        .padding(.horizontal, 12)
    }
}
