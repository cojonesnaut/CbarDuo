CbarDuo 1.4.9 keeps the full battery ring on a charged MacBook, and makes the switch to the Adaptive Ring your choice.

### What's changed
- **Full battery ring stays when charged:** a MacBook fully charged on power used to switch the ring from Battery to the Adaptive Ring after a while. At idle that showed a short white arc where you'd expect a full ring. The menu bar and the desktop widget now keep the full battery ring.
- **New setting, Adaptive Ring When Charged:** in **Settings → Ring**, turn it on to get the old behaviour back: once fully charged on power, the ring shows system activity instead of the battery. It's off by default, takes effect straight away, and appears only on MacBooks.
- **Widget and menu bar match** (from 1.4.8): the desktop widget shows the same ring as the menu bar, including the Adaptive Ring on desktop Macs.

### Updating
- **From 1.4.4 or later:** CbarDuo offers this update inside the app (or use Check for Updates… in Settings).
- **From 1.4.3:** download the DMG below and install it over the old version once; later versions will update from inside the app.

### Requirements
- macOS 15 Sequoia or later
- Apple Silicon (M-series) Mac

### Installation
1. Download **CbarDuo-1.4.9.dmg** below.
2. Open it and drag **CbarDuo** to **Applications**, replacing the old version if asked.
3. Open CbarDuo from Applications. This build is not notarized by Apple, so macOS will say it can't verify the app: go to **System Settings → Privacy & Security**, click **Open Anyway** next to CbarDuo, and confirm.

   Or skip that step: run this in Terminal after copying CbarDuo to Applications, then open it normally. It clears the download flag from CbarDuo only and needs no `sudo`.

   ```bash
   xattr -dr com.apple.quarantine /Applications/CbarDuo.app
   ```

Build 18 · SHA-256 of CbarDuo-1.4.9.dmg:
`f9b172751a22ec36426f445dd7194905f99ca4fceb7058d099a10aeeedac433f`
