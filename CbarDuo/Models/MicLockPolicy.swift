// Adapted from Lithe (https://github.com/aliakpoyraz/lithe).
// Copyright (c) 2026 Ali Akpoyraz. MIT License — see THIRD_PARTY_NOTICES.md.

import Foundation

/// Decides when the input goes back to the microphone that was in use before
/// a Bluetooth headset connected.
///
/// macOS makes a headset's microphone the default input as it connects, and a
/// headset whose microphone is in use plays in call quality. Only that switch
/// is undone: one onto a Bluetooth microphone that has just arrived. Any other
/// change is someone's choice, and the chosen microphone is then the one kept.
///
/// Times are seconds on a monotonic clock (`ProcessInfo.systemUptime`).
struct MicLockPolicy {
    /// How long after a headset arrives a switch to it still counts as the
    /// system's rather than a choice.
    static let window: TimeInterval = 3

    /// macOS can take the input again while a headset settles. Undoing that is
    /// fine; an endless tug of war is not.
    static let maxRevertsPerArrival = 3

    /// The microphone to stay on.
    private(set) var kept: String?

    /// Nil until the first reading: what is connected then has not just arrived.
    private var known: Set<String>?
    private var current: String?
    private var arrivals: [String: (at: TimeInterval, reverts: Int)] = [:]
    /// The kept microphone, when it was the one that disconnected.
    private var lost: (uid: String, at: TimeInterval)?

    /// Picked in CbarDuo, so never mistaken for the system's switch.
    mutating func userChose(_ uid: String) {
        kept = uid
    }

    /// Takes the latest reading of the default input and the microphones that
    /// can be used. Returns the one to switch back to, if any.
    mutating func update(
        current device: AudioDeviceStatus?,
        inputs: [AudioDeviceStatus],
        isEnabled: Bool,
        at now: TimeInterval
    ) -> String? {
        noteArrivals(inputs + [device].compactMap { $0 }, at: now)

        let previous = current
        current = device?.uid
        guard let device, device.uid != previous, device.uid != kept else { return nil }

        guard isEnabled,
              let arrival = arrivals[device.uid],
              now - arrival.at <= Self.window,
              arrival.reverts < Self.maxRevertsPerArrival,
              let kept, inputs.contains(where: { $0.uid == kept }),
              // On a Mac with no microphone of its own the previous input may
              // be some app's virtual device, which would record silence.
              inputs.contains(where: { !$0.transport.isBluetooth && $0.transport != .virtual })
        else {
            kept = device.uid
            return nil
        }
        // Another grab right after this one is the same arrival settling.
        arrivals[device.uid] = (now, arrival.reverts + 1)
        return kept
    }

    private mutating func noteArrivals(_ devices: [AudioDeviceStatus], at now: TimeInterval) {
        let present = Set(devices.map(\.uid))
        defer { known = present }
        guard let known else { return }

        if let kept, known.contains(kept), !present.contains(kept) { lost = (kept, now) }
        arrivals = arrivals.filter { present.contains($0.key) }
        for device in devices where device.transport.isBluetooth && !known.contains(device.uid) {
            // A headset can drop out for a moment as it changes format. One
            // whose microphone was chosen is still chosen when it returns.
            if let lost, lost.uid == device.uid, now - lost.at <= Self.window { continue }
            arrivals[device.uid] = (now, 0)
        }
    }
}
