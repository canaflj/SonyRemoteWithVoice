# Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| The TV isn't found automatically | Phone on another network or a guest network; router blocks multicast (common on mesh and ISP routers) | Put both on the same main Wi-Fi network. Use **Enter the IP address** (TV: Settings → Network & Internet → your network). |
| "TV not reachable" | TV off or in deep standby, wrong IP, or AP/client isolation on the router | Turn the TV on. Check the IP. Disable "AP isolation" / "client isolation" on the router. |
| No code appears on the TV | Another pairing dialog is open, or the remote service is busy | Press Back on the TV, then try again. Restart the TV if it persists. |
| "That code does not match" | Typo; the code changed | Codes use 0-9 and A-F only. If the TV shows a new code, use the new one. |
| "This phone is not paired with the TV" | The TV forgot this phone (factory reset, cleared remote-service data) | Tap **Pair** and pair again. |
| "A different device answered at this TV's address" | Another device now has the TV's old IP (DHCP), or the TV was factory-reset (new certificate) | If the TV was reset, remove it and pair again. Otherwise, a DHCP reservation for the TV avoids this. |
| Power on does nothing | **Remote start** is off, or the TV is in deep standby | Enable TV Settings → Network & Internet → Remote start. The app only says "turned on" when the TV confirms. |
| "TV has not reported its power state yet" | Just connected | Wait a second and retry. |
| Keyboard stays disabled | No TV text field has focus | Select a search box on the TV first. Some apps use their own on-screen keyboard that doesn't accept remote text. |
| Keeps "Reconnecting…" | Weak Wi-Fi; phone battery saver suspends networking | Move closer to the router. Exclude the app from battery optimisation. |
| Channel buttons do nothing | Not on the TV tuner input | Expected. Channel keys only work on live TV. |

## Developer checks

- **Simulated TV:** `flutter run --dart-define=MOCK_TV=true` (code **40BEEF**).
- **Ports reachable from a PC on the same LAN:** run `Test-NetConnection <tv-ip> -Port 6466` and the same with `-Port 6467` (PowerShell).
- **mDNS from a PC:** `dns-sd -B _androidtvremote2._tcp` (Bonjour) or `avahi-browse -r _androidtvremote2._tcp` (Linux).
- **Windows:** multicast replies can be dropped if a virtual adapter (Hyper-V/WSL) is preferred, or if Windows Firewall blocks the tool.
