# BRAVIA Remote

An ad-free Android phone remote for **Sony BRAVIA and other Android TV / Google TV televisions** that works over your local Wi-Fi. It was built and tested on a Sony BRAVIA X75H (2020). It speaks the Android TV Remote Protocol v2 directly to the TV. There's no account, no cloud service and no analytics.

> **Status: v0.2.0, working on a real Sony BRAVIA X75H** (tested 2026-12-01 and 2026-12-02 with a Samsung Galaxy A14, Android 13). Confirmed on the TV: pairing, all remote buttons, power off and on, keyboard typing, one-tap Netflix, YouTube, Disney+ and Prime Video shortcuts, and voice control (volume, opening apps, YouTube search) with offline English recognition. 148 automated tests pass against a simulated TV. Still to check: automatic reconnection after the app or TV restarts, and the remaining items in [the hardware checklist](docs/x75h-validation-checklist.md). See [known limitations](docs/known-limitations.md).

## Download

**[⬇ Download the latest APK](https://github.com/canaflj/SonyRemoteWithVoice/releases/latest)**. Not sure which file to pick? Choose the **universal** one. Open it on your Android phone and allow "install unknown apps" if Android asks.

Every release includes `SHA256SUMS.txt`. Starting with v0.2.0, each release must also pass an automated security check before it is published, and includes the resulting `APK_SECURITY_REPORT.md`. The check covers the signature, checksums, permissions, known-vulnerable libraries and malware scans. See [how releases are verified](docs/SECURITY_VERIFICATION.md).

## Features

- Automatic discovery (mDNS `_androidtvremote2._tcp`), plus manual IP entry
- Pairing with the 6-character code shown on the TV
- D-pad, OK, Back, Home, TV Settings, Input, volume, mute, channel and media keys
- Power on/off, reported as successful only after the TV confirms it
- One-tap **Netflix, YouTube, Disney+ and Prime Video** shortcuts, each confirmed by the TV's current-app report
- Touchpad (swipes become D-pad steps, with adjustable sensitivity)
- Phone-keyboard text entry into TV text fields
- Multiple paired TVs, auto-reconnect, and re-discovery after the TV's IP address changes
- **Voice control** (large mic button under the D-pad, which pulses while listening): English and Filipino/Taglish commands such as volume, mute, home, back, play/pause/stop, "open YouTube", "search for …" and "turn off the TV" (asks for confirmation first). Recognition runs on the phone; cloud recognition is opt-in.

## Voice commands

Tap the **microphone** at the top of the remote screen and say one command. English, Filipino and Taglish all work. Polite words like *please*, *po*, *naman* and *paki-* are ignored, so "pakihinaan po" works.

| Command | English examples | Filipino / Taglish examples |
|---|---|---|
| Volume up | "volume up", "louder", "make it louder", "turn it up", "increase the volume" | "lakasan", "palakasin", "itaas ang volume" |
| Volume down | "volume down", "quieter", "turn it down", "turn down the TV", "lower the volume" | "hinaan", "pahinain", "ibaba ang volume" |
| Volume by amount | "volume up 5", "turn it down by two" (up to 10 steps; the default is 3) | "lakasan ng tatlo", "hinaan ng dalawa" |
| Mute | "mute", "mute the TV", "turn off the sound", "silence" | "i-mute", "patayin ang tunog" |
| Unmute | "unmute", "turn the sound back on", "sound on" | "ibalik ang tunog", "buksan ang tunog" |
| Home | "home", "go home", "go to the home screen", "main menu" | |
| Back | "back", "go back", "previous screen" | "bumalik", "balik" |
| Play | "play", "resume", "continue", "play the video" | "i-play", "ituloy" |
| Pause | "pause", "pause the movie", "wait" | "i-pause", "sandali" |
| Stop | "stop", "stop the music" | "itigil", "ihinto" |
| Open an app | "open YouTube", "launch Netflix", "go to Disney plus" | "buksan ang YouTube", "pakibuksan ang Netflix" |
| Search | "search cats on YouTube", "find adobo recipe on YouTube", "play lofi music on YouTube", or just "search cats" while YouTube is open | "hanapin ang sinigang sa YouTube" |
| Turn off the TV | "turn off the TV", "power off", "switch off the television" (asks Yes/No first) | "patayin ang TV" |

**Apps you can open:** YouTube, Netflix, Prime Video and Disney+ (tested). The first time, Disney+ may show an "Open with" menu on the TV; choose Disney+ and **Always**. Spotify, YouTube Music, Viu, Plex, Kodi and Google Play Store are in the list but untested, and may not open on some TVs. An app opens only if it is installed on the TV.

**Search** works in YouTube from anywhere. For other apps, open and select the app's search box on the TV first, then say "search …".

**Tips:**
- **Say one command at a time.** "Pause and turn it down" is ignored on purpose, so the app never does half of what you said.
- **Leave out "for" when searching.** Say "search cats", not "search for cats". "For cats" can be heard as "forecasts".
- **Check what the app heard.** The words in quotes on the voice panel show what the phone understood. If they're wrong, tap **Speak again**.
- **Turning the TV on** isn't a voice command. Use the **On** button.
- Filipino recognition offline needs the phone's Filipino speech pack. Set the language in **Settings → Voice language**.

## Compatibility

### TVs

The app talks to Google's *Android TV Remote Service*, which is built into every Android TV and Google TV. It does not depend on the TV brand or model.

| TV | Status |
|---|---|
| Sony BRAVIA X75H (2020, Android TV) | **Tested, works** |
| Other Sony BRAVIA with **Android TV** (about 2015–2020, e.g. X80H, X85H, X90H, X800G, X950G) | Expected to work, not yet tested |
| Sony BRAVIA with **Google TV** (2021 and newer, e.g. X80K, X90L, BRAVIA 7/8/9) | Expected to work, not yet tested |
| Other brands with Android TV or Google TV (TCL, Hisense, Philips, Xiaomi, Nvidia Shield, Chromecast with Google TV, Google TV Streamer) | Expected to work, not yet tested |
| TVs **without** Android TV / Google TV: older or entry-level Sony BRAVIA running Sony's own system, Samsung (Tizen), LG (webOS), Roku TV, Fire TV | **Will not work** |

**Quick check:** if the TV has the **Google Play Store**, or its settings mention **Android TV** or **Google TV**, it should work.

What may differ between TVs:
- **Turning on from standby** needs the TV's network standby setting. On Sony it is called *Remote start*; other brands use names like *Wake on network*.
- **Opening apps by voice** works only for apps installed on that TV.

Tested it on another TV? Please open an issue with the model name and what worked, and it will be added to the table.

### Phones

| Android version | Status |
|---|---|
| Android 13 (Samsung Galaxy A14) | **Tested, works** |
| Android 12, 14, 15, 16 | Expected to work, not yet tested (the app targets Android 16, API 36) |
| Android 7.0–11 | Remote, touchpad and keyboard expected to work. Voice control works only with **cloud recognition** turned on, because offline recognition needs Android 12 or newer. |
| Android 17 and later | Expected to work for now. A future update may need to ask for Android's new local-network permission. |

The phone and TV must be on the **same Wi-Fi network** (not a guest network).

## Requirements

- An Android phone (see above) on the **same Wi-Fi network as the TV**
- An Android TV or Google TV, switched on
- For power-on over the network: turn on the TV's network standby setting (Sony: **Settings → Network & Internet → Remote start**)
- For offline voice control: Android 12 or newer, with the phone's offline speech language pack. The app offers to download it if missing.

## Build

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi   # app-arm64-v8a-release.apk for most phones
```

Release builds are signed with the key named in `android/key.properties`, which is not committed. If that file is missing (for example in a fork), the build falls back to the debug key, which is fine for installing on your own phone.

### Developing without a TV

```sh
flutter run --dart-define=MOCK_TV=true
```

This runs the app against an in-memory TV that speaks both protocols. Its pairing code is always **40BEEF**.

## Install on a phone over Wi-Fi

1. On the phone, open **Developer options → Wireless debugging → Pair device with pairing code**.
2. `adb pair <ip>:<pairing-port> <6-digit-code>`
3. `adb connect <ip>:<connect-port>` (shown on the Wireless debugging screen)
4. `adb install build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`

## Documentation

| Document | Contents |
|---|---|
| [Architecture](docs/architecture.md) | Layers, modules, data flow |
| [Protocol](docs/protocol.md) | Pairing and remote protocol as implemented |
| [Security](docs/security.md) | Threat model, controls, protocol limitations |
| [X75H validation checklist](docs/x75h-validation-checklist.md) | Physical test plan and report template |
| [Troubleshooting](docs/troubleshooting.md) | Common problems and fixes |
| [Known limitations](docs/known-limitations.md) | What is not implemented or not verified |

## Try it on your TV

Feel free to **fork this repo and test it on your own Android TV or Google TV**. You don't need to ask.

1. Easiest: install the ready-made APK from [Download](#download). Or fork the repo and build it yourself (see [Build](#build)).
2. Make sure the phone is on the same Wi-Fi network as the TV.
3. Open the app, tap **Find my TV** and pair with the code shown on your TV.

Please tell me how it went by [opening an issue](https://github.com/canaflj/SonyRemoteWithVoice/issues). Include:
- your TV brand and model, and your phone's model and Android version
- what worked and what didn't: buttons, power on/off, keyboard, voice commands

Working models will be added to the [compatibility table](#compatibility). Fixes and improvements are welcome as pull requests.

## Disclaimer

This is an independent, unofficial project for personal use. It is **not affiliated with, endorsed by, or sponsored by Sony or Google**. Sony and BRAVIA are trademarks of Sony Group Corporation. Android, Android TV, Google TV and YouTube are trademarks of Google LLC. Netflix and the other app, TV and device brand names mentioned here are trademarks of their respective owners. These names are used only to describe what the app works with. The Netflix, YouTube, Disney+ and Prime Video logos on the app-shortcut buttons belong to Netflix, Inc., Google LLC, Disney Enterprises, Inc. and Amazon.com, Inc. respectively; they are shown only to identify which app each button opens.

The app is provided as-is, without warranty (see [LICENSE](LICENSE)). Use it at your own risk.

## License

[MIT](LICENSE) © 2026 canaflj

## Attribution

The protobuf field numbers for the pairing (`polo.proto`) and remote (`remotemessage.proto`) messages follow the schemas published by the open-source [androidtvremote2](https://github.com/tronikos/androidtvremote2) project (Apache License 2.0). No code from that project is included. The messages are encoded by a small hand-written codec in `lib/data/atv_remote/proto/`.
