import XCTest
@testable import CbarDuo

/// Which input changes the microphone lock undoes, and which it leaves alone.
final class MicLockPolicyTests: XCTestCase {
    private let builtIn = MicLockPolicyTests.device("built-in", .builtIn)
    private let usb = MicLockPolicyTests.device("usb", .usb)
    private let headset = MicLockPolicyTests.device("headset", .bluetooth)
    private let virtual = MicLockPolicyTests.device("virtual", .virtual)

    private static func device(_ uid: String, _ transport: AudioDeviceTransport) -> AudioDeviceStatus {
        AudioDeviceStatus(uid: uid, name: uid, transport: transport, isAlive: true)
    }

    /// A policy that has already seen `current` in use among `inputs`.
    private func settled(on current: AudioDeviceStatus?, _ inputs: [AudioDeviceStatus]) -> MicLockPolicy {
        var policy = MicLockPolicy()
        XCTAssertNil(policy.update(current: current, inputs: inputs, isEnabled: true, at: 0))
        return policy
    }

    func testHeadsetTakingTheInputAsItConnectsIsUndone() {
        var policy = settled(on: usb, [builtIn, usb])
        XCTAssertNil(policy.update(current: usb, inputs: [builtIn, usb, headset], isEnabled: true, at: 100))
        // Back to the microphone in use, not simply to the built-in one.
        XCTAssertEqual(policy.update(current: headset, inputs: [builtIn, usb, headset], isEnabled: true, at: 100.4), "usb")
        XCTAssertNil(policy.update(current: usb, inputs: [builtIn, usb, headset], isEnabled: true, at: 100.7))
        XCTAssertEqual(policy.kept, "usb")
    }

    func testSwitchReportedTogetherWithOrBeforeTheHeadsetIsUndone() {
        var together = settled(on: builtIn, [builtIn])
        XCTAssertEqual(together.update(current: headset, inputs: [builtIn, headset], isEnabled: true, at: 100), "built-in")
        var before = settled(on: builtIn, [builtIn])
        XCTAssertEqual(before.update(current: headset, inputs: [builtIn], isEnabled: true, at: 100), "built-in")
    }

    func testRepeatedReadingsAskOnce() {
        var policy = settled(on: builtIn, [builtIn])
        XCTAssertEqual(policy.update(current: headset, inputs: [builtIn, headset], isEnabled: true, at: 100), "built-in")
        XCTAssertNil(policy.update(current: headset, inputs: [builtIn, headset], isEnabled: true, at: 100.1))
        XCTAssertEqual(policy.kept, "built-in")
    }

    func testLaterSwitchIsAChoiceUntilTheHeadsetLeaves() {
        let inputs = [builtIn, headset]
        var policy = settled(on: builtIn, [builtIn])
        XCTAssertNil(policy.update(current: builtIn, inputs: inputs, isEnabled: true, at: 100))
        XCTAssertNil(policy.update(current: headset, inputs: inputs, isEnabled: true, at: 110))
        XCTAssertEqual(policy.kept, "headset")
        // Picked for one call; it should not win the input every time it returns.
        XCTAssertNil(policy.update(current: builtIn, inputs: [builtIn], isEnabled: true, at: 200))
        XCTAssertEqual(policy.update(current: headset, inputs: inputs, isEnabled: true, at: 300), "built-in")
    }

    func testPickInCbarDuoRightAfterConnectingIsKept() {
        var policy = settled(on: builtIn, [builtIn])
        XCTAssertNil(policy.update(current: builtIn, inputs: [builtIn, headset], isEnabled: true, at: 100))
        policy.userChose("headset")
        XCTAssertNil(policy.update(current: headset, inputs: [builtIn, headset], isEnabled: true, at: 100.5))
        XCTAssertEqual(policy.kept, "headset")
    }

    func testChosenHeadsetSurvivesDroppingOutBriefly() {
        var policy = settled(on: headset, [builtIn, headset])
        XCTAssertNil(policy.update(current: builtIn, inputs: [builtIn], isEnabled: true, at: 100))
        XCTAssertNil(policy.update(current: headset, inputs: [builtIn, headset], isEnabled: true, at: 100.5))
        XCTAssertEqual(policy.kept, "headset")
    }

    func testTugOfWarIsCapped() {
        let inputs = [builtIn, headset]
        var policy = settled(on: builtIn, [builtIn])
        var reverts = 0
        for step in 0..<10 {
            let now = 100 + Double(step)
            if policy.update(current: headset, inputs: inputs, isEnabled: true, at: now) != nil { reverts += 1 }
            _ = policy.update(current: builtIn, inputs: inputs, isEnabled: true, at: now + 0.5)
        }
        XCTAssertEqual(reverts, MicLockPolicy.maxRevertsPerArrival)
    }

    func testOnlyBluetoothMicrophonesAreUndone() {
        var policy = settled(on: builtIn, [builtIn])
        XCTAssertNil(policy.update(current: usb, inputs: [builtIn, usb], isEnabled: true, at: 100))
        XCTAssertEqual(policy.kept, "usb")
    }

    func testOffChangesNothingButStillFollowsTheInput() {
        var policy = settled(on: builtIn, [builtIn])
        XCTAssertNil(policy.update(current: headset, inputs: [builtIn, headset], isEnabled: false, at: 100))
        XCTAssertNil(policy.update(current: headset, inputs: [builtIn, headset], isEnabled: true, at: 100.5))
        XCTAssertEqual(policy.kept, "headset")
    }

    func testHeadsetAlreadyConnectedAtLaunchIsLeftAlone() {
        XCTAssertEqual(settled(on: headset, [builtIn, headset]).kept, "headset")
    }

    func testNothingToGoBackToLeavesTheHeadset() {
        // A Mac mini with no microphone.
        var none = settled(on: nil, [])
        XCTAssertNil(none.update(current: headset, inputs: [headset], isEnabled: true, at: 100))
        // Only some app's virtual device, which records silence.
        var onlyVirtual = settled(on: virtual, [virtual])
        XCTAssertNil(onlyVirtual.update(current: headset, inputs: [virtual, headset], isEnabled: true, at: 100))
        // The built-in microphone with the lid closed is not among the inputs.
        var lidClosed = settled(on: builtIn, [builtIn])
        XCTAssertNil(lidClosed.update(current: headset, inputs: [headset], isEnabled: true, at: 100))
        XCTAssertEqual(lidClosed.kept, "headset")
    }

    func testVirtualMicrophoneInUseIsKeptWhenThereIsARealOne() {
        var policy = settled(on: virtual, [builtIn, virtual])
        XCTAssertEqual(policy.update(current: headset, inputs: [builtIn, virtual, headset], isEnabled: true, at: 100), "virtual")
    }
}
