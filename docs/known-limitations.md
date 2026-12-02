# Known limitations (v0.2.0)

## Hardware verification status

**Confirmed on hardware (2026-12-01, X75H at platform `BRAVIA_VU1_UC`, Samsung SM-A145P with Android 13):** pairing on 6467 and remote connection on 6466, both over TLS 1.3 with the Keystore client key. The remote controls worked, and power off and power on (from standby) were both confirmed by the TV, and keyboard text entry into a TV search field worked. Voice control was confirmed with on-device en-US recognition: "open YouTube", "open Netflix", and YouTube search both from inside YouTube and from the home screen ("search for … on YouTube"). Sony REST/IRCC (port 80) and Simple IP Control (port 20060) did not respond on this TV.

Still to check with the [X75H checklist](x75h-validation-checklist.md). These are implemented but tested only against the simulated TV:

- Key codes for TV Settings (176), Input (178), Info (165) and Guide (172) on Sony's launcher
- Android 7–8 phones: Keystore RSA client authentication with older Conscrypt versions

## Not implemented

| Feature | Why | Path forward |
|---|---|---|
| Sony BRAVIA IP Control adapter (REST/IRCC, Simple IP Control) | Optional in the spec. It is unencrypted, and whether the X75H exposes it depends on region and firmware, so it must be checked on the TV first. | Add `SonyBraviaAdapter` implementing `TvRemoteCommandService` (opt-in, PSK-based, labelled unencrypted) |
| Wake-on-LAN | Usually works only over Ethernet on Sony TVs, not over Wi-Fi | Optional add-on once the TV's MAC can be learned (mDNS TXT `bt` / ARP) |
| Long-press / key repeat (e.g. hold volume) | The protocol supports START_LONG/END_LONG, but it isn't wired to the UI | Add hold gestures to `KeyButton` |
| Ollama natural-language interpreter | Deferred at the user's request | Implement `IntentInterpreter` backed by Ollama on a LAN PC (text only, JSON schema output, allowlist) |
| Offline Whisper recogniser | Large model (40–150 MB) and slow on entry-level phones; the system on-device recogniser is used instead | Implement `SpeechRecognitionService` with whisper.cpp if needed |

## Voice control limits

- **Installed apps cannot be listed** over the Android TV Remote protocol, and Sony's API that can list them is off on this TV. Voice can open only apps in the built-in registry (`lib/domain/voice/tv_app.dart`). Success is reported only when the TV shows that app in front. YouTube, Netflix, Prime Video (`https://app.primevideo.com`) and Disney+ (`https://www.disneyplus.com`) links are confirmed on the X75H. The first time, Disney+ may show Android's "Open with" menu; choose Disney+ and **Always**. The X75H ignores `market://launch?id=…` links, which the other registry entries (Spotify, YouTube Music, Viu, Plex, Kodi, Play Store) still use, so those may not open.
- **Voice search** types into a TV search box that is already open, or uses YouTube's results link ("search … on YouTube"). Other apps need their search box opened first.
- **Filipino recognition** works offline only if the phone has (or can download) an on-device fil-PH model. Otherwise it needs cloud recognition to be allowed.
- Only one command per phrase. "Pause and turn it down" is rejected on purpose.

## Behavioural limits

- The keyboard replaces the whole TV field on each change, rather than sending individual keystrokes. The app never learns when the TV field loses focus, so the keyboard stays enabled until the connection resets.
- The touchpad sends D-pad steps. The protocol has no pointer or cursor.
- Power is a toggle. If the TV hasn't reported its state yet, the app refuses rather than guessing.
- If Android 17 is targeted (targetSdk 37), the new runtime permission `ACCESS_LOCAL_NETWORK` must be requested. The current targetSdk is 36.
- Discovery depends on multicast. Some routers block it, and manual IP entry is the fallback.
