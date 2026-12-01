# Release checklist

Copy this list into the release notes draft and tick it off. **[auto]** items are done by the security check, **[manual]** items you do yourself.

## 1. Build (PC)

- [ ] [manual] `flutter test` passes
- [ ] [manual] Version bumped in `pubspec.yaml` (e.g. `0.2.0+2`)
- [ ] [manual] `android/key.properties` is present. Without it the APK gets the debug key and the gate fails
- [ ] [manual] Build the universal and split APKs:
      `flutter build apk --release` and `flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64`
- [ ] [manual] Copy and rename them into `D:\1_AIProjects\SonyRemote-release\v0.2.0\` as `SonyRemoteWithVoice-v0.2.0-universal.apk`, `-arm64.apk` and `-armv7.apk`

## 2. Local security check (PC)

- [ ] [manual] Start Docker Desktop (for ClamAV)
- [ ] [auto] `.\tool\security\verify-release.ps1 -ApkDir D:\1_AIProjects\SonyRemote-release\v0.2.0 -Tag v0.2.0 -Baseline D:\1_AIProjects\SonyRemote-release\v0.1.0`
      checks the signature, certificate, checksums, alignment, versions, permissions, embedded content, dependencies, ClamAV and Defender
- [ ] [manual] Result is PASS, or every WARNING in `security-out\APK_SECURITY_REPORT.md` is understood

## 3. On-device checks (phone, release APK)

Install the release APK on the phone. If the phone has a debug build, uninstall it first; pairing is lost.

```powershell
$adb = 'D:\1_AIProjects\LakbayPH\dev\Android\Sdk\platform-tools\adb.exe'
& $adb install -r SonyRemoteWithVoice-v0.2.0-arm64.apk
$pkg = 'app.braviaremote.bravia_remote'
```

- [ ] [manual] **Permissions at runtime.** Run `& $adb shell dumpsys package $pkg | Select-String 'permission'`. Only INTERNET and RECORD_AUDIO are listed, and RECORD_AUDIO is `granted=false` until you first tap the mic
- [ ] [manual] **Microphone only after a tap.** Open the app without tapping the mic: the green privacy dot must **not** appear. Tap the mic: the dot appears and goes away after the command. Check `& $adb shell dumpsys appops --package $pkg | Select-String RECORD_AUDIO`: the last access time matches your tap
- [ ] [manual] **No recordings stored.** Settings → Apps → BRAVIA Remote → Storage: the data size does not grow after several voice commands
- [ ] [manual] **Cloud speech is off by default.** On a fresh install, Settings in the app shows *Allow cloud speech recognition* = off
- [ ] [manual] **Network traffic.** Install [PCAPdroid](https://github.com/emanuele-f/PCAPdroid) (free, no root), choose *Target app: BRAVIA Remote*, start the capture, then pair, press buttons, use voice and leave the app in the background for 2 minutes. Expect **only** the TV's IP on ports 6466/6467 (plus mDNS 5353 during discovery). With cloud speech off, the app itself makes no internet connections. (Google's speech service is a separate app and is not shown under BRAVIA Remote.)
- [ ] [manual] **TLS pairing.** Pairing works and PCAPdroid shows TLS on 6466/6467, never plain text
- [ ] [manual] **Force stop and restart.** Run `& $adb shell am force-stop $pkg`, then reopen the app. It reconnects to the paired TV without asking for a new pairing code
- [ ] [manual] **No background activity.** After force stop, PCAPdroid shows no connections from the app until you open it again

Write a short result (date, phone, Android version, pass/fail per item) in a file such as `dynamic-results.md`. You can include it in the report with `--dynamic-notes dynamic-results.md` (verify_apk.py) on the next run.

## 4. GitHub release gate

- [ ] [manual] Commit and push the version bump to `main`
- [ ] [manual] GitHub → Releases → **Draft a new release**, tag `v0.2.0` (target `main`), paste the release notes, upload the 3 APKs (optionally also the local `SHA256SUMS.txt` so CI confirms the files arrived unchanged), then **Save draft**
- [ ] [auto] Actions → **Release security gate** → Run workflow → tag `v0.2.0`
- [ ] [auto] PASS: the release is published with `SHA256SUMS.txt` and `APK_SECURITY_REPORT.md`
- [ ] [manual] WARNING: read the run summary. If every item is fine, re-run with *accept_warnings*
- [ ] [manual] FAIL: do not publish. Fix the problem, delete the APKs from the draft, upload new ones and re-run

## 5. After publishing

- [ ] [manual] Download one APK from the public release page and compare its SHA-256 with `SHA256SUMS.txt` (`Get-FileHash <file> -Algorithm SHA256`)
- [ ] [manual] Share the `/releases/latest` link
