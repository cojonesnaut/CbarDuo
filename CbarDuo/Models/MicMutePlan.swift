import Foundation

/// What to write to a microphone to mute or unmute it. Most have a mute of
/// their own; the rest are silenced by taking their level to zero.
struct MicMutePlan: Equatable {
    /// New value for the device's own mute; nil leaves it alone.
    var mute: Bool?
    /// New level; nil leaves it alone.
    var level: Double?

    /// Used when a microphone at zero is unmuted and no earlier level is known.
    static let fallbackLevel = 0.5

    /// Nil when the device offers no way to do it.
    static func make(muted: Bool, microphone: OutputVolumeStatus, levelBefore: Double?) -> MicMutePlan? {
        guard microphone.canBeSilenced else { return nil }
        if muted {
            return microphone.isMuteSettable ? MicMutePlan(mute: true) : MicMutePlan(level: 0)
        }
        var plan = MicMutePlan(mute: microphone.isMuteSettable ? false : nil)
        // Unmuting a microphone whose level is zero would change nothing.
        if microphone.isSettable, microphone.level == 0 {
            plan.level = levelBefore.flatMap { $0 > 0 ? $0 : nil } ?? fallbackLevel
        }
        return plan
    }
}

extension OutputVolumeStatus {
    /// Nothing gets through, whether muted or turned all the way down.
    var isSilent: Bool { isMuted || level == 0 }

    var canBeSilenced: Bool { isMuteSettable || isSettable }
}
