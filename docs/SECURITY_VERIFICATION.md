# How releases are verified

Every public APK goes through a security check before it is published. The check has two parts:

1. **On the maintainer's PC** (`tool/security/verify-release.ps1`). This runs right after building, and adds a Microsoft Defender scan.
2. **On GitHub** (the *Release security gate* workflow). This re-checks the files that were actually uploaded. The draft release is published only if the result is PASS.

The APKs are built and signed on the maintainer's PC. The signing key is never uploaded to GitHub, so CI can **verify** the APKs but cannot build or sign them.

## What is checked

| # | Check | Tool | Required for PASS |
|---|---|---|---|
| 1 | SHA-256 of every APK, written to `SHA256SUMS.txt` (compared with the build-time file if one is present) | Python | yes |
| 2 | Signature is valid (v2/v3), which also proves no byte was changed after signing | `apksigner` | yes |
| 3 | Signing certificate equals the published one in `security/release-cert-sha256.txt` | `apksigner` | yes |
| 4 | ZIP alignment (4 bytes, plus 16 KB pages for native libraries) | `zipalign` | yes |
| 5 | Package name, version, versionCode and targetSdk. All variants come from one build, and the tag equals `v<versionName>` | `aapt2` | yes |
| 6 | Manifest: every permission is explained in `security/permission-policy.json`. Exported components, debuggable/testOnly, backup and cleartext settings are checked | `aapt2` | yes |
| 7 | Embedded content: DEX/.so inventory, web addresses, possible hardcoded secrets, dynamic code loading, root/SMS/accessibility markers, unexpected native libraries | Python | yes |
| 8 | Known vulnerabilities in Dart packages (`pubspec.lock`) and in AndroidX/Kotlin libraries inside the APK | OSV.dev API | yes |
| 9 | Malware scan of each APK | ClamAV | yes |
| 10 | Malware scan of each APK | Microsoft Defender (PC only) | no |
| 11 | Hash lookup (upload only if explicitly enabled) | VirusTotal | no (optional) |
| 12 | Deep static analysis | MobSF (local Docker) | no (optional) |
| 13 | Behaviour on a real phone | manual, see [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) | manual |

Google Play Protect is reported as *not applicable*, because the app is not distributed through Google Play.

## Results

| Result | Meaning | What happens on GitHub |
|---|---|---|
| **PASS** | Every required check ran and found nothing unexplained | Reports are attached and the draft is published |
| **WARNING** | A required check could not run (for example, a scanner was unreachable), or something needs a human to look at it | Stays a draft. Read the report. If every item is fine, re-run with *accept_warnings* |
| **FAIL** | Bad or foreign signature, file changed after signing, malware detection, debuggable build, unexplained dangerous permission, high/critical vulnerability, or a possible hardcoded secret | Stays a draft. Fix the problem and upload new APKs |

A PASS is never given when a required check was skipped. A clean antivirus result does not prove an APK is malware-free. It only means none of the scanners recognised a known threat.

## Reports

All reports are written to the output folder (`security-out/` by default):

| File | Contents |
|---|---|
| `APK_SECURITY_REPORT.md` | The full report: files, checksums, certificate, permission audit, endpoints, dependencies, malware scans, findings, tool versions, outstanding risks, and the final result |
| `APK_INTEGRITY_REPORT.md` | Sizes, checksums, signature schemes, alignment, versions, and size change since the last release |
| `SIGNING_CERTIFICATE.md` | Certificate subject and fingerprints for each APK |
| `DEPENDENCY_INVENTORY.md` | Every Dart package, embedded Android library, native library and DEX file, and any known vulnerabilities |
| `SHA256SUMS.txt` | Checksums, in the same format as previous releases |
| `security-results.json` | Everything above, machine-readable |

## Running it on your PC (Windows)

**Needs:** Python 3, Java (for `apksigner`), and the Android SDK build-tools (any version 35 or later). These are already installed for building the app. For ClamAV, either start **Docker Desktop** (the script pulls `clamav/clamav:stable` the first time, about 300 MB) or install ClamAV for Windows and put `clamscan` on PATH.

```powershell
.\tool\security\verify-release.ps1 -ApkDir D:\1_AIProjects\SonyRemote-release\v0.2.0 -Tag v0.2.0 `
    -Baseline D:\1_AIProjects\SonyRemote-release\v0.1.0
```

- The exit code is `0` for PASS, `1` for FAIL and `2` for WARNING. Reports are written to `<ApkDir>\security-out`.
- Without the internet, add `-Offline`. The OSV and VirusTotal checks are then skipped, so the result can be WARNING at best.
- The script finds the build-tools automatically (in `ANDROID_HOME` or the usual SDK folders). Otherwise pass `-BuildTools <sdk>\build-tools\37.0.0`.

On Linux or macOS, or to call the checker directly:

```bash
python3 -I tool/security/verify_apk.py --apks <folder> --tag v0.2.0 [--baseline <old-folder>] [--offline]
```

## Running it on GitHub

1. Build and sign the APKs on the PC, and optionally run the local check.
2. On GitHub, go to **Releases → Draft a new release**. Set the tag to `v0.2.0` (create it on publish, target `main`), upload the three APKs, and click **Save draft**. Do **not** click Publish.
3. Go to **Actions → Release security gate → Run workflow**, and enter `v0.2.0`.
4. After about 5–10 minutes:
   - **Green:** the release is published with `SHA256SUMS.txt` and `APK_SECURITY_REPORT.md` attached.
   - **Red:** open the run. The report is in the run summary and in the `apk-security-report-v0.2.0` artifact.

| Option | Default | Effect |
|---|---|---|
| `publish` | on | Off = verify only. Use this to test the workflow or to re-check a published release |
| `accept_warnings` | off | Publish even on WARNING. Use it only after reading the report from a previous run |
| `vt_upload` | off | Upload APKs that VirusTotal has never seen (see the warning below) |

## Secrets and external services

None are required.

| Name | Where | Used for |
|---|---|---|
| `VT_API_KEY` | GitHub: Settings → Secrets and variables → Actions. PC: `$env:VT_API_KEY` | Optional VirusTotal lookup. Get a free key at virustotal.com (Profile → API key) |
| `MOBSF_API_KEY` | PC environment only | Optional local MobSF scan |

- Never put keys in files in this repository. GitHub hides secrets in workflow logs, and the script never prints them.
- **OSV.dev** receives only package names and versions. No APK is sent.
- **VirusTotal** receives only the SHA-256 hash by default. With `vt_upload` / `-VtUpload`, an APK VirusTotal does not already know is **uploaded**. Uploaded files are shared with VirusTotal's security partners and can be downloaded by its paying customers. For this open-source app that is acceptable, but it is still off by default. The public API allows 4 requests per minute, so a lookup takes about 15 seconds per APK.
- **MobSF** is used only on a server you run yourself. The script refuses non-local MobSF addresses unless you pass `--mobsf-allow-remote`.

## Optional: MobSF deep scan (PC, Docker)

```powershell
docker run -d --name mobsf -p 8000:8000 opensecurity/mobile-security-framework-mobsf:latest
# Open http://127.0.0.1:8000, copy the REST API key from the API docs page, then:
$env:MOBSF_API_KEY = '<key>'
.\tool\security\verify-release.ps1 -ApkDir <folder> -Tag v0.2.0 -MobsfUrl http://127.0.0.1:8000
```

MobSF "high" findings become WARNING. Many are false positives for Flutter apps. Review each one, then either fix it or add it with a reason to `security/accepted-findings.json` under `mobsf`.

## When a check flags something new

| Finding | What to do |
|---|---|
| New permission | Find out which plugin added it (`android/app/build/intermediates/merged_manifests/`). If it is needed, add it to `security/permission-policy.json` with a plain-English reason. Do not remove permissions blindly: a plugin may stop working |
| New web address / code marker | Check where it comes from (app code is in `libapp.so`, Flutter in `libflutter.so`, Java/Kotlin in `classes.dex`). If it is harmless, add it to `security/accepted-findings.json` with a reason |
| Possible secret | Treat it as real until proven otherwise. A real key must be removed and revoked. Only a confirmed false positive goes in `accepted-findings.json` (keyed by the SHA-256 shown in the report, never by the value) |
| Vulnerability | Update the package (`flutter pub upgrade`, or a newer Flutter for AndroidX). If it is not reachable in this app, explain why in `accepted-findings.json` under `vulnerabilities` |
| Certificate mismatch | The APK was signed with the wrong key, such as the debug key when `android/key.properties` was missing. Rebuild. Never replace `release-cert-sha256.txt` unless you deliberately rotated the key |
| Size jump | Usually a new library or Flutter upgrade. Confirm it is expected |

## Files

| File | Purpose |
|---|---|
| `tool/security/verify_apk.py` | The checker (Python standard library only) |
| `tool/security/verify-release.ps1` | Windows wrapper |
| `.github/workflows/release-security.yml` | GitHub release gate |
| `security/release-cert-sha256.txt` | Public fingerprint of the release certificate |
| `security/permission-policy.json` | Allowed permissions, exported components, native libraries and release flags |
| `security/accepted-findings.json` | Reviewed findings with reasons |
| `docs/RELEASE_CHECKLIST.md` | Step-by-step release list, including the manual phone checks |
