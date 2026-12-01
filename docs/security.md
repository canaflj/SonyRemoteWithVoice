# Security

## Assets

1. **This phone's client private key.** Whoever holds it can control every paired TV from the local network.
2. **The TV's identity** (its certificate pin), which stops the app from sending commands to an impostor.

## Controls

| Area | Control | Where |
|---|---|---|
| Key storage | RSA-2048 key generated in **AndroidKeyStore**. It is non-exportable, and TLS signing happens inside the Keystore. | `KeystoreIdentity.kt` |
| Key use | SIGN (PKCS#1, PSS; NONE/SHA-2 digests) plus raw-RSA DECRYPT with no padding. Conscrypt needs the raw private-key operation to produce TLS 1.3 RSA-PSS signatures with a Keystore key. The key is still non-exportable and is used only by this app's TLS stack. | `KeystoreIdentity.kt` |
| Pairing | The code is bound to both TLS public keys (SHA-256). A man-in-the-middle cannot complete pairing. A wrong code is detected locally and not sent. | `pairing_secret.dart` |
| TV authentication | The TV's certificate SHA-256 is pinned at pairing and enforced **inside the TLS handshake**, before any command is sent. A mismatch is never retried automatically. | `TlsSocketBridge.kt`, `AtvConnectionService` |
| Encryption | All TV traffic uses TLS. The app has no cleartext channel (`usesCleartextTraffic=false`). | manifest |
| Network scope | Hosts from discovery, manual entry or storage must be private or link-local IPv4. Public addresses are rejected. | `endpoint_validation.dart` |
| Input validation | Protobuf parser bounds-checks every field. Frames are capped at 64 KiB. Certificates are DER-parsed with length checks. TV names are sanitised. Text is stripped of control characters and capped at 256 characters. | `proto_wire.dart`, `framing.dart`, `x509_rsa.dart` |
| Resource limits | 6 s connect/handshake timeout, 10 s per pairing step, 16 s silence watchdog, at most 8 open sockets, at most 32 queued mDNS resolves, retry budget of 8 | various |
| Logging | The pairing code, secret, key material and certificates are never logged. Error details carry exception class names only. | all |
| Permissions | `INTERNET`, plus `RECORD_AUDIO` for voice control, requested only on the first microphone tap. No location, no storage, no accounts. | manifest |
| Microphone | Records only after a tap on the microphone button, and only for one utterance. It stops at the result, a timeout or Cancel. No audio is stored. The transcript is shown and then discarded. | `SpeechBridge.kt`, `voice_controller.dart` |
| Speech privacy | The on-device recogniser is used by default, so audio stays on the phone. A cloud recogniser (which sends audio to Google) is used only if the user turns on **Allow cloud speech recognition** (off by default). | `platform_speech_recognition.dart` |
| Voice → TV | Speech can only become one of 12 allowlisted intents (sealed `VoiceIntent`). Compound, ambiguous and unknown phrases are rejected. Power-off needs an on-screen confirmation. App links are limited to `https://` and `market://launch?id=`. No shell commands, raw key codes or arbitrary links can be produced from speech. | `rule_interpreter.dart`, `voice_command_executor.dart`, `AtvConnectionService.launchApp` |
| Privacy | No analytics, no crash reporting, no cloud. Backup and device transfer are disabled (`allowBackup=false` plus data-extraction rules), because pins are useless without the Keystore key. | manifest |
| Persistence | SharedPreferences holds only non-secret data (names, IPs, certificate fingerprints, settings). Stored entries are validated like network input. | `prefs_device_repository.dart` |

## Limitations

1. **Pairing trusts on first use.** There is no CA. The pairing code is the only thing that authenticates the TV. Anyone who can see the TV screen and sits on the same network while you pair could pair their own phone too. That is equally true of Google's own remote app.
2. **The TV, not this app, decides who stays paired.** Removing a TV in the app forgets it locally only. To revoke a phone on the TV side, clear the *Android TV Remote Service* app's data on the TV (Settings → Apps).
3. **Any app on the TV's network can try to pair.** The TV shows the code on screen, so an attacker also needs to see the screen.
4. **Power-on requires Remote start**, which keeps the TV's network services listening in standby.
5. **Sony IP Control (not implemented) is unencrypted.** The Pre-Shared Key travels in a plain HTTP header, and Simple IP Control (TCP 20060) has no authentication. If it is ever added, it must be opt-in, off by default, and labelled as unencrypted.
6. **Release signing.** Published APKs are signed with a private release key that is kept outside the repository. Forks without `android/key.properties` build with the debug key.
7. **Backup.** Because backups are disabled, a new phone must pair again. This is intentional.
8. **Rooted phones.** On a rooted phone the Keystore is only as strong as the device's hardware-backed keystore implementation.
