# Architecture

## Layers

```
┌──────────────────────────── presentation ───────────────────────────────┐
│ screens/  Welcome · Discovery · Pairing · Remote · Touchpad · Keyboard  │
│           Paired TVs · Settings      widgets/  KeyButton · DPad · Banner│
└───────────────┬─────────────────────────────────────────────────────────┘
                │ depends only on domain interfaces (via AppScope)
┌───────────────▼──────────────── domain ─────────────────────────────────┐
│ services.dart  TvDiscoveryService · TvPairingService · PairingSession   │
│                TvConnectionService · TvRemoteCommandService             │
│                TvDeviceRepository                                       │
│ entities/      TvDevice · TvEndpoint · RemoteKey · TvSessionState       │
│ tv_exception.dart · endpoint_validation.dart                            │
└───────────────▲─────────────────────────────────────────────────────────┘
                │ implemented by
┌───────────────┴──────────────── data ───────────────────────────────────┐
│ atv_remote/   AtvPairingService ──┐        AtvConnectionService         │
│               (port 6467)         │        (port 6466, reconnect, power)│
│               pairing_secret · x509_rsa    AtvRemoteSession (ping/ack)  │
│               proto/ (wire codec, messages) · framing · key_codes       │
│ platform/     SecureTransport ◄── PlatformSecureTransport ──┐           │
│               ClientIdentity  ◄── PlatformClientIdentity ───┤ channels  │
│               NsdDiscoveryService ──────────────────────────┤           │
│ persistence/  PrefsDeviceRepository · SettingsRepository    │           │
│ mock/         MockTv · MockSecureTransport (tests, MOCK_TV) │           │
└─────────────────────────────────────────────────────────────┼───────────┘
                                                              │
┌───────────────────────── Android (Kotlin) ──────────────────▼───────────┐
│ KeystoreIdentity   RSA-2048 key in AndroidKeyStore (non-exportable)     │
│ TlsSocketBridge    SSLSocket + Keystore KeyManager + pinning TrustMgr   │
│ NsdDiscoveryBridge NsdManager browse/resolve of _androidtvremote2._tcp  │
└─────────────────────────────────────────────────────────────────────────┘
```

`lib/app/dependencies.dart` is the composition root. It is the only file that names concrete classes, and it swaps in the mock stack when the app is built with `MOCK_TV=true`.

## Voice control

```
mic tap → SpeechRecognitionService (SpeechBridge.kt: on-device first, cloud only if allowed)
        → transcript → RuleBasedInterpreter (domain/voice: one allowlisted VoiceIntent or reject)
        → [confirmation for PowerOff] → VoiceCommandExecutor → TvRemoteCommandService
```

The voice module uses only domain interfaces, so it does not depend on the TV protocol. An Ollama or Whisper implementation could be swapped in behind `IntentInterpreter` or `SpeechRecognitionService` respectively.

## Why TLS runs in Kotlin

Dart's `SecureSocket` only accepts a client private key as PEM bytes, which would force the key out of the Android Keystore. Instead, Kotlin owns the TLS socket and moves raw bytes only. Everything protocol-related (framing, protobuf, the pairing maths, state machines) stays in Dart behind the `SecureTransport` interface, so all of it is tested against `MockSecureTransport` without a device.

## Main flows

**Pairing** (`AtvPairingService`):

1. TLS to port 6467, presenting the Keystore certificate.
2. `pairing_request` → `pairing_option` → `pairing_configuration`. The TV shows a code.
3. The user types the code. The app derives the secret (see [protocol.md](protocol.md)), checks the check byte locally, sends `pairing_secret`, and receives an ack.
4. The TV certificate's SHA-256 is stored as the device ID and pin.

**Connection** (`AtvConnectionService` and `AtvRemoteSession`):

1. TLS to port 6466 with the pinned certificate.
2. The app answers `remote_configure` / `remote_set_active` / pings.
3. State events (power, volume, IME focus, current app) feed `TvSessionState`.
4. If the TV is silent for 16 s, or the connection drops, the app reconnects with backoff (1, 2, 4, 8, 15, 30 s; up to 8 attempts).
5. If the stored address doesn't answer, the app re-discovers the TV by name. The pinned certificate then confirms it is the same TV before the new IP is saved.

## Module rules

- The UI never imports `data/` protocol code. It talks to the domain interfaces through `context.deps`.
- Every value that crosses the network or comes from storage is validated: hosts must be private IPv4, ports must be in range, names are sanitised, frames are capped at 64 KiB, and malformed protobuf is rejected.
- The Sony BRAVIA IP Control adapter is **not implemented** (see [known-limitations.md](known-limitations.md)). The interfaces allow adding it as another implementation of `TvRemoteCommandService` without UI changes.
