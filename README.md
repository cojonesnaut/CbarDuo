<div align="center">

# CbarDuo

### One compact macOS menu bar indicator for Battery, Network, and Volume.

**Three live states. One glyph. Less menu bar clutter.**

[English](README.md) | [Français](README.fr.md) | [简体中文](README.zh-CN.md) | [Русский](README.ru.md) | [Українська](README.uk.md) | [ไทย](README.th.md)

[**Download CbarDuo 1.5.1**](https://github.com/cojonesnaut/CbarDuo/releases/download/v1.5.1/CbarDuo-1.5.1.dmg) · [**All Releases**](https://github.com/cojonesnaut/CbarDuo/releases) · [**Report a Bug**](https://github.com/cojonesnaut/CbarDuo/issues)

CbarDuo 1.5.1 (Build 21) · macOS 15+ · Apple Silicon only · Free and Open Source

> **Note:** CbarDuo is a fork of [DuoBar](https://github.com/Mikeli7666/DuoBar) by Mikeli7666.

<a href="https://ko-fi.com/duobar"><img src="https://img.shields.io/badge/Ko--fi-F16061?style=for-the-badge&logo=ko-fi&logoColor=white" alt="Support DuoBar on Ko-fi"></a>

<br>

<img src="marketing/1.4.3/readme/cbarduo-1.4.3-menubar.png" alt="CbarDuo in the macOS menu bar" width="108">

</div>

## One glyph, three live states

CbarDuo adapts the iPhone Duo-style three-in-one status concept for the Mac menu bar. One compact glyph presents the system information normally spread across several indicators:

- **Outer arc** → a live Battery Ring on MacBooks, or an Adaptive Ring on desktop Macs
- **Center** → the active network: Wi-Fi, Ethernet, or an offline/fallback state
- **Four lower dots** → live output volume

Persistent status stays monochrome and native-looking. When AirPods or another supported Bluetooth audio output becomes active, the center briefly transitions from Network → AirPods/headphones → Network. Disconnecting does not trigger an animation.

<p align="center">
  <img src="marketing/1.4.3/readme/cbarduo-1.4.3-popover-network.png" alt="CbarDuo 1.4.3 popover, Network tab" width="360">
  <img src="marketing/1.4.3/readme/cbarduo-1.4.3-popover-system.png" alt="CbarDuo 1.4.3 popover, System tab" width="360">
</p>

## Adaptive Ring and Battery Ring

On MacBooks, the outer Battery Ring shows live battery level, a dynamic charging bolt, and optional battery color coding for charging, Low Power Mode, and low-battery states. On desktop Macs, Adaptive Ring remains Neutral when there is no meaningful performance activity and automatically surfaces sustained CPU, memory, or thermal pressure when appropriate. It remains automatic: there is no manual metric selector.

## CbarDuo on macOS

The current 1.5.1 release makes the popover's tabs clearer and redraws the Bluetooth icon, on top of 1.5.0's Enable DPI for sites your network blocks, microphone mute and lock, new Settings window and lower memory use, 1.4.10's VPN icon, scrolling on the volume sliders and call-quality notice for Bluetooth headphones, 1.4.9's full battery ring on a charged MacBook, 1.4.8's desktop widget that matches the menu bar, 1.4.7's lower memory use and macOS-style desktop widget, 1.4.6's French, 1.4.5's new app icon and Turkish, 1.4.4's big cut in CPU and battery use and 1.4.3's redesigned popover with Network, Volume, Mic, Battery, Bluetooth, and System tabs, per-app volume, and system and power stats.

## Features

- Battery Ring with live level, dynamic charging bolt, low-battery state, and optional Battery Color Coding
- Popover battery details: charging, on hold, or running on the adapter, with time remaining until full or empty
- Adaptive Ring for desktop Macs: Neutral by default, with automatic CPU, memory, and thermal pressure awareness
- Refined native Duo visual language, rounded Wi-Fi indicator, Battery Ring, volume indicators, and charging presentation
- Automatic Wi-Fi, Ethernet, and offline network states
- Wi-Fi network name display and public Wi-Fi power control
- Live download and upload speed in the popover’s Network tab, the apps using the network, and how much was transferred since CbarDuo started
- **Enable DPI:** open sites your network blocks without a VPN, always or automatically by app, Wi-Fi network or time of day (set it up in Settings → Network)
- DNS server choice: Automatic, Cloudflare, Google, or Quad9
- Mute the microphone from the popover or with a keyboard shortcut you choose; the dots turn red while it is muted
- **Keep This Microphone:** stay on the current microphone when Bluetooth headphones connect, so they play in full quality
- Optional Open on Hover popover behavior
- Four-dot live volume indicator
- Desktop Widget: the same 3-in-1 glyph on your desktop, draggable anywhere, in 3 sizes (turn it on in Settings)
- Compact volume slider, public Core Audio mute, and output-device switching where supported
- Temporary AirPods/headphones connection presentation
- Adjustable menu-bar Icon Size
- English, French, Russian, Ukrainian, Simplified Chinese, Traditional Chinese, Thai, and Turkish
- Compact custom popover: Network and Battery open System Settings, Wi-Fi power, Volume, Audio Output selection, Settings, and Quit
- Liquid Glass popover on macOS 26 and later
- Light and Dark Mode
- Launch at Login
- Native Apple Silicon (arm64) build for macOS 15+
- Native Swift, SwiftUI, and AppKit
- Optional Dock icon (off by default); clicking it opens Settings

## Requirements

**macOS 15.0+**<br>
**Apple Silicon (M-series) only**

## Installation

1. Open the [CbarDuo 1.5.1 release](https://github.com/cojonesnaut/CbarDuo/releases/tag/v1.5.1) and find **Assets**.
2. Download **CbarDuo-1.5.1.dmg**. Do not download `Source code (zip)` or `Source code (tar.gz)`.
3. Double-click the DMG and drag **CbarDuo.app** to **Applications**.
4. Open Applications and launch CbarDuo. macOS will say it can't verify the app: open **System Settings → Privacy & Security**, click **Open Anyway** next to CbarDuo, and confirm. CbarDuo is a menu-bar utility and normally does not appear in the Dock.

CbarDuo 1.5.1 is ad-hoc signed and not notarized by Apple, so the first launch needs **Open Anyway** once. Or skip that step: after copying CbarDuo to Applications, run this in Terminal, then open CbarDuo normally:

```bash
xattr -dr com.apple.quarantine /Applications/CbarDuo.app
```

It removes the download flag from CbarDuo only. You don't need `sudo`, or to disable Gatekeeper or SIP.

SHA-256: `dc1f0dcdbbca70c5763b852eef63e3cb46c1f3373ed75ba873183e2cfdfab325`

Build and compatibility/reliability work was checked using Xcode 27 and the macOS 27 SDK with macOS 15 as the minimum. This does not claim macOS 27 hardware validation.

## Permissions

- **Location:** macOS may require authorization before CoreWLAN can expose the current Wi-Fi network name. Denying access does not break basic connection, interface, or signal state; the SSID may simply remain unavailable. CbarDuo requests SSID access only when it is useful to the interface.
- **Bluetooth:** CbarDuo retains public Bluetooth controller observation while Core Audio provides the primary source for Bluetooth audio endpoints. The app does not manage or pair devices.

## Audio output behavior

Volume control is available only when the active Core Audio output exposes software-settable public volume properties. HDMI, AirPlay, USB, and other external outputs may instead display **Controlled by device**.

AirPods and Bluetooth audio classification is best-effort using public system metadata. CbarDuo does not claim exact AirPods generation detection.

## Privacy

- System-status processing occurs locally.
- No analytics or tracking.
- No backend or telemetry.
- No system-status uploads.
- CbarDuo contacts GitHub to check for updates. Automatic checks can be turned off in Settings.
- **Enable DPI** opens sites your network blocks and is off by default. While it is on, or when you press **Test Sites**, CbarDuo asks Cloudflare, or Google if Cloudflare doesn't answer, for the addresses of the sites in your list. Only those sites pass through CbarDuo, on your Mac, and encrypted connections stay encrypted.
- No other network requests.

## Known limitations

- The Wi-Fi network name may be unavailable without Location permission or when macOS withholds it.
- Wi-Fi strength uses documented RSSI data and broad signal ranges; it does not reproduce Apple's private icon algorithm.
- Some audio devices expose fixed or externally controlled volume.
- CbarDuo does not join Wi-Fi networks or pair Bluetooth devices.
- Bluetooth audio and AirPods family detection is best-effort through public APIs.

## Build from source

Open `CbarDuo.xcodeproj` in Xcode, select the **CbarDuo** scheme, and run. Debug builds include status simulation and marketing-capture tools; those tools are excluded from Release behavior.

## Disclaimer

CbarDuo is an independent project and is not affiliated with or endorsed by Apple Inc.

## License

CbarDuo is available under the [MIT License](LICENSE).
