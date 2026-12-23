// Adapted from Fader (https://github.com/pantafive/fader).
// Copyright (c) 2026 pantafive. MIT License — see THIRD_PARTY_NOTICES.md.

import Foundation
import IOKit

/// The SF Symbol for this Mac, shown next to its built-in speakers and
/// microphone like the Sound list in System Settings.
enum MacModel {
    static let symbol = symbol(for: readMarketingName() ?? "")

    static func symbol(for marketingName: String) -> String {
        let name = marketingName.lowercased()
        if name.contains("imac") { return "desktopcomputer" }
        if name.contains("mac mini") { return "macmini" }
        if name.contains("mac studio") { return "macstudio" }
        if name.contains("mac pro") { return "macpro.gen3" }
        return "laptopcomputer"
    }

    /// For example "Mac mini (2024)", from the Apple silicon device tree.
    private static func readMarketingName() -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        let property = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)
        guard let data = property?.takeRetainedValue() as? Data else { return nil }
        return String(bytes: data, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters)
    }
}
