CbarDuo 1.5.1 makes the tabs in the popover easier to read and gives Bluetooth a proper icon.

### What's new
- **Clearer tabs:** the icons at the top of the popover are now solid and stand out more, and the one you picked sits in a dark pill, in your Mac's accent color. You can still click a tab or drag the highlight across.
- **A better Bluetooth icon:** redrawn with the right proportions, in the popover and in Settings.

### Good to know
- After updating, macOS may ask again for Bluetooth and Location access, because this build isn't notarized by Apple.

### Updating
- **From 1.4.4 or later:** CbarDuo offers this update inside the app (or use Check for Updates… in Settings).
- **From 1.4.3:** download the DMG below and install it over the old version once; later versions will update from inside the app.

### Requirements
- macOS 15 Sequoia or later
- Apple Silicon (M-series) Mac

### Installation
1. Download **CbarDuo-1.5.1.dmg** below.
2. Open it and drag **CbarDuo** to **Applications**, replacing the old version if asked.
3. Open CbarDuo from Applications. This build is not notarized by Apple, so macOS will say it can't verify the app: go to **System Settings → Privacy & Security**, click **Open Anyway** next to CbarDuo, and confirm.

   Or skip that step: run this in Terminal after copying CbarDuo to Applications, then open it normally. It clears the download flag from CbarDuo only and needs no `sudo`.

   ```bash
   xattr -dr com.apple.quarantine /Applications/CbarDuo.app
   ```

Build 21 · SHA-256 of CbarDuo-1.5.1.dmg:
`dc1f0dcdbbca70c5763b852eef63e3cb46c1f3373ed75ba873183e2cfdfab325`
