CbarDuo 1.4.10 shows macOS's own VPN icon while a VPN is connected, and makes the volume controls easier to use and more reliable.

### What's new
- **VPN icon:** with a VPN connected, the menu bar, the popover and the desktop widget show macOS's VPN icon instead of a generic one. It works over Wi-Fi and Ethernet, and also for VPNs that carry only some of your traffic.
- **Scroll to adjust:** scroll over any volume or microphone slider to change it. Up is always louder, and scrolling the app list never changes a volume by accident.
- **Bluetooth call quality explained:** when your headphones suddenly sound worse because their microphone is in use, the Volume tab now says so and how to fix it.
- **Correct device icons:** built-in audio shows your actual Mac, wired headphones show headphones, and AirPods, AirPods Pro and AirPods Max each have their own icon.

### Fixes
- **Muted background apps stay muted:** a menu bar app or helper you muted or turned down could play at full volume for up to two seconds when it made its next sound, and disappeared from the list in between.
- **Alert sounds follow your output:** switching the output in CbarDuo now moves alert sounds too, if they were playing through the same device. Alert sounds you sent to another device stay there.
- **The menu bar icon is less likely to disappear** when your Mac is very low on disk space.
- **Cleaner battery number:** the thin line above the battery percentage in the menu bar is gone.

### Updating
- **From 1.4.4 or later:** CbarDuo offers this update inside the app (or use Check for Updates… in Settings).
- **From 1.4.3:** download the DMG below and install it over the old version once; later versions will update from inside the app.

### Requirements
- macOS 15 Sequoia or later
- Apple Silicon (M-series) Mac

### Installation
1. Download **CbarDuo-1.4.10.dmg** below.
2. Open it and drag **CbarDuo** to **Applications**, replacing the old version if asked.
3. Open CbarDuo from Applications. This build is not notarized by Apple, so macOS will say it can't verify the app: go to **System Settings → Privacy & Security**, click **Open Anyway** next to CbarDuo, and confirm.

   Or skip that step: run this in Terminal after copying CbarDuo to Applications, then open it normally. It clears the download flag from CbarDuo only and needs no `sudo`.

   ```bash
   xattr -dr com.apple.quarantine /Applications/CbarDuo.app
   ```

Build 19 · SHA-256 of CbarDuo-1.4.10.dmg:
`386dda8eb01360762451c98975457ccd0e5758221ea17be2780d6d90c8d25e91`
