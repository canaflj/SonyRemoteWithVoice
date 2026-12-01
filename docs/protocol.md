# Android TV Remote Protocol v2: as implemented

Google does not publish this protocol. This description and the field numbers come from the open-source androidtvremote2 project (Apache-2.0), which Home Assistant uses. Behaviour the X75H must confirm is marked **(verify)**.

## Transport

| Port | Purpose | TLS |
|---|---|---|
| 6467 | Pairing ("polo") | Mutual TLS; client presents a self-signed certificate |
| 6466 | Remote control | Mutual TLS; the TV accepts only certificates it has paired with |

Discovery uses mDNS / DNS-SD service type `_androidtvremote2._tcp`. The record carries the remote port. The pairing port is assumed to be remote port + 1 **(verify)**.

Each message on both ports is a protobuf message prefixed with its length as a varint. The app rejects frames larger than 64 KiB.

## Pairing (port 6467)

| # | Client sends | TV replies |
|---|---|---|
| 1 | `pairing_request {service_name:"atvremote", client_name}` (field 10) | `pairing_request_ack {server_name}` (11) |
| 2 | `pairing_option {input_encodings:[{HEXADECIMAL, 6}], preferred_role: INPUT}` (20) | `pairing_option` (20) |
| 3 | `pairing_configuration {encoding:{HEXADECIMAL, 6}, client_role: INPUT}` (30) | `pairing_configuration_ack` (31). **The TV now shows the code.** |
| 4 | `pairing_secret {secret}` (40) | `pairing_secret_ack` (41) |

Every message carries `protocol_version: 2` and `status: 200`. Status 402 (`BAD_SECRET`) means the code was wrong.

### Secret derivation

```
code   = 6 hex chars shown on the TV, e.g. "4F0A9C" → bytes [4F, 0A, 9C]
secret = SHA-256( client RSA modulus ‖ client RSA exponent ‖
                  server RSA modulus ‖ server RSA exponent ‖ code[1..2] )
valid iff secret[0] == code[0]
```

Moduli and exponents are unsigned big-endian bytes with no leading zero bytes (exponent 65537 → `01 00 01`). The check byte lets the app reject a mistyped code without contacting the TV. Both public keys are in the hash, so a man-in-the-middle presenting a different key cannot complete pairing.

An independent Python/OpenSSL test value is in `test/protocol/pairing_secret_test.dart`.

## Remote session (port 6466)

| Field | Message | Direction | App behaviour |
|---|---|---|---|
| 1 | `remote_configure` | TV → app, then app → TV | Reply with feature mask 622 and device info |
| 2 | `remote_set_active` | TV → app, then app → TV | Reply with 622 |
| 8 / 9 | ping request / response | TV → app / app → TV | Echo `val1`; a 16 s silence ends the session |
| 10 | `remote_key_inject {key_code, direction}` | app → TV | Android `KeyEvent` code, direction `SHORT` (3) |
| 20 | `remote_ime_key_inject` | TV → app | Current app package |
| 21 | `remote_ime_batch_edit` | both | TV → app: IME counters. App → TV: replace field text (confirmed on X75H) |
| 22 | `remote_ime_show_request` | TV → app | A text field gained focus; carries its value |
| 40 | `remote_start {started}` | TV → app | Screen on/off (standby). An empty message means off |
| 50 | `remote_set_volume_level` | TV → app | Level, max and muted |

### Key codes used

| Button | Android key code |
|---|---|
| Up / Down / Left / Right / OK | 19 / 20 / 21 / 22 / 23 |
| Back / Home | 4 / 3 |
| TV settings | 176 **(verify)** |
| Volume + / − / Mute | 24 / 25 / 164 |
| Channel + / − | 166 / 167 **(tuner input only)** |
| Play-pause / Stop / Rewind / Fast forward | 85 / 86 / 89 / 90 |
| Input / Info / Guide | 178 / 165 / 172 **(verify)** |
| Power (toggle) | 26 |
| Enter / Delete | 66 / 67 |

### Power

The protocol offers only a POWER **toggle**. The app therefore:

- sends it only when the TV has reported its state through `remote_start`, and only if the state differs from the one requested;
- reports success only after the TV reports the new state within 15 s (otherwise it says "unconfirmed");
- can turn the TV on only while the TV keeps the remote service reachable in standby. That requires the TV's **Remote start** setting. This was confirmed working on the X75H on 2026-12-01.

## Sony BRAVIA IP Control (not implemented)

The X75H may also expose Sony's REST API (`/sony/system`, `/sony/IRCC`, port 80) and Simple IP Control (TCP 20060). Both are unencrypted HTTP/TCP. See [security.md](security.md) and [known-limitations.md](known-limitations.md).
