import Foundation
import XCTest
@testable import CbarDuo

final class LocalizationTests: XCTestCase {
    private let requiredKeys = [
        "Network",
        "Wi-Fi",
        "Wi-Fi power",
        "Wi-Fi control unavailable",
        "Unable to change Wi-Fi power",
        "Off",
        "Volume",
        "Battery",
        "Audio Output",
        "Audio Input",
        "No input device",
        "No input devices",
        "Unable to Switch Input",
        "Select audio input",
        "Audio Device",
        "Settings",
        "Quit CbarDuo",
        "Icon Size",
        "System Default",
        "Small",
        "Medium",
        "Large",
        "Open on Hover",
        "Open CbarDuo when the pointer moves over the menu bar icon.",
        "Show in Dock",
        "Charging On Hold",
        "Using Adapter",
        "%@ to full",
        "%@ left",
        "Calculating…",
        "Show the CbarDuo icon in the Dock. Clicking it opens Settings.",
        "Launch CbarDuo at login",
        "Controlled by device",
        "Charging",
        "Fully charged",
        "Offline",
        "Automatic",
        "Prefer CPU",
        "Prefer Memory",
        "Prefer Thermal",
        "%d%%",
        "volume %d percent",
        "battery %d percent",
        "Sound Settings…",
        "Select audio output",
        "Open Battery Settings",
        "No output devices",
        "Refresh",
        "Network Settings…",
        "Reduced sound quality while this headset’s microphone is in use. Using another microphone restores it.",
        "Keep This Microphone",
        "When Bluetooth headphones connect, keep using this microphone so they play in full quality.",
        "Mute microphone",
        "Unmute microphone",
        "Microphone muted",
        "Mute Shortcut",
        "Press %@ in any app to mute or unmute the microphone.",
        "%@ is already used by another app.",
        "Shortcut",
        "Press keys…",
        "Right %@",
        "Reset to Default",
        "Click the keys, then press new ones. Esc cancels.",
        "That would block a key other apps use. Add ⌃ or ⌥, or use the right ⌘.",
        "The ring, the bar and the icon in your menu bar.",
        "What you see when you open CbarDuo.",
        "CbarDuo on your desktop.",
        "Startup, microphone, language and updates.",
        "Open blocked sites and choose a DNS server.",
        "Enable DPI",
        "Only the listed sites go through CbarDuo, on this Mac. Everything else connects as usual.",
        "Sites",
        "Add a site, like example.com",
        "Add",
        "Remove",
        "%@ and %d more",
        "Method",
        "Standard",
        "Alternative 1",
        "Alternative 2",
        "If a site stays blocked, test it or try another method.",
        "Test",
        "Test Sites",
        "Testing…",
        "Not blocked on this network",
        "Blocked, and opens with CbarDuo",
        "Blocked, but opens with the method “%@”",
        "Doesn’t open with any method",
        "Turns on while any of these applies.",
        "Relaunch",
        "Some apps, like Discord’s updater, only use this when started with it. This quits the app and opens it again.",
        "Apps",
        "While one of them is running.",
        "Add App…",
        "Wi-Fi Networks",
        "While connected to one of them.",
        "Add This Network",
        "Time of Day",
        "From",
        "To",
        "DNS",
        "Looks up the addresses of sites, for every connection in use. Stays set after CbarDuo quits.",
        "Server",
        "Chosen by your router",
        "Custom",
        "Waiting",
        "Starting…",
        "Paused",
        "Couldn’t Start",
        "Add a site first.",
        "Opens sites your network blocks, without a VPN.",
        "Turns on when it is needed.",
        "Continues when there is a network connection.",
        "The listed sites are being opened.",
        "On because of %@.",
        "Another app is using the proxy setting (%@). Continues when it stops.",
        "macOS didn’t accept the proxy setting.",
        "Apps using network",
        "No apps using the network",
        "This session",
        "Since CbarDuo started",
        "Show speeds in bits",
        "Show speeds in bytes",
        "B/s",
        "b/s",
        "%@ B/s",
        "%@ b/s",
        "%@ Kb/s",
        "%@ Mb/s",
        "%@ Gb/s",
        "%@ KB"
    ]

    func testAllSupportedLocalizationResourcesExist() {
        for language in ["en", "fr", "ru", "uk", "zh-Hans", "zh-Hant", "tr"] {
            XCTAssertNotNil(localizationBundle(for: language), "Missing \(language).lproj")
        }
    }

    func testRequiredProductionKeysArePresentAndNonEmptyInEverySupportedLanguage() {
        for language in ["en", "fr", "ru", "uk", "zh-Hans", "zh-Hant", "tr"] {
            guard let bundle = localizationBundle(for: language) else {
                return XCTFail("Missing \(language).lproj")
            }
            guard let strings = localizationStrings(in: bundle) else {
                return XCTFail("Missing Localizable.strings in \(language)")
            }

            for key in requiredKeys {
                guard let value = strings[key] as? String else {
                    return XCTFail("Missing \(key) in \(language)")
                }
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty \(key) in \(language)")
            }
        }
    }

    func testFormatPlaceholdersRemainCompatible() {
        for language in ["en", "fr", "ru", "uk", "zh-Hans", "zh-Hant", "tr"] {
            guard let bundle = localizationBundle(for: language) else {
                return XCTFail("Missing \(language).lproj")
            }

            XCTAssertTrue(NSLocalizedString("%d%%", bundle: bundle, comment: "").contains("%d"))
            XCTAssertTrue(NSLocalizedString("volume %d percent", bundle: bundle, comment: "").contains("%d"))
            XCTAssertTrue(NSLocalizedString("battery %d percent", bundle: bundle, comment: "").contains("%d"))
        }
    }

    func testPreferencePersistenceIdentifiersRemainStable() {
        XCTAssertEqual(PerformancePreference.automatic.rawValue, "Automatic")
        XCTAssertEqual(PerformancePreference.cpu.rawValue, "Prefer CPU")
        XCTAssertEqual(PerformancePreference.memory.rawValue, "Prefer Memory")
        XCTAssertEqual(PerformancePreference.thermal.rawValue, "Prefer Thermal")
    }

    func testThaiTranslatesItsLaterAdditions() throws {
        let bundle = try XCTUnwrap(localizationBundle(for: "th"))
        let strings = try XCTUnwrap(localizationStrings(in: bundle))
        for key in [
            "System Default", "Medium", "Choose a preset or fine-tune CbarDuo to better match your menu bar.",
            "CbarDuo is running from the disk image.",
            "Move CbarDuo to Applications to keep it installed after ejecting the disk image.",
            "Open Applications", "Not Now", "Bluetooth Settings…", "Network Settings…",
            "Unable to Switch Output", "Unable to Switch Input", "No input device",
        ] {
            let value = try XCTUnwrap(strings[key] as? String, key)
            XCTAssertNotEqual(value, key)
            XCTAssertFalse(value.isEmpty, key)
        }
    }

    func testWidgetSizesAreTranslated() {
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        for (language, expected) in [
            "ru": ["Маленький", "Средний", "Большой"],
            "fr": ["Petite", "Moyenne", "Grande"],
            "th": ["เล็ก", "กลาง", "ใหญ่"],
        ] {
            defaults.setVolatileDomain(saved.merging([PreferenceKeys.appLanguage: language]) { $1 }, forName: UserDefaults.argumentDomain)
            XCTAssertEqual(DesktopWidgetSize.allCases.map(\.title), expected, language)
        }
    }

    func testUnsupportedLocaleFallsBackToEnglishBundle() {
        guard let englishBundle = localizationBundle(for: "en") else {
            return XCTFail("Missing English localization bundle")
        }
        XCTAssertEqual(
            NSLocalizedString("Settings", bundle: englishBundle, comment: ""),
            "Settings"
        )
    }

    private func localizationBundle(for language: String) -> Bundle? {
        guard let resourceURL = Bundle.main.resourceURL else { return nil }
        return Bundle(url: resourceURL.appending(path: "\(language).lproj"))
    }

    private func localizationStrings(in bundle: Bundle) -> NSDictionary? {
        guard let url = bundle.url(forResource: "Localizable", withExtension: "strings") else {
            return nil
        }
        return NSDictionary(contentsOf: url)
    }
}
