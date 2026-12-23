# CarAmp

An experimental Android head-unit fork of [Finamp](https://github.com/jmshrv/finamp/tree/51690fb38a2a1bdca847e52d4c7e564aa45f0ca9) 1.1.0, under the [Mozilla Public License 2.0](LICENSE). CarAmp runs directly on an Android display. Projected Android Auto and CarPlay interfaces remain under their existing platform controls.

## Target head unit

The reference display is a Roco K706 reporting Android 10 at 1280×720. The dashboard sizes controls from the space Android gives the app after system bars and density scaling. The APK includes both 32-bit and 64-bit ARM support. Device compatibility is pending a check on the head unit.

## First drive setup

1. While parked, sign in to your Jellyfin server and select a music library. CarAmp keeps its own sign-in and storage separate from Finamp.
2. Open **Library → Settings → Full library**, choose an album or playlist and tap its download button. Check **Library → Settings → Downloads** for progress and failures. Wait for transfers to finish before disconnecting. Only music selected for download is retained for offline use.
3. Tap **Drive** to return directly to the player. Tap **Offline Mode** so it lights up, then **Shuffle all** to play local tracks in the selected library. The empty player also offers a favorites mix. A queue of streaming tracks may need reloading when switching offline.
4. To refresh saved collections, turn offline mode off while connected and tap the sync icon under **Library → Settings → Downloads**. Jellyfin is the source of truth. Finamp checks the existing download selections, reconciles changed collections and queues missing files. The sync message can appear before file transfers finish. This does not mirror every track or upload local files.
5. For automatic updates, open **Library → Settings → Download Settings → Automatically Sync Downloads at Startup**. This defaults to off in debug builds. Manual offline switching pauses Finamp's automatic network switching.

**Shuffle all** samples up to 250 tracks by default from the selected library. Adjust the limit under **Library → Settings → Audio Service → Shuffle All Track Count**. Offline mode limits the selection to saved tracks. Tracks from the same album can play consecutively. **Shuffle album**, **Shuffle artist** and **Shuffle playlist** are limited to the collection you opened.

The dashboard keeps progress read-only and uses large previous, play/pause and next buttons. Setup, search, download management and detailed player views retain Finamp's interface. Use these while parked. No vehicle speed integration or driver distraction certification is included.

## Resume playback and wait for WireGuard

While parked, open **Library → Settings → CarAmp • Playback & WireGuard**.

- **Save playback every 10 seconds** is on by default. CarAmp updates Finamp’s local queue snapshot with the song ID and playback position, including on pause and when Android reports the app going into the background. Disabling it restores Finamp’s usual save interval. Sudden power loss can lose progress since the last completed write.
- **Auto-Restore Last Queue** loads the saved track and position on launch. **Play automatically after restore** is off by default. Enable it to start playing after a complete restore. Launching the default music player from the head unit no longer starts a random mix. Explicit playback links still take priority.
- **Wait for WireGuard** is optional and off by default. Connect WireGuard on the head unit, tap **WireGuard tunnel IP**, and select an address from the active VPN. You can also enter the WireGuard interface address manually, such as `10.7.0.2`, without the subnet suffix. Use the head unit’s address, not the server’s. Enable **Wait for WireGuard**.
- CarAmp checks the VPN on startup, wake, network changes and every four seconds while running. The dashboard shows **Waiting for VPN** or **Waiting for Jellyfin**. Tap this indicator to change the settings. A streamed track waits for the matching VPN and a successful Jellyfin probe. If the VPN drops, CarAmp pauses streaming and resumes the interrupted track when connectivity returns. Choosing a different local queue supersedes a pending restore.
- Downloaded tracks remain available. Manually selected Offline Mode stays in effect after the VPN returns. Offline restore can omit undownloaded entries from a mixed queue when the current track is local.

The check uses Android’s active VPN interface address. A different VPN using the same address may match. CarAmp cannot start WireGuard, verify a peer handshake or enforce a system firewall. Buffered requests and transfers already handed to Android may continue during a network change.

To check on a head unit, play a song for at least 25 seconds, force-stop CarAmp, and reopen it. Check the song and position. Repeat with a streamed track while the VPN is down, then reconnect and check restoration. Also test a downloaded song without a network.

## Update CarAmp Local

While parked and online, tap **Library → Settings → Check for updates**. This checks public releases and prereleases of [rokx/CarAmp](https://github.com/rokx/CarAmp/releases). Choose Download update to fetch a newer build. If Android asks for permission, allow installs from CarAmp and return to **Install downloaded update**. Approve the system installer. Checks run only on request.

The first updater build is 205. Install it manually over CarAmp Local. The original Preview 1 has a different application ID and signing key and can remain installed separately.

### Publishing an update

1. Increase the Android build number after the plus sign in `pubspec.yaml` for each publication. Use the same CarAmp Local package and signer for every build. Keep the signing key private and backed up.
2. Build the local preview as described below. Publish the signed universal APK as `CarAmp-build-<number>.apk` in a GitHub release or prerelease, for example `CarAmp-build-206.apk`. The update check selects the highest numbered matching APK among the 100 most recent releases. It verifies the SHA-256 digest supplied by GitHub, app ID, signing certificate and embedded Android build number.
3. Alternatively, the manual **CarAmp Android preview** workflow signs and publishes the APK using repository secrets `CARAMP_PREVIEW_KEYSTORE_BASE64`, `CARAMP_PREVIEW_STORE_PASSWORD`, `CARAMP_PREVIEW_ALIAS` and `CARAMP_PREVIEW_KEY_PASSWORD`. These must match the installed preview signer. Do not commit keys or passwords. Without these secrets use a locally signed upload.

## Build and check

Use the Flutter SDK pinned in `.fvmrc`, Android SDK 36, NDK 28.2.13676358 and Rust via rustup on PATH. The debug app ID is `dev.caramp.player.debug`. To install alongside a differently signed GitHub preview, build with `ORG_GRADLE_PROJECT_carampLocalPreview=true flutter build apk --debug`. This produces **CarAmp Local** with app ID `dev.caramp.player.localpreview` and separate settings and downloads.

```sh
flutter pub get
flutter test
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

For a device check, download a short playlist, disconnect, force-stop and reopen CarAmp, and play two tracks. Reconnect, change the playlist on Jellyfin, sync and verify the revised selection after transfers finish.

---

## Upstream Finamp documentation

The store links and screenshots below describe the upstream app.

![Several screenshots of Finamp, featuring various screens in the app on desktop, Android, and iOS](<images/GitHub_Banner.png>)

<div align="center">
  <a href="https://play.google.com/store/apps/details?id=com.unicornsonlsd.finamp"><img src="assets/app-store-badges/play-store.png"
      alt="Get it on Google Play"
      height="80"></a>
  <a href="https://apps.apple.com/us/app/finamp/id1574922594"><img src="assets/app-store-badges/app-store.svg"
      alt="Download on the App Store"
      height="80"></a>
  <a href="https://f-droid.org/packages/com.unicornsonlsd.finamp/"><img src="assets/app-store-badges/fdroid.png"
    alt="Get it on F-Droid"
    height="80"></a>
  <br />
  <i><a href="#installing-finamp">Alternative ways to get Finamp</a></i>
</div>

## TL;DR

Finamp is a **free** Jellyfin music player for Android, iOS and Desktop. It allows you to stream and download the music you own. It has a modern but **thought-through** design, a ton of features, is customizable, and respects your **privacy**!

> [!IMPORTANT]
> You **need** access to a [Jellyfin](https://jellyfin.org) server or you **won't be able to use Finamp at all**.  
> ([Navidrome](https://github.com/navidrome/navidrome/releases/tag/v0.64.0) and [Lyra](https://github.com/lyra-org/lyra) also work, but aren't actively supported)

## Features

Finamp comes with a bunch of features, but here are the ones we think are **most interesting**:

- Gapless playback
- Download music to listen offline
- Transcoded streaming for reduced mobile data usage
- Dynamic colors based on the current track & your device's theme
- Lyrics Support
- Audio volume normalization (aka "ReplayGain")
- Android Auto & CarPlay support
- Integration with [AudioMuse](https://github.com/NeptuneHub/AudioMuse-AI) for sonic analysis and improved mixes
- [Desktop support](#other-installation-methods)
- Support for the tracking your listening via the [Playback Reporting](https://jellyfin.org/docs/general/server/plugins/#playback-reporting) plugin, even when you are offline!
- *And more for you to explore, e.g. via [our Wiki](https://github.com/finamp-app/finamp/wiki)!*

## Screenshots

![Banner with screenshots of Finamp, showing the player screen, light mode, dark mode & adaptive theme colors, and the downloads screen. It includes the following text: Stream your music from your server, or download it for offline playback. Light & dark mode with adaptive theme](images/GitHub_Screenshots_1.png)

![Banner with screenshots of Finamp, showing the queue panel, home & library tabs, and lyrics screen. It includes the following text: Powerful queue with advanced Next Up, dedicated home tab and library browsing, time-synced lyrics support](<images/GitHub_ Screenshots_2.png>)

## Community & Discussions

Have a simple question about Finamp, or struggling with setting up your Jellyfin correctly?  
Just want someone to talk to and share your favorite music with?  
Aside from using the [Issues](https://github.com/jmshrv/finamp/issues) and [Discussions](https://github.com/jmshrv/finamp/discussions) functionality here on GitHub, you could also **[join our Finamp Beta Discord server](https://discord.gg/xh9SZ73jWk)!**  
We post release notes and announcements there too, and you'll likely get a reply more quickly there compared to GitHub.

## Installing Finamp

#### Android

- [Google Play](https://play.google.com/store/apps/details?id=com.unicornsonlsd.finamp)
- [F-Droid](https://f-droid.org/en/packages/com.unicornsonlsd.finamp/)
- `.apk`: see the [latest GitHub release](https://github.com/finamp-app/finamp/releases/latest)

#### Windows

Since the app is not available via the Microsoft Store yet, you'll have to install a self-signed certificate before you can install the [`.msix` file attached to each release](https://github.com/finamp-app/finamp/releases/latest).
**You'll only have to do this once!**

1. Download the latest `.msix` file from the [release page](https://github.com/jmshrv/finamp/releases), then navigate to the folder you downloaded it to in File Explorer
2. Right-click the package and select *Properties*
3. **Properties**: Switch to the *Digital Signatures* tab, then select `Finamp` under *Signature list* (or *Embedded Signatures*), then click *Details*
4. **Digital Signature Details**: click *View Certificate*
5. **Certificate**: click *Install Certificate...*
6. **Certificate Import Wizard**: set *Store Location* to `Local Machine`, click *Next*, then *Place ... in the following store* and browse to `Trusted People`, then *Next* and *Finish*
7. You can now close all the popups and open the MSIX file to install it!

Alternatively, you could download the [plain zip archive](https://github.com/finamp-app/finamp/releases/latest) and manually drag it into the correct place. This is however not a portable installation, since it will still create the database in your user directory.

#### Mac

- `.app`: see the [GitHub release](https://github.com/finamp-app/finamp/releases/latest)

#### Linux

- [Flathub](https://flathub.org/en/apps/com.unicornsonlsd.finamp)
- [AUR](https://aur.archlinux.org/packages/finamp)
  - Install via `yay -S finamp`

## Contributing

### Code

Just like any [FOSS software](https://en.wikipedia.org/wiki/Free_and_open-source_software) Finamp also relies on your contributions!
If you are interested you can consult the [Contribution Guidelines](https://github.com/jmshrv/finamp/blob/main/CONTRIBUTING.md) to get started. Anything helps!

If you have any questions, just reach out to us on GitHub or [Discord](https://discord.gg/xh9SZ73jWk) (`#contributing`)`!

### Translations

You can also help out by translating Finamp using our [weblate page](https://hosted.weblate.org/engage/finamp/). Here is the current state of translations:
<div align="center">
    <a href="https://hosted.weblate.org/engage/finamp/">
        <img src="https://hosted.weblate.org/widget/finamp/finamp/horizontal-auto.svg" alt="Translation status" />
    </a>
</div>

## FAQ - Frequently Asked Questions

### Do you accept donations?

Contributions and donations of any kind are welcome, but you can't donate to *Finamp* directly. So, if you see some new feature or fix in the release notes that you like, feel free to check if *the person that contributed that* accepts donations!

### Which formats/codecs does Finamp support?

Most. Generally speaking if Jellyfin and your device support a format, Finamp will too! In case a format doesn't work you can always enable transcoding (Finamp can transcode lossless transcoding to FLAC!).

### Does Finamp support Android Auto / Apple CarPlay?

Yes! Both are supported, but if you want to use Android Auto, you'll have to install the app via the Play Store.

### Is Finamp legal?

Yes. Finamp is a *tool* that lets you interface with a Jellyfin server. Finamp does not come with any music, and will not connect to streaming services other than Jellyfin.  
You will need to bring your own media and add it to Jellyfin, by purchasing music online or ripping discs. This often also directly supports your favorite artists!

## Bugs, Problems and Feature Requests

If you encounter any errors, issues, accessibility problems or the likes please check our [issue tracker](https://github.com/jmshrv/finamp/issues) first, and open a new issue if there isn't one already.

## Shoutout

- Thanks to all the [Contributors and Maintainer](https://github.com/jmshrv/finamp/graphs/contributors) (see bellow) who helped to make, fix and improve Finamp! Without you Finamp wouldn't be Finamp. ❤️
- Thanks to the [Jellyfin Contributors](https://jellyfin.org/contribute/) without whom Finamp wouldn't exists in the first place and thanks for making self-hosting and privacy easier!
- Thanks to all the Developers who created and maintain packages Finamp uses!
- And thank **you** for using Finamp!

<a href="https://github.com/jmshrv/finamp/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=jmshrv/finamp" width="100%"/>
</a>

Name source: <https://www.reddit.com/r/jellyfin/comments/hjxshn/jellyamp_crossplatform_desktop_music_player/fwqs5i0/>

---

## Info For Advanced Users

### Dynamic Theming On Linux

On Linux, Finamp registers itself with the DBus system, which means you can send messages locally to Finamp!
This system allows you keep Finamp's color theme up to date with your dynamic color theme without restarting the app.
There are two color related "endpoints" you can call:

1. Reload the system accent color from GTK ([Settings > Layout & Theme > "Use System Accent"](https://intradeus.github.io/http-protocol-redirector?r=finamp://internal/settings/layout) needs to be *enabled*)

```sh
gdbus call \
    --session \
    --dest 'com.unicornsonlsd.FinampSettings' \
    --object-path '/com/unicornsonlsd/Finamp' \
    --method 'com.unicornsonlsd.Finamp.updateAccentColor'
```

2. Overwrite the accent color ([Settings > Layout & Theme > "Use System Accent"](https://intradeus.github.io/http-protocol-redirector?r=finamp://internal/settings/layout) needs to be *disabled*)  
  Only works when Finamp is running.

```sh
gdbus call \
    --session \
    --dest 'com.unicornsonlsd.FinampSettings' \
    --object-path '/com/unicornsonlsd/Finamp' \
    --method 'com.unicornsonlsd.Finamp.setAccentColor' \
    '#ff0000' # you can also send "default" to clear the accent color
```
