CbarDuo 1.5.0 opens sites your network blocks, gives you control of your microphone, and brings a new Settings window, all while using less memory.

### What's new
- **Enable DPI:** opens sites your network blocks, without a VPN. Turn it on in **Settings → Network**, or let it switch on by itself for certain apps, Wi-Fi networks or times of day. You choose the sites: the list starts with one, and you can add any other. **Test Sites** shows what is blocked and what gets it open. It is off until you turn it on.
- **Choose your DNS server:** Automatic, Cloudflare, Google or Quad9, in the same place.
- **Mute your microphone** from the popover, or from anywhere with a keyboard shortcut you choose (right ⌘M unless you change it; turn it on in **Settings → General**). The dots in the menu bar icon turn red while it is muted.
- **Keep This Microphone:** when Bluetooth headphones connect, your Mac keeps using the current microphone, so the headphones play in full quality. Turn it on in the Microphone tab.
- **New Settings window:** a glass window with a sidebar, and a live preview of the menu bar icon that stays in view.
- **A popover to match:** the same glass cards and buttons, in your Mac's accent color. The tabs are now a glass slider: click one, or drag the highlight across.
- **See what uses your network:** the Network tab shows your download and upload speed, the busiest apps, and how much was transferred since CbarDuo started. Click **B/s** to switch between bytes and bits. This takes the place of the graph.
- **A desktop widget that fits in:** it now has the same glass as macOS's own widgets and follows the widget style you choose in System Settings. While charging is on hold, it shows a pause sign.

### Improvements
- **Less memory:** on a MacBook Air, about 38 MB instead of 62 MB once Settings has been opened, and about 26 MB instead of 38 MB before that.
- **The menu bar icon appears right away,** without waiting for you to answer macOS's Bluetooth question.
- The switches in the popover are macOS's own.

### Good to know
- **What Enable DPI does with your data:** only the sites in your list pass through CbarDuo, on your Mac, and encrypted connections stay encrypted. To find those sites, CbarDuo asks Cloudflare, or Google if Cloudflare doesn't answer. It isn't a VPN: it doesn't hide your address, and it can't get past every kind of block.
- If another app is already using the proxy setting, Enable DPI pauses and carries on when that app is done.
- **Keep This Microphone** hasn't been tried with real Bluetooth headphones yet. If it doesn't work with yours, please [report it](https://github.com/cojonesnaut/CbarDuo/issues).
- After updating, macOS may ask again for Bluetooth and Location access, because this build isn't notarized by Apple.

### Updating
- **From 1.4.4 or later:** CbarDuo offers this update inside the app (or use Check for Updates… in Settings).
- **From 1.4.3:** download the DMG below and install it over the old version once; later versions will update from inside the app.

### Requirements
- macOS 15 Sequoia or later
- Apple Silicon (M-series) Mac

### Installation
1. Download **CbarDuo-1.5.0.dmg** below.
2. Open it and drag **CbarDuo** to **Applications**, replacing the old version if asked.
3. Open CbarDuo from Applications. This build is not notarized by Apple, so macOS will say it can't verify the app: go to **System Settings → Privacy & Security**, click **Open Anyway** next to CbarDuo, and confirm.

   Or skip that step: run this in Terminal after copying CbarDuo to Applications, then open it normally. It clears the download flag from CbarDuo only and needs no `sudo`.

   ```bash
   xattr -dr com.apple.quarantine /Applications/CbarDuo.app
   ```

Build 20 · SHA-256 of CbarDuo-1.5.0.dmg:
`799e88ccd26870ab5507a7af03ce9e402233811aff0714ea4ab7b39d3d9984f7`
