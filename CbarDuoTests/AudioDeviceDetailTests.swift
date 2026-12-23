import AppKit
import CoreAudio
import XCTest
@testable import CbarDuo

/// Device icons, call mode, and where alert sounds go.
final class AudioDeviceDetailTests: XCTestCase {
    private func device(
        _ name: String,
        _ transport: AudioDeviceTransport,
        model: String? = nil,
        terminal: AudioDeviceTerminalType = .unavailable
    ) -> AudioDeviceStatus {
        AudioDeviceStatus(uid: name, name: name, transport: transport, isAlive: true, modelUID: model, terminalType: terminal)
    }

    func testMacModelSymbols() {
        XCTAssertEqual(MacModel.symbol(for: "MacBook Air (M1, 2020)"), "laptopcomputer")
        XCTAssertEqual(MacModel.symbol(for: "Mac mini (2024)"), "macmini")
        XCTAssertEqual(MacModel.symbol(for: "iMac (24-inch, 2024)"), "desktopcomputer")
        XCTAssertEqual(MacModel.symbol(for: "Mac Studio (2025)"), "macstudio")
        XCTAssertEqual(MacModel.symbol(for: "Mac Pro (2023)"), "macpro.gen3")
        XCTAssertEqual(MacModel.symbol(for: ""), "laptopcomputer")
    }

    @MainActor
    func testBuiltInDevicesShowThisMac() {
        let speakers = device("Mac mini Speakers", .builtIn, terminal: .other(0))
        XCTAssertEqual(AudioDeviceIcon.symbol(for: speakers, isInput: false, mac: "macmini"), "macmini")
        XCTAssertEqual(AudioDeviceIcon.symbol(for: speakers, isInput: true, mac: "macmini"), "macmini")
        let wired = device("External Headphones", .builtIn, terminal: .headphones)
        XCTAssertEqual(AudioDeviceIcon.symbol(for: wired, isInput: false, mac: "macmini"), "headphones")
    }

    @MainActor
    func testAirPodsShowTheirModelAsOutputAndInput() {
        let expected = [
            "Sam’s AirPods": "airpods",
            "Sam’s AirPods Pro": "airpodspro",
            "AirPods Max": "airpodsmax",
        ]
        for (name, symbol) in expected {
            XCTAssertEqual(AudioDeviceIcon.symbol(for: device(name, .bluetooth, terminal: .headphones), isInput: false), symbol)
            XCTAssertEqual(AudioDeviceIcon.symbol(for: device(name, .bluetooth), isInput: true), symbol)
        }
        XCTAssertEqual(device("Renamed", .bluetooth, model: "2027 4c").airPodsSymbol, "airpodspro")
        XCTAssertNil(device("WH-1000XM5", .bluetooth, terminal: .headphones).airPodsSymbol)
        XCTAssertNil(device("AirPods", .airPlay).airPodsSymbol)
    }

    func testEverySymbolExists() {
        for symbol in ["laptopcomputer", "macmini", "desktopcomputer", "macstudio", "macpro.gen3",
                       "airpods", "airpodspro", "airpodsmax", "headphones"] {
            XCTAssertNotNil(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), symbol)
        }
    }

    func testCallModeIsLowRateMonoBluetooth() {
        for rate in [8_000.0, 16_000, 24_000, 32_000] {
            XCTAssertTrue(AudioStatus.isCallMode(transport: .bluetooth, outputChannels: 1, sampleRate: rate))
        }
        // Normal stereo playback, a mono speaker playing music, a format mid-switch.
        XCTAssertFalse(AudioStatus.isCallMode(transport: .bluetooth, outputChannels: 2, sampleRate: 48_000))
        XCTAssertFalse(AudioStatus.isCallMode(transport: .bluetooth, outputChannels: 1, sampleRate: 44_100))
        XCTAssertFalse(AudioStatus.isCallMode(transport: .bluetooth, outputChannels: 0, sampleRate: 16_000))
        XCTAssertFalse(AudioStatus.isCallMode(transport: .bluetooth, outputChannels: 1, sampleRate: 0))
        XCTAssertFalse(AudioStatus.isCallMode(transport: .usb, outputChannels: 1, sampleRate: 16_000))
    }

    func testAlertSoundsFollowOnlyWhenTheyShareTheOutput() {
        XCTAssertTrue(AudioOutputService.soundEffectsFollow(effects: 42, output: 42))
        XCTAssertFalse(AudioOutputService.soundEffectsFollow(effects: 7, output: 42))
        let unknown = AudioDeviceID(kAudioObjectUnknown)
        XCTAssertFalse(AudioOutputService.soundEffectsFollow(effects: unknown, output: unknown))
    }

    func testOutputChannelCountReadsTheCurrentDevice() throws {
        let output = try AudioObjectID.readDefaultOutputDevice()
        try XCTSkipIf(!output.isValid, "no output device")
        XCTAssertGreaterThan(output.readOutputChannelCount(), 0)
        XCTAssertEqual(AudioObjectID.unknown.readOutputChannelCount(), 0)
    }
}
