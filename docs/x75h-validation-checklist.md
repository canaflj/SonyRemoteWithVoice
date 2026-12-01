# Sony BRAVIA X75H: physical validation checklist and report

Automated tests run against a simulated TV and **do not prove** X75H compatibility. Run this checklist on the real TV and fill in the report below. Mark each item ✅ pass, ❌ fail (add notes) or ➖ not applicable.

## Test setup (record once)

| Item | Value |
|---|---|
| TV model (Settings → System → About → Model name) | |
| TV Android version / build | |
| Android TV Remote Service version (Settings → Apps) | |
| TV connection (Wi-Fi / Ethernet) | |
| Phone model / Android version | |
| App version | 0.1.0 |
| Date / tester | |

## Before testing

- [ ] TV and phone are on the same Wi-Fi network (not a guest network)
- [ ] TV: Settings → Network & Internet → **Remote start** is ON (needed for power-on tests)

## Checklist

| # | Test | Steps | Expected | Result | Notes |
|---|---|---|---|---|---|
| 1 | Discovery | Welcome → Find my TV | The X75H appears with its name and IP within 10 s | | |
| 2 | Manual IP | Enter the TV's IP manually | The pairing screen opens | | |
| 3 | First pairing | Choose the TV, read the code on the TV, type it | The TV shows a 6-character code. Pairing succeeds and the Remote screen shows "Connected". | | Is the code hex (0-9, A-F)? |
| 4 | Wrong code | Pair again and type a wrong code | "Code does not match"; you can retry with the right code | | |
| 5 | D-pad | Up/Down/Left/Right/OK on the home screen | Focus moves and items open | | |
| 6 | Back / Home | Press Back in an app, then Home | Goes back, then to the home screen | | |
| 7 | TV settings key | Press the gear button | TV settings / quick settings open | | Which panel opened? |
| 8 | Volume | Vol + ×3, Vol − ×3, Mute ×2 | Volume changes; the app shows "Volume N"; mute toggles | | Speakers / soundbar? |
| 9 | Channels | Ch + / Ch − on the TV tuner input | Channel changes (no effect outside the tuner is OK) | | |
| 10 | Input | Press Input | The input selector opens | | |
| 11 | Media | In YouTube/Netflix: play-pause, rewind, fast forward, stop | Playback responds | | Which apps tested? |
| 12 | Touchpad | Swipe in each direction, tap | One step per swipe at default sensitivity; tap selects | | |
| 13 | Keyboard | Open YouTube search, open the Keyboard screen, type "sony" | The keyboard screen activates; text appears in the TV field | | |
| 14 | Keyboard special characters | Type `Café 123 !?` | Text appears; note anything missing | | |
| 15 | Keyboard Enter | Press Enter | The search is submitted | | |
| 16 | Power off | Press Off | The TV enters standby; the app says "TV turned off" | | |
| 17 | Power on (Remote start ON) | After about 1 min in standby, press On | The TV wakes; the app says "TV turned on" | | Seconds until the picture appears? |
| 18 | Power on (Remote start OFF) | Disable Remote start, standby, press On | The app says "not reachable" or "unconfirmed" and never falsely says "turned on" | | |
| 19 | Long standby | Leave in standby for 30+ min, then press On | Note the behaviour | | |
| 20 | App restart | Force-stop the app and reopen | Reconnects automatically within 10 s | | |
| 21 | TV restart | Unplug the TV for 30 s, plug in, wait | The app shows Reconnecting, then Connected (or Retry works) | | |
| 22 | Wi-Fi drop | Phone Wi-Fi off for 10 s, then on | Reconnects | | |
| 23 | IP change | Change the TV's IP (router DHCP reservation) | The app re-discovers the TV and connects; the IP updates in Paired TVs | | |
| 24 | Re-pair | Paired TVs → Pair again | New pairing succeeds | | |
| 25 | Revocation | TV: clear the Android TV Remote Service data, then reconnect | The app shows "not paired" with a Pair button | | |
| 26 | Remove device | Paired TVs → Remove | The TV disappears from the list and the app disconnects | | |

## Report

| Summary | |
|---|---|
| Passed | __ / 26 |
| Failed | |
| Blocking issues | |
| X75H firmware tested | |
| Conclusion | Compatible / Compatible with limitations / Not compatible |

Attach notes for every failure: what you saw, the app message, and whether it reproduces.
