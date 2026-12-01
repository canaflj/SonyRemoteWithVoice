# BRAVIA Remote

An ad-free Android remote for the **Sony BRAVIA X75H** (2020, Android TV) that works over your local Wi-Fi. It speaks the Android TV Remote Protocol v2 directly to the TV. There's no account, no cloud service and no analytics.

> **Status: v0.1.0, working on a real Sony BRAVIA X75H** (tested 2026-12-01 with a Samsung Galaxy A14, Android 13). Confirmed on the TV: pairing, all remote buttons, power off and on, keyboard typing, and voice control (volume, opening YouTube and Netflix, YouTube search) with offline English recognition. 146 automated tests pass against a simulated TV. Still to check: automatic reconnection after the app or TV restarts, and the remaining items in [the hardware checklist](docs/x75h-validation-checklist.md). See [known limitations](docs/known-limitations.md).

## Features

- Automatic discovery (mDNS `_androidtvremote2._tcp`), plus manual IP entry
- Pairing with the 6-character code shown on the TV
- D-pad, OK, Back, Home, TV Settings, Input, volume, mute, channel and media keys
- Power on/off, reported as successful only after the TV confirms it
- Touchpad (swipes become D-pad steps, with adjustable sensitivity)
- Phone-keyboard text entry into TV text fields
- Multiple paired TVs, auto-reconnect, and re-discovery after the TV's IP address changes
- **Voice control** (mic button): English and Filipino/Taglish commands such as volume, mute, home, back, play/pause/stop, "open YouTube", "search for …" and "turn off the TV" (asks for confirmation first). Recognition runs on the phone; cloud recognition is opt-in.

## Requirements

- An Android phone running Android 7.0 (API 24) or later, on the **same Wi-Fi network as the TV**
- The TV switched on, with Google's *Android TV Remote Service* present (it is preinstalled on Sony Android TVs)
- For power-on over the network: on the TV, enable **Settings → Network & Internet → Remote start**

## Build

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi   # app-arm64-v8a-release.apk for most phones
```

Release builds are currently signed with the debug key, which is fine for side-loading. Add a real signing config in `android/app/build.gradle.kts` before distributing.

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

## Disclaimer

This is an independent, unofficial project for personal use. It is **not affiliated with, endorsed by, or sponsored by Sony or Google**. Sony and BRAVIA are trademarks of Sony Group Corporation. Android, Android TV, Google TV and YouTube are trademarks of Google LLC. Netflix and other app names are trademarks of their respective owners. These names are used only to describe what the app works with.

The app is provided as-is, without warranty (see [LICENSE](LICENSE)). Use it at your own risk.

## License

[MIT](LICENSE) © 2026 canaflj

## Attribution

The protobuf field numbers for the pairing (`polo.proto`) and remote (`remotemessage.proto`) messages follow the schemas published by the open-source [androidtvremote2](https://github.com/tronikos/androidtvremote2) project (Apache License 2.0). No code from that project is included. The messages are encoded by a small hand-written codec in `lib/data/atv_remote/proto/`.
