#!/usr/bin/env python3
"""APK security, integrity and malware verification for BRAVIA Remote.

Runs before every public release, locally (Windows) and in GitHub Actions.
Python standard library only. Read-only: it never modifies, re-signs or
uploads an APK unless an upload option is passed explicitly.

    python -I tool/security/verify_apk.py --apks DIR [--out security-out]
        [--tag v0.1.0] [--baseline DIR_OR_JSON] [--expected-sums FILE]
        [--build-tools DIR] [--offline]
        [--vt-upload] [--mobsf-url http://127.0.0.1:8000]

Exit code: 0 = PASS, 1 = FAIL, 2 = WARNING.
See docs/SECURITY_VERIFICATION.md for what every check means.
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import ipaddress
import json
import math
import os
import platform
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import zipfile
from pathlib import Path

SCRIPT_VERSION = "1.0.0"
REPO = Path(__file__).resolve().parents[2]
POLICY_FILE = REPO / "security" / "permission-policy.json"
CERT_FILE = REPO / "security" / "release-cert-sha256.txt"
ACCEPTED_FILE = REPO / "security" / "accepted-findings.json"
PUBSPEC_LOCK = REPO / "pubspec.lock"
USER_AGENT = f"apk-release-verifier/{SCRIPT_VERSION}"

FAIL, WARN, INFO = "FAIL", "WARNING", "INFO"

# Required checks: a PASS is impossible unless every one of these ran.
REQUIRED_CHECKS = [
    "checksums", "signature", "certificate", "alignment", "metadata",
    "manifest", "embedded_content", "dependencies", "malware_clamav",
]

# Permissions the task asks us to look at explicitly, with protection level.
# "dangerous" = runtime permission; "special"/"sensitive" = treated as high
# risk because Android or Google Play restricts them.
KNOWN_PERMISSIONS = {
    "android.permission.INTERNET": "normal",
    "android.permission.RECORD_AUDIO": "dangerous",
    "android.permission.ACCESS_NETWORK_STATE": "normal",
    "android.permission.ACCESS_WIFI_STATE": "normal",
    "android.permission.CHANGE_WIFI_MULTICAST_STATE": "normal",
    "android.permission.CHANGE_WIFI_STATE": "normal",
    "android.permission.NEARBY_WIFI_DEVICES": "dangerous",
    "android.permission.ACCESS_LOCAL_NETWORK": "dangerous",
    "android.permission.ACCESS_FINE_LOCATION": "dangerous",
    "android.permission.ACCESS_COARSE_LOCATION": "dangerous",
    "android.permission.ACCESS_BACKGROUND_LOCATION": "dangerous",
    "android.permission.READ_EXTERNAL_STORAGE": "dangerous",
    "android.permission.WRITE_EXTERNAL_STORAGE": "dangerous",
    "android.permission.MANAGE_EXTERNAL_STORAGE": "special",
    "android.permission.READ_MEDIA_IMAGES": "dangerous",
    "android.permission.READ_MEDIA_VIDEO": "dangerous",
    "android.permission.READ_MEDIA_AUDIO": "dangerous",
    "android.permission.CAMERA": "dangerous",
    "android.permission.READ_CONTACTS": "dangerous",
    "android.permission.WRITE_CONTACTS": "dangerous",
    "android.permission.GET_ACCOUNTS": "dangerous",
    "android.permission.SEND_SMS": "dangerous",
    "android.permission.READ_SMS": "dangerous",
    "android.permission.RECEIVE_SMS": "dangerous",
    "android.permission.READ_PHONE_STATE": "dangerous",
    "android.permission.CALL_PHONE": "dangerous",
    "android.permission.READ_CALL_LOG": "dangerous",
    "android.permission.BLUETOOTH_CONNECT": "dangerous",
    "android.permission.BLUETOOTH_SCAN": "dangerous",
    "android.permission.BODY_SENSORS": "dangerous",
    "android.permission.POST_NOTIFICATIONS": "dangerous",
    "android.permission.FOREGROUND_SERVICE": "normal",
    "android.permission.FOREGROUND_SERVICE_MICROPHONE": "normal",
    "android.permission.RECEIVE_BOOT_COMPLETED": "normal",
    "android.permission.WAKE_LOCK": "normal",
    "android.permission.SYSTEM_ALERT_WINDOW": "special",
    "android.permission.REQUEST_INSTALL_PACKAGES": "special",
    "android.permission.QUERY_ALL_PACKAGES": "sensitive",
    "android.permission.BIND_ACCESSIBILITY_SERVICE": "special",
    "android.permission.BIND_DEVICE_ADMIN": "special",
    "android.permission.BIND_NOTIFICATION_LISTENER_SERVICE": "special",
    "android.permission.PACKAGE_USAGE_STATS": "special",
    "android.permission.READ_LOGS": "special",
}
HIGH_RISK_PROTECTION = {"dangerous", "special", "sensitive"}
COMPONENT_TAGS = ("activity", "activity-alias", "service", "receiver", "provider")

SECRET_PATTERNS = {
    "Google API key": rb"AIza[0-9A-Za-z_\-]{35}",
    "AWS access key": rb"(?:AKIA|ASIA)[0-9A-Z]{16}",
    "Private key block": rb"-----BEGIN (?:RSA |EC |DSA |OPENSSH |ENCRYPTED )?PRIVATE KEY-----",
    "GitHub token": rb"(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{60,}",
    "Slack token": rb"xox[abposr]-[A-Za-z0-9\-]{10,}",
    "Stripe key": rb"(?:sk|rk)_live_[A-Za-z0-9]{20,}",
    "OpenAI/Anthropic key": rb"sk-(?:ant-|proj-)?[A-Za-z0-9_\-]{32,}",
    "Assigned secret": rb"(?i)(?:api[_-]?key|secret|access[_-]?token|password|passwd)[\"']?\s*[:=]\s*[\"'][A-Za-z0-9_\-+/=]{12,}[\"']",
}
# Code markers worth a human look. Present in many legit apps; they are
# informational once reviewed and listed in accepted-findings.json.
CODE_MARKERS = {
    "Ldalvik/system/DexClassLoader;": "loads DEX code from a file at runtime",
    "Ldalvik/system/InMemoryDexClassLoader;": "loads DEX code from memory at runtime",
    "Ldalvik/system/BaseDexClassLoader;": "custom DEX class loading",
    "Ljava/lang/ProcessBuilder;": "starts OS processes",
    "/system/bin/su": "root (su) access",
    "/system/xbin/su": "root (su) access",
    "Landroid/app/admin/DeviceAdminReceiver;": "device administrator",
    "Landroid/accessibilityservice/AccessibilityService;": "accessibility service",
    "Landroid/telephony/SmsManager;": "sends SMS",
    "Landroid/hardware/Camera;": "camera access",
    "Landroid/location/LocationManager;": "location access",
    "Ljavax/net/ssl/X509TrustManager;": "custom TLS certificate validation (review: must not trust all)",
    "Ljavax/net/ssl/HostnameVerifier;": "custom hostname verification (review: must not allow all)",
    "Landroid/webkit/WebView;": "WebView",
    "addJavascriptInterface": "WebView JavaScript bridge",
    "setJavaScriptEnabled": "WebView JavaScript",
    "Ljava/net/HttpURLConnection;": "HTTP client",
}
URL_RE = re.compile(rb"(?:https?|wss?|ftp)://[A-Za-z0-9.\-_~:/?#\[\]@!$&'()*+,;=%]{3,}")
HOST_RE = re.compile(r"^(?:[a-z0-9](?:[a-z0-9\-]{0,61}[a-z0-9])?\.)+[a-z]{2,24}$")
PRINTABLE_RE = re.compile(rb"[\x20-\x7e]{6,}")

MAVEN_SPECIAL = {
    "kotlinx_coroutines_core": "org.jetbrains.kotlinx:kotlinx-coroutines-core",
    "kotlinx_coroutines_android": "org.jetbrains.kotlinx:kotlinx-coroutines-android",
}


def now_utc() -> str:
    return dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def log(msg: str) -> None:
    print(f"[verify] {msg}", file=sys.stderr, flush=True)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def run(cmd: list[str], timeout: int = 600) -> tuple[int, str]:
    """Run a command; return (exit code, stdout+stderr). Never raises."""
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                           encoding="utf-8", errors="replace")
        return p.returncode, (p.stdout or "") + (p.stderr or "")
    except FileNotFoundError:
        return 127, f"not found: {cmd[0]}"
    except subprocess.TimeoutExpired:
        return 124, f"timed out after {timeout}s: {cmd[0]}"
    except OSError as e:
        return 126, f"{type(e).__name__}: {e}"


def http(method: str, url: str, headers: dict | None = None, data: bytes | None = None,
         timeout: int = 60) -> tuple[int, object]:
    """Small JSON HTTP helper. Returns (status, parsed JSON or text). 0 = no network."""
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"User-Agent": USER_AGENT, **(headers or {})})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            body = r.read()
            status = r.status
    except urllib.error.HTTPError as e:
        body, status = e.read(), e.code
    except (urllib.error.URLError, TimeoutError, OSError) as e:
        return 0, f"{type(e).__name__}: {getattr(e, 'reason', e)}"
    try:
        return status, json.loads(body.decode("utf-8"))
    except (ValueError, UnicodeDecodeError):
        return status, body.decode("utf-8", "replace")[:500]


def multipart(field: str, filename: str, payload: bytes, extra: dict | None = None) -> tuple[bytes, str]:
    boundary = uuid.uuid4().hex
    parts = []
    for k, v in (extra or {}).items():
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode())
    parts.append(
        f'--{boundary}\r\nContent-Disposition: form-data; name="{field}"; filename="{filename}"\r\n'
        f"Content-Type: application/octet-stream\r\n\r\n".encode() + payload + b"\r\n")
    parts.append(f"--{boundary}--\r\n".encode())
    return b"".join(parts), f"multipart/form-data; boundary={boundary}"


# --------------------------------------------------------------------------
# Result collection and gate
# --------------------------------------------------------------------------

class Results:
    def __init__(self) -> None:
        self.findings: list[dict] = []
        self.checks: dict[str, dict] = {}
        self.tools: dict[str, str] = {}

    def add(self, severity: str, area: str, message: str, apk: str | None = None, **extra) -> None:
        # The same finding in several APK variants is reported once, listing every APK.
        for f in self.findings:
            if (f["severity"], f["area"], f["message"]) == (severity, area, message):
                if apk and f["apk"] and apk not in f["apk"].split(", "):
                    f["apk"] += ", " + apk
                return
        self.findings.append({"severity": severity, "area": area, "apk": apk, "message": message, **extra})
        log(f"{severity:7} [{area}] {apk + ': ' if apk else ''}{message}")

    def check(self, name: str, status: str, detail: str = "") -> None:
        """status: pass | fail | warning | skipped. Worst status wins."""
        rank = {"pass": 0, "warning": 1, "skipped": 2, "fail": 3}
        old = self.checks.get(name)
        if old is None or rank[status] > rank[old["status"]]:
            self.checks[name] = {"status": status, "detail": detail}

    def gate(self) -> tuple[str, list[str]]:
        reasons = []
        for name in REQUIRED_CHECKS:
            if name not in self.checks:
                self.check(name, "skipped", "did not run")
        if any(c["status"] == "fail" for c in self.checks.values()) or any(
                f["severity"] == FAIL for f in self.findings):
            reasons += [f"{f['area']}: {f['message']}" for f in self.findings if f["severity"] == FAIL]
            reasons += [f"check '{n}' failed: {c['detail']}" for n, c in self.checks.items()
                        if c["status"] == "fail" and not any(n in r for r in reasons)]
            return "FAIL", reasons
        skipped = [n for n in REQUIRED_CHECKS if self.checks[n]["status"] == "skipped"]
        reasons += [f"required check '{n}' was skipped: {self.checks[n]['detail']}" for n in skipped]
        reasons += [f"check '{n}' needs review: {c['detail']}" for n, c in self.checks.items()
                    if c["status"] == "warning"]
        reasons += [f"{f['area']}: {f['message']}" for f in self.findings if f["severity"] == WARN]
        return ("WARNING", reasons) if reasons else ("PASS", [])


# --------------------------------------------------------------------------
# Android SDK tools
# --------------------------------------------------------------------------

def find_build_tools(explicit: str | None) -> dict[str, str]:
    exe = ".exe" if os.name == "nt" else ""
    bat = ".bat" if os.name == "nt" else ""
    names = {"aapt2": "aapt2" + exe, "zipalign": "zipalign" + exe, "apksigner": "apksigner" + bat}
    candidates: list[Path] = []
    if explicit:
        candidates.append(Path(explicit))
    for env in ("ANDROID_HOME", "ANDROID_SDK_ROOT"):
        root = os.environ.get(env)
        if root and (Path(root) / "build-tools").is_dir():
            dirs = [d for d in (Path(root) / "build-tools").iterdir() if d.is_dir()]

            def vkey(d: Path):
                return [int(x) if x.isdigit() else 0 for x in re.split(r"[.\-]", d.name)]
            candidates += sorted(dirs, key=vkey, reverse=True)
    for d in candidates:
        if all((d / n).exists() for n in names.values()):
            return {k: str(d / v) for k, v in names.items()} | {"dir": str(d)}
    found = {k: shutil.which(v) for k, v in names.items()}
    if all(found.values()):
        return found | {"dir": str(Path(found["aapt2"]).parent)}
    return {}


# --------------------------------------------------------------------------
# Manifest parsing (aapt2 dump xmltree)
# --------------------------------------------------------------------------

def parse_attr_value(raw: str):
    raw = raw.strip()
    m = re.match(r'^"(.*?)"(?: \(Raw: .*\))?$', raw)
    if m:
        return m.group(1)
    if raw in ("true", "false"):
        return raw == "true"
    if re.fullmatch(r"0x[0-9a-fA-F]+", raw):
        return int(raw, 16)
    if re.fullmatch(r"-?\d+", raw):
        return int(raw)
    return raw


def parse_xmltree(text: str) -> dict:
    root = {"tag": "#root", "attrs": {}, "children": []}
    stack = [(-1, root)]
    for line in text.splitlines():
        m = re.match(r"^(\s*)E: (\S+) \(line=\d+\)", line)
        if m:
            depth = len(m.group(1))
            node = {"tag": m.group(2), "attrs": {}, "children": []}
            while stack and stack[-1][0] >= depth:
                stack.pop()
            stack[-1][1]["children"].append(node)
            stack.append((depth, node))
            continue
        m = re.match(r"^\s*A: (.*)$", line)
        if m and "=" in m.group(1):
            head, val = m.group(1).split("=", 1)
            name = re.sub(r"\(0x[0-9a-fA-F]+\)$", "", head).rsplit(":", 1)[-1]
            stack[-1][1]["attrs"][name] = parse_attr_value(val)
    return root


def walk(node: dict):
    yield node
    for c in node["children"]:
        yield from walk(c)


def manifest_summary(tree: dict) -> dict:
    manifest = next((n for n in walk(tree) if n["tag"] == "manifest"), {"attrs": {}, "children": []})
    app = next((n for n in walk(manifest) if n["tag"] == "application"), {"attrs": {}, "children": []})
    uses = sorted({n["attrs"].get("name") for n in walk(manifest)
                   if n["tag"] in ("uses-permission", "uses-permission-sdk-23") and n["attrs"].get("name")})
    declared = {n["attrs"].get("name"): n["attrs"].get("protectionLevel")
                for n in walk(manifest) if n["tag"] == "permission"}
    target = next((n["attrs"].get("targetSdkVersion") for n in walk(manifest) if n["tag"] == "uses-sdk"), None)
    components = []
    for n in walk(app):
        if n["tag"] not in COMPONENT_TAGS:
            continue
        a = n["attrs"]
        filters = [c for c in n["children"] if c["tag"] == "intent-filter"]
        actions = sorted({x["attrs"].get("name") for f in filters for x in walk(f) if x["tag"] == "action"})
        exported = a.get("exported")
        if exported is None:  # pre-Android 12 default: exported iff it has an intent filter
            exported = bool(filters) if n["tag"] != "provider" else (isinstance(target, int) and target < 17)
        meta = {c["attrs"].get("name") for c in n["children"] if c["tag"] == "meta-data"}
        components.append({
            "type": n["tag"], "name": a.get("name"), "exported": bool(exported),
            "permission": a.get("permission"), "actions": actions,
            "enabled": a.get("enabled", True), "meta_data": sorted(m for m in meta if m),
            "foregroundServiceType": a.get("foregroundServiceType"),
        })
    aa = app["attrs"]
    return {
        "uses_permissions": uses,
        "declared_permissions": declared,
        "components": components,
        "application": {
            "debuggable": aa.get("debuggable", False),
            "testOnly": aa.get("testOnly", False),
            # allowBackup defaults to true when absent
            "allowBackup": aa.get("allowBackup", True),
            # usesCleartextTraffic defaults to false for targetSdk >= 28
            "usesCleartextTraffic": aa.get("usesCleartextTraffic",
                                           not (isinstance(target, int) and target >= 28)),
            "networkSecurityConfig": aa.get("networkSecurityConfig"),
            "dataExtractionRules": aa.get("dataExtractionRules"),
            "fullBackupContent": aa.get("fullBackupContent"),
            "extractNativeLibs": aa.get("extractNativeLibs"),
            "name": aa.get("name"),
        },
        "queries": sorted({x["attrs"].get("name") for q in walk(manifest) if q["tag"] == "queries"
                           for x in walk(q) if x["tag"] in ("action", "package") and x["attrs"].get("name")}),
    }


def parse_badging(text: str) -> dict:
    out: dict = {}
    m = re.search(r"package: name='([^']*)' versionCode='([^']*)' versionName='([^']*)'", text)
    if m:
        out["package"], out["versionCode"], out["versionName"] = m.group(1), int(m.group(2) or 0), m.group(3)
    for key, pat in (("minSdk", r"minSdkVersion:'(\d+)'"), ("targetSdk", r"targetSdkVersion:'(\d+)'"),
                     ("compileSdk", r"compileSdkVersion='(\d+)'")):
        m = re.search(pat, text)
        if m:
            out[key] = int(m.group(1))
    m = re.search(r"application-label:'([^']*)'", text)
    out["label"] = m.group(1) if m else None
    m = re.search(r"native-code: (.*)", text)
    out["abis"] = re.findall(r"'([^']+)'", m.group(1)) if m else []
    return out


def variant_of(abis: list[str]) -> str:
    if len(abis) > 1:
        return "universal"
    return {"arm64-v8a": "arm64", "armeabi-v7a": "armv7", "x86_64": "x86_64", "x86": "x86"}.get(
        abis[0] if abis else "", "noarch")


ABI_CODE = {"armeabi-v7a": 1, "arm64-v8a": 2, "x86": 3, "x86_64": 4}


# --------------------------------------------------------------------------
# Per-APK checks
# --------------------------------------------------------------------------

def check_signature(apk: Path, tools: dict, expected_cert: str, res: Results) -> dict:
    rc, out = run([tools["apksigner"], "verify", "--verbose", "--print-certs", str(apk)])
    info = {"verifies": rc == 0 and out.lstrip().startswith("Verifies"), "schemes": {}, "signers": []}
    for m in re.finditer(r"Verified using (v[\d.]+) scheme[^:]*: (true|false)", out):
        info["schemes"][m.group(1)] = m.group(2) == "true"
    certs: dict[str, dict] = {}
    for m in re.finditer(r"^(\S+(?: #\d+)?) Signer(?: #\d+)?: ([^:]+): (.*)$", out, re.M):
        certs.setdefault(m.group(1), {})[m.group(2).strip()] = m.group(3).strip()
    for m in re.finditer(r"^Signer #(\d+) ([^:]+): (.*)$", out, re.M):
        certs.setdefault(f"Signer #{m.group(1)}", {})[m.group(2).strip()] = m.group(3).strip()
    info["signers"] = [{"source": k, **v} for k, v in certs.items()]
    info["warnings"] = [l.strip() for l in out.splitlines() if l.startswith("WARNING")]
    digests = {s.get("certificate SHA-256 digest") for s in info["signers"]} - {None}
    info["cert_sha256"] = sorted(digests)
    info["cert_dn"] = sorted({s.get("certificate DN") for s in info["signers"]} - {None})
    if not info["verifies"]:
        first_line = out.strip().splitlines()[0][:200] if out.strip() else "no output"
        res.add(FAIL, "signature", "apksigner verification FAILED (unsigned, corrupted or modified after "
                f"signing): {first_line}", apk.name)
        res.check("signature", "fail", f"{apk.name} does not verify")
    elif not any(v for k, v in info["schemes"].items() if k in ("v2", "v3", "v3.1")):
        res.add(FAIL, "signature", "no APK Signature Scheme v2/v3 signature (whole-file protection missing)", apk.name)
        res.check("signature", "fail", "v2/v3 missing")
    else:
        res.check("signature", "pass", "apksigner verifies all APKs with v2+ signatures")
    if len(digests) != 1:
        res.add(FAIL, "certificate", f"expected exactly one signing certificate, found {len(digests)}", apk.name)
        res.check("certificate", "fail", "signer count")
    elif expected_cert and expected_cert not in digests:
        dn = ", ".join(info["cert_dn"])
        hint = " (this is a DEBUG certificate)" if "Android Debug" in dn else ""
        res.add(FAIL, "certificate", f"signing certificate {next(iter(digests))[:16]}… ({dn}){hint} does not match "
                "security/release-cert-sha256.txt", apk.name)
        res.check("certificate", "fail", "certificate mismatch")
    elif not expected_cert:
        res.check("certificate", "skipped", "no expected fingerprint configured")
    else:
        res.check("certificate", "pass", "matches the published release certificate")
    for w in info["warnings"]:
        res.add(INFO, "signature", w[:240], apk.name)
    return info


def check_alignment(apk: Path, tools: dict, res: Results) -> dict:
    rc, out = run([tools["zipalign"], "-c", "-P", "16", "4", str(apk)])
    ok = rc == 0
    if not ok:
        rc4, _ = run([tools["zipalign"], "-c", "4", str(apk)])
        if rc4 == 0:
            res.add(WARN, "alignment", "4-byte aligned, but native libraries are not 16 KB page-aligned "
                    "(required for Android 15+ 16 KB-page devices)", apk.name)
            res.check("alignment", "warning", "16 KB page alignment missing")
        else:
            res.add(FAIL, "alignment", "zipalign check failed: APK is not aligned", apk.name)
            res.check("alignment", "fail", "not aligned")
    else:
        res.check("alignment", "pass", "zipalign -c -P 16 4 passed")
    return {"aligned_4": ok or None, "page_aligned_16k": ok}


def check_manifest(apk: Path, man: dict, badging: dict, policy: dict, res: Results) -> list[dict]:
    """Returns the permission audit rows for this APK."""
    allowed = policy.get("permissions", {})
    rows = []
    status = "pass"
    for perm in man["uses_permissions"]:
        prot = KNOWN_PERMISSIONS.get(perm)
        own_sig = perm in man["declared_permissions"] and (man["declared_permissions"][perm] or 0) & 0x2
        if prot is None:
            prot = "signature (own)" if own_sig else ("unknown" if perm.startswith("android.") else "custom")
        entry = allowed.get(perm)
        rows.append({"permission": perm, "declared": True, "protection": prot,
                     "why": entry["why"] if entry else "NOT DOCUMENTED in security/permission-policy.json",
                     "justified": bool(entry)})
        if entry:
            continue
        if prot in HIGH_RISK_PROTECTION or prot == "unknown":
            res.add(FAIL, "manifest", f"unexpected {prot} permission {perm} (not in permission-policy.json)", apk.name)
            status = "fail"
        else:
            res.add(WARN, "manifest", f"unexplained {prot} permission {perm} - review and document it", apk.name)
            status = "warning" if status == "pass" else status
    for perm, prot in KNOWN_PERMISSIONS.items():
        if perm not in man["uses_permissions"]:
            rows.append({"permission": perm, "declared": False, "protection": prot,
                         "why": allowed.get(perm, {}).get("why", "not needed by the app"),
                         "justified": True})

    flags = policy.get("required_application_flags", {})
    app = man["application"]
    for flag in ("debuggable", "testOnly"):
        if app.get(flag):
            res.add(FAIL, "release-config", f"android:{flag}=true in a release APK", apk.name)
            status = "fail"
    for flag, want in flags.items():
        if flag in app and app[flag] != want:
            res.add(FAIL, "release-config", f"android:{flag}={app[flag]} but policy requires {want}", apk.name)
            status = "fail"
    if app.get("networkSecurityConfig"):
        res.add(INFO, "release-config", "custom networkSecurityConfig present - review its trust anchors", apk.name)

    exported_ok = policy.get("exported_components", {})
    for c in man["components"]:
        perm = c.get("permission") or ""
        if "BIND_ACCESSIBILITY_SERVICE" in perm or "android.accessibilityservice" in " ".join(c["meta_data"]):
            if c["name"] not in exported_ok:
                res.add(FAIL, "manifest", f"accessibility service {c['name']}", apk.name)
                status = "fail"
        if "BIND_DEVICE_ADMIN" in perm or "android.app.device_admin" in c["meta_data"]:
            if c["name"] not in exported_ok:
                res.add(FAIL, "manifest", f"device administrator receiver {c['name']}", apk.name)
                status = "fail"
        if c["type"] == "service":
            res.add(INFO, "manifest", f"service {c['name']} (exported={c['exported']}, "
                    f"foregroundServiceType={c['foregroundServiceType']})", apk.name)
        if c["exported"] and c["name"] not in exported_ok:
            sev = WARN if not perm else INFO
            res.add(sev, "manifest", f"exported {c['type']} {c['name']} not in policy "
                    f"(permission={perm or 'none'})", apk.name)
            if sev == WARN and status == "pass":
                status = "warning"
    want_pkg = policy.get("package")
    if want_pkg and badging.get("package") != want_pkg:
        res.add(FAIL, "metadata", f"package {badging.get('package')} != expected {want_pkg}", apk.name)
        res.check("metadata", "fail", "package name mismatch")
    min_target = policy.get("min_target_sdk")
    if min_target and (badging.get("targetSdk") or 0) < min_target:
        res.add(WARN, "metadata", f"targetSdk {badging.get('targetSdk')} is below policy minimum {min_target}", apk.name)
        res.check("metadata", "warning", "old targetSdk")
    res.check("manifest", status, "permissions, components and release flags checked against policy")
    return rows


def scan_embedded(apk: Path, policy: dict, accepted: dict, res: Results) -> dict:
    inv = {"dex": [], "native": [], "other_code": [], "maven": {}, "hosts": {}, "secrets": [], "markers": {}}
    expected_libs = set(policy.get("expected_native_libs", []))
    acc_hosts = accepted.get("hosts", {})
    acc_secrets = accepted.get("secrets", {})
    acc_markers = accepted.get("code_markers", {})
    status = "pass"
    with zipfile.ZipFile(apk) as z:
        for zi in z.infolist():
            n = zi.filename
            low = n.lower()
            is_dex = re.fullmatch(r"classes\d*\.dex", n) is not None
            is_so = low.endswith(".so")
            if low.endswith(".version") and n.startswith("META-INF/"):
                key = n[len("META-INF/"):-len(".version")]
                ver = z.read(zi).decode("utf-8", "replace").strip()
                inv["maven"][key] = ver
                continue
            if is_dex:
                data = z.read(zi)
                inv["dex"].append({"name": n, "size": zi.file_size, "sha256": hashlib.sha256(data).hexdigest()})
            elif is_so:
                data = z.read(zi)
                parts = n.split("/")
                abi = parts[1] if len(parts) == 3 and parts[0] == "lib" else "?"
                lib = parts[-1]
                inv["native"].append({"name": n, "abi": abi, "lib": lib, "size": zi.file_size,
                                      "sha256": hashlib.sha256(data).hexdigest()})
                if not n.startswith("lib/"):
                    res.add(WARN, "embedded", f"native library outside lib/: {n}", apk.name)
                    status = "warning" if status == "pass" else status
                elif expected_libs and lib not in expected_libs:
                    res.add(WARN, "embedded", f"new native library {lib} - review and add to expected_native_libs",
                            apk.name)
                    status = "warning" if status == "pass" else status
            elif low.endswith((".dex", ".jar", ".apk", ".odex", ".vdex", ".zip")) or (
                    n.startswith("assets/") and low.endswith((".bin", ".dat")) and zi.file_size > 4096):
                inv["other_code"].append({"name": n, "size": zi.file_size})
                if not n.startswith("assets/flutter_assets/") or low.endswith((".dex", ".jar", ".apk")):
                    res.add(WARN, "embedded", f"embedded code/archive that could be loaded dynamically: {n}", apk.name)
                    status = "warning" if status == "pass" else status
                continue
            elif n.startswith(("assets/", "res/raw/")) and zi.file_size < 8 << 20:
                data = z.read(zi)
            else:
                continue
            scan_bytes(n, data, inv, apk.name)

    for host, where in sorted(inv["hosts"].items()):
        if host_accepted(host, acc_hosts):
            continue
        res.add(WARN, "endpoints", f"embedded host {host} not reviewed (found in {', '.join(sorted(where))}) - "
                "add to accepted-findings.json hosts with a reason", apk.name)
        status = "warning" if status == "pass" else status
    for s in inv["secrets"]:
        if s["match_sha256"] in acc_secrets:
            s["accepted"] = acc_secrets[s["match_sha256"]]
            continue
        res.add(FAIL, "secrets", f"possible {s['kind']} in {s['file']}: {s['masked']} "
                f"(sha256 {s['match_sha256'][:12]}…)", apk.name)
        status = "fail"
    for marker, files in sorted(inv["markers"].items()):
        if marker in acc_markers:
            continue
        res.add(WARN, "code-markers", f"{marker} ({CODE_MARKERS[marker]}) in {', '.join(sorted(files))} - review",
                apk.name)
        status = "warning" if status == "pass" else status
    inv["hosts"] = {h: sorted(w) for h, w in inv["hosts"].items()}
    inv["markers"] = {m: sorted(w) for m, w in inv["markers"].items()}
    res.check("embedded_content", status, "DEX/.so/assets scanned for endpoints, secrets and code markers")
    return inv


def host_accepted(host: str, acc: dict) -> bool:
    if host in acc:
        return True
    return any(k.startswith("*.") and (host == k[2:] or host.endswith(k[1:])) for k in acc)


def scan_bytes(name: str, data: bytes, inv: dict, apk_name: str) -> None:
    # Report lib/<abi>/libx.so as libx.so so findings are identical across variants.
    name = re.sub(r"^lib/[^/]+/", "", name)
    for m in URL_RE.finditer(data):
        url = m.group(0).decode("ascii", "replace").rstrip(".,;:'\")]}")
        try:
            host = (urllib.parse.urlsplit(url).hostname or "").lower()
        except ValueError:
            continue
        if not host:
            continue
        try:
            ipaddress.ip_address(host)
        except ValueError:
            if not HOST_RE.match(host):
                continue
        inv["hosts"].setdefault(host, set()).add(name)
    for kind, pat in SECRET_PATTERNS.items():
        for m in re.finditer(pat, data):
            val = m.group(0)
            digest = hashlib.sha256(val).hexdigest()
            if any(s["match_sha256"] == digest for s in inv["secrets"]):
                continue
            txt = val.decode("ascii", "replace")
            inv["secrets"].append({"kind": kind, "file": name, "match_sha256": digest,
                                   "masked": f"{txt[:6]}…({len(txt)} chars)"})
    for marker in CODE_MARKERS:
        if marker.encode() in data:
            inv["markers"].setdefault(marker, set()).add(name)


# --------------------------------------------------------------------------
# Dependencies (OSV.dev)
# --------------------------------------------------------------------------

def parse_pubspec_lock(path: Path) -> list[dict]:
    pkgs, cur = [], None
    in_packages = False
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("packages:"):
            in_packages = True
            continue
        if in_packages and line and not line.startswith(" "):
            in_packages = False
        if not in_packages:
            continue
        m = re.match(r"^  ([A-Za-z0-9_]+):\s*$", line)
        if m:
            cur = {"name": m.group(1), "ecosystem": "Pub"}
            pkgs.append(cur)
            continue
        m = re.match(r'^    (dependency|source|version): "?([^"]*)"?\s*$', line)
        if m and cur is not None:
            cur[m.group(1)] = m.group(2)
    return pkgs


def maven_coords(key: str) -> str | None:
    if key in MAVEN_SPECIAL:
        return MAVEN_SPECIAL[key]
    if "_" in key and "." in key.split("_")[0]:
        group, artifact = key.rsplit("_", 1)
        return f"{group}:{artifact}"
    return None


def cvss3_score(vector: str) -> float | None:
    try:
        m = dict(p.split(":", 1) for p in vector.split("/")[1:])
        scope_changed = m["S"] == "C"
        av = {"N": .85, "A": .62, "L": .55, "P": .2}[m["AV"]]
        ac = {"L": .77, "H": .44}[m["AC"]]
        pr = {"N": .85, "L": .68 if scope_changed else .62, "H": .5 if scope_changed else .27}[m["PR"]]
        ui = {"N": .85, "R": .62}[m["UI"]]
        cia = [{"H": .56, "L": .22, "N": 0}[m[k]] for k in ("C", "I", "A")]
    except (KeyError, ValueError):
        return None
    iss = 1 - (1 - cia[0]) * (1 - cia[1]) * (1 - cia[2])
    impact = 7.52 * (iss - 0.029) - 3.25 * (iss - 0.02) ** 15 if scope_changed else 6.42 * iss
    expl = 8.22 * av * ac * pr * ui
    if impact <= 0:
        return 0.0
    base = min(1.08 * (impact + expl), 10) if scope_changed else min(impact + expl, 10)
    return math.ceil(base * 10 - 1e-9) / 10


def vuln_severity(v: dict) -> str:
    ds = (v.get("database_specific") or {}).get("severity")
    if isinstance(ds, str) and ds:
        return {"MODERATE": "MEDIUM"}.get(ds.upper(), ds.upper())
    for s in v.get("severity") or []:
        if s.get("type") == "CVSS_V3":
            score = cvss3_score(s.get("score", ""))
            if score is not None:
                return ("CRITICAL" if score >= 9 else "HIGH" if score >= 7 else
                        "MEDIUM" if score >= 4 else "LOW" if score > 0 else "NONE")
    return "UNKNOWN"


def check_dependencies(maven: dict, accepted: dict, offline: bool, res: Results) -> dict:
    pub = parse_pubspec_lock(PUBSPEC_LOCK) if PUBSPEC_LOCK.exists() else []
    queries, inventory = [], []
    for p in pub:
        inventory.append({"ecosystem": "Pub", "name": p["name"], "version": p.get("version"),
                          "scope": p.get("dependency"), "source": p.get("source")})
        if p.get("source") == "hosted" and p.get("version"):
            queries.append(("Pub", p["name"], p["version"]))
    for key, ver in sorted(maven.items()):
        coords = maven_coords(key)
        inventory.append({"ecosystem": "Maven", "name": coords or key, "version": ver, "scope": "embedded in APK",
                          "source": "META-INF/*.version"})
        if coords and re.fullmatch(r"[\w.\-]+", ver):
            queries.append(("Maven", coords, ver))
    out = {"inventory": inventory, "vulnerabilities": [], "queried": len(queries), "source": "OSV.dev API"}
    if not pub:
        res.add(WARN, "dependencies", "pubspec.lock not found - Dart dependencies not checked")
    if offline:
        res.check("dependencies", "skipped", "offline mode: OSV.dev not queried")
        return out
    found: dict[str, set] = {}
    for i in range(0, len(queries), 500):
        chunk = queries[i:i + 500]
        body = json.dumps({"queries": [{"package": {"ecosystem": e, "name": n}, "version": v}
                                       for e, n, v in chunk]}).encode()
        status, data = http("POST", "https://api.osv.dev/v1/querybatch",
                            {"Content-Type": "application/json"}, body)
        if status != 200 or not isinstance(data, dict):
            res.add(WARN, "dependencies", f"OSV.dev unreachable ({status}: {str(data)[:120]})")
            res.check("dependencies", "skipped", "OSV.dev could not be reached")
            return out
        for (e, n, v), r in zip(chunk, data.get("results", [])):
            for vul in r.get("vulns") or []:
                found.setdefault(vul["id"], set()).add(f"{e}:{n}@{v}")
    acc = accepted.get("vulnerabilities", {})
    status_word = "pass"
    dev_only = {p["name"] for p in pub if p.get("dependency") == "direct dev"}
    for vid, pkgs in sorted(found.items()):
        code, v = http("GET", f"https://api.osv.dev/v1/vulns/{urllib.parse.quote(vid)}")
        v = v if isinstance(v, dict) else {}
        sev = vuln_severity(v)
        entry = {"id": vid, "aliases": v.get("aliases", []), "summary": v.get("summary", ""),
                 "severity": sev, "packages": sorted(pkgs), "accepted": acc.get(vid)}
        out["vulnerabilities"].append(entry)
        if entry["accepted"]:
            continue
        shipped = any(p.split(":", 1)[1].split("@")[0] not in dev_only for p in pkgs)
        if not shipped:
            res.add(INFO, "dependencies", f"{vid} ({sev}) in dev-only package {', '.join(pkgs)}")
        elif sev in ("CRITICAL", "HIGH"):
            res.add(FAIL, "dependencies", f"{vid} ({sev}) in {', '.join(pkgs)}: {entry['summary'][:120]}")
            status_word = "fail"
        else:
            res.add(WARN, "dependencies", f"{vid} ({sev}) in {', '.join(pkgs)}: {entry['summary'][:120]}")
            status_word = "warning" if status_word == "pass" else status_word
    res.check("dependencies", status_word, f"{len(queries)} package versions checked against OSV.dev")
    return out


# --------------------------------------------------------------------------
# Malware scanners
# --------------------------------------------------------------------------

def docker_ok() -> bool:
    return shutil.which("docker") is not None and run(["docker", "info", "--format", "{{.ServerVersion}}"], 30)[0] == 0


def scan_clamav(apks: list[Path], res: Results, use_docker: str) -> dict:
    out = {"scanner": "ClamAV", "date": now_utc(), "results": {}}
    native = shutil.which("clamscan")
    if native:
        rc, ver = run([native, "--version"], 60)
        cmd_prefix = [native]
        paths = [str(a) for a in apks]
    elif use_docker != "never" and docker_ok():
        image = "clamav/clamav:stable"
        log("ClamAV not installed; using Docker image " + image + " (first pull ~300 MB)")
        mount = str(apks[0].parent.resolve())
        cmd_prefix = ["docker", "run", "--rm", "-v", f"{mount}:/scan:ro", image, "clamscan"]
        paths = [f"/scan/{a.name}" for a in apks]
        rc, ver = run(["docker", "run", "--rm", image, "clamscan", "--version"], 900)
    else:
        out["status"] = "unavailable"
        res.check("malware_clamav", "skipped", "clamscan not installed and Docker not running")
        res.add(WARN, "malware", "ClamAV scan did not run (install ClamAV or start Docker)")
        return out
    # Docker may print pull progress around the version line; keep only "ClamAV x.y.z/db/date".
    out["version"] = next((l.strip() for l in ver.splitlines() if l.strip().startswith("ClamAV ")), "unknown")
    res.tools["ClamAV"] = out["version"]
    rc, text = run(cmd_prefix + ["--stdout", "--no-summary", "--scan-archive=yes", "--alert-broken=no"] + paths, 1800)
    status = "pass"
    for a, p in zip(apks, paths):
        line = next((l for l in text.splitlines() if l.startswith(p + ":")), "")
        verdict = line[len(p) + 1:].strip() if line else "NO RESULT"
        out["results"][a.name] = verdict
        if verdict.endswith("FOUND"):
            res.add(FAIL, "malware", f"ClamAV detection: {verdict}", a.name, scanner="ClamAV")
            status = "fail"
        elif verdict != "OK":
            res.add(WARN, "malware", f"ClamAV returned no clean result: {verdict} (exit {rc})", a.name)
            status = "skipped" if status == "pass" else status
    res.check("malware_clamav", status, out["version"])
    return out


def scan_defender(apks: list[Path], res: Results) -> dict | None:
    if os.name != "nt":
        return None
    exe = Path(os.environ.get("ProgramFiles", r"C:\Program Files")) / "Windows Defender" / "MpCmdRun.exe"
    if not exe.exists():
        return {"scanner": "Microsoft Defender", "status": "unavailable"}
    out = {"scanner": "Microsoft Defender", "date": now_utc(), "results": {}}
    rc, ver = run(["powershell", "-NoProfile", "-Command",
                   "Get-MpComputerStatus | Select-Object AMProductVersion,AntivirusSignatureVersion,"
                   "@{n='AntivirusSignatureLastUpdated';e={$_.AntivirusSignatureLastUpdated.ToString('yyyy-MM-dd HH:mm')}}"
                   " | ConvertTo-Json"], 60)
    try:
        info = json.loads(ver)
        out["version"] = (f"engine {info.get('AMProductVersion')}, signatures {info.get('AntivirusSignatureVersion')}"
                          f" ({info.get('AntivirusSignatureLastUpdated')})")
    except ValueError:
        out["version"] = "unknown"
    res.tools["Microsoft Defender"] = out["version"]
    for a in apks:
        rc, text = run([str(exe), "-Scan", "-ScanType", "3", "-File", str(a.resolve()), "-DisableRemediation"], 900)
        if rc == 0:
            out["results"][a.name] = "OK"
        elif rc == 2:
            threats = re.findall(r"Threat\s*:\s*(.+)", text)
            out["results"][a.name] = "FOUND: " + ", ".join(threats or ["threat"])
            res.add(FAIL, "malware", f"Defender detection: {out['results'][a.name]}", a.name, scanner="Defender")
        else:
            out["results"][a.name] = f"error (exit {rc})"
            res.add(WARN, "malware", f"Defender scan error (exit {rc}): {text.strip()[-160:]}", a.name)
    return out


def scan_virustotal(apks: list[Path], hashes: dict, upload: bool, res: Results) -> dict:
    key = os.environ.get("VT_API_KEY", "").strip()
    out = {"scanner": "VirusTotal", "date": now_utc(), "results": {}}
    if not key:
        out["status"] = "not configured (set VT_API_KEY to enable a hash lookup)"
        return out
    if upload:
        log("WARNING: --vt-upload sends the APK binaries to VirusTotal. Uploaded files are shared with "
            "VirusTotal's security partners and can be downloaded by premium users.")
    hdr = {"x-apikey": key}
    worst = "pass"
    for i, a in enumerate(apks):
        if i:
            time.sleep(16)  # public API: 4 requests/minute
        sha = hashes[a.name]
        status, data = http("GET", f"https://www.virustotal.com/api/v3/files/{sha}", hdr)
        if status == 404 and upload:
            data = vt_upload(a, hdr)
            status = 200 if isinstance(data, dict) and data.get("data") else 0
        if status == 404:
            out["results"][a.name] = {"known": False, "note": "hash not known to VirusTotal; not uploaded"}
            res.add(INFO, "malware", "VirusTotal does not know this hash yet (upload not enabled)", a.name)
            continue
        if status != 200 or not isinstance(data, dict):
            out["results"][a.name] = {"error": f"HTTP {status}"}
            res.add(WARN, "malware", f"VirusTotal lookup failed (HTTP {status})", a.name)
            worst = "warning"
            continue
        attrs = data.get("data", {}).get("attributes", {})
        stats = attrs.get("last_analysis_stats") or attrs.get("stats") or {}
        hits = {eng: r.get("result") for eng, r in (attrs.get("last_analysis_results") or
                                                     attrs.get("results") or {}).items()
                if r.get("category") in ("malicious", "suspicious")}
        when = attrs.get("last_analysis_date") or attrs.get("date")
        out["results"][a.name] = {
            "known": True, "stats": stats, "detections": hits,
            "analysis_date": dt.datetime.fromtimestamp(when, dt.timezone.utc).isoformat() if when else None,
            "link": f"https://www.virustotal.com/gui/file/{sha}"}
        mal, sus = int(stats.get("malicious", 0)), int(stats.get("suspicious", 0))
        if mal >= 3:
            res.add(FAIL, "malware", f"VirusTotal: {mal} engines flag this APK as malicious: {hits}", a.name,
                    scanner="VirusTotal")
            worst = "fail"
        elif mal or sus:
            res.add(WARN, "malware", f"VirusTotal: {mal} malicious / {sus} suspicious ({hits}) - "
                    "often false positives on Flutter apps; review engine names", a.name)
            worst = "warning" if worst == "pass" else worst
    out["status"] = worst
    return out


def vt_upload(apk: Path, hdr: dict) -> dict | None:
    data = apk.read_bytes()
    url = "https://www.virustotal.com/api/v3/files"
    if len(data) > 32 * 1024 * 1024:
        st, j = http("GET", "https://www.virustotal.com/api/v3/files/upload_url", hdr)
        if st != 200 or not isinstance(j, dict):
            return None
        url = j["data"]
    body, ctype = multipart("file", apk.name, data)
    st, j = http("POST", url, hdr | {"Content-Type": ctype}, body, timeout=600)
    if st != 200 or not isinstance(j, dict):
        return None
    analysis_id = j.get("data", {}).get("id")
    for _ in range(40):  # up to ~10 minutes
        time.sleep(16)
        st, a = http("GET", f"https://www.virustotal.com/api/v3/analyses/{analysis_id}", hdr)
        if st == 200 and isinstance(a, dict) and a.get("data", {}).get("attributes", {}).get("status") == "completed":
            return a
    return None


def scan_mobsf(apks: list[Path], url: str, accepted: dict, allow_remote: bool, res: Results) -> dict:
    out = {"scanner": "MobSF", "date": now_utc(), "url": url, "results": {}}
    key = os.environ.get("MOBSF_API_KEY", "").strip()
    host = urllib.parse.urlsplit(url).hostname or ""
    try:
        local = host == "localhost" or ipaddress.ip_address(host).is_private or ipaddress.ip_address(host).is_loopback
    except ValueError:
        local = False
    if not local and not allow_remote:
        res.add(WARN, "static-analysis", f"MobSF URL {url} is not local; refusing to upload APKs "
                "(pass --mobsf-allow-remote to override)")
        out["status"] = "refused (non-local)"
        return out
    if not key:
        res.add(WARN, "static-analysis", "MOBSF_API_KEY not set; MobSF skipped")
        out["status"] = "no API key"
        return out
    hdr = {"Authorization": key, "X-Mobsf-Api-Key": key}
    acc = accepted.get("mobsf", {})
    for a in apks:
        body, ctype = multipart("file", a.name, a.read_bytes())
        st, up = http("POST", url.rstrip("/") + "/api/v1/upload", hdr | {"Content-Type": ctype}, body, 600)
        if st != 200 or not isinstance(up, dict):
            res.add(WARN, "static-analysis", f"MobSF upload failed (HTTP {st}: {str(up)[:100]})", a.name)
            continue
        form = urllib.parse.urlencode({"hash": up["hash"]}).encode()
        fhdr = hdr | {"Content-Type": "application/x-www-form-urlencoded"}
        st, _ = http("POST", url.rstrip("/") + "/api/v1/scan", fhdr, form, 1800)
        st2, card = http("POST", url.rstrip("/") + "/api/v1/scorecard", fhdr, form, 300)
        if st != 200 or st2 != 200 or not isinstance(card, dict):
            res.add(WARN, "static-analysis", f"MobSF scan/scorecard failed (HTTP {st}/{st2})", a.name)
            continue
        if "version" in card:
            res.tools["MobSF"] = str(card.get("version"))
        r = {"security_score": card.get("security_score"), "high": [], "warning": [], "accepted": []}
        for level in ("high", "warning"):
            for item in card.get(level) or []:
                title = item.get("title") if isinstance(item, dict) else str(item)
                if title in acc:
                    r["accepted"].append({"title": title, "why": acc[title]})
                    continue
                r[level].append(title)
                res.add(WARN if level == "high" else INFO, "static-analysis",
                        f"MobSF {level}: {title}", a.name, scanner="MobSF")
        out["results"][a.name] = r
    return out


# --------------------------------------------------------------------------
# Reports
# --------------------------------------------------------------------------

def md_table(headers: list[str], rows: list[list]) -> str:
    def cell(x):
        return str(x).replace("|", "\\|").replace("\n", " ")
    lines = ["| " + " | ".join(headers) + " |", "|" + "---|" * len(headers)]
    lines += ["| " + " | ".join(cell(c) for c in r) + " |" for r in rows]
    return "\n".join(lines)


def fmt_size(n: int) -> str:
    return f"{n:,} bytes ({n / 1048576:.1f} MB)"


def write_reports(out: Path, data: dict) -> None:
    apks = data["apks"]
    first = next(iter(apks.values()), {})
    b = first.get("badging", {})
    gate, reasons = data["gate"], data["gate_reasons"]
    icon = {"PASS": "✅", "WARNING": "⚠️", "FAIL": "❌"}[gate]
    findings = data["findings"]

    (out / "SHA256SUMS.txt").write_text(
        "".join(f"{a['sha256']} *{name}\n" for name, a in sorted(apks.items())), encoding="utf-8", newline="\n")

    # --- signing certificate report
    sig_rows = []
    for name, a in sorted(apks.items()):
        s = a["signature"]
        for signer in s["signers"]:
            sig_rows.append([name, signer.get("certificate DN"), signer.get("certificate SHA-256 digest"),
                             signer.get("key algorithm"), signer.get("key size (bits)")])
    cert_md = [f"# Signing certificate report\n\nGenerated {data['generated']}\n",
               f"Expected (security/release-cert-sha256.txt): `{data['expected_cert'] or 'not configured'}`\n",
               md_table(["APK", "Certificate DN", "Certificate SHA-256", "Key", "Bits"], sig_rows),
               "\nThe certificate is public. Users can compare it with "
               "`apksigner verify --print-certs <apk>` or the app info screen of tools such as App Manager.\n"]
    (out / "SIGNING_CERTIFICATE.md").write_text("\n".join(cert_md), encoding="utf-8")

    # --- integrity report
    integ = [f"# APK integrity report\n\nGenerated {data['generated']} by verify_apk.py {SCRIPT_VERSION}\n"]
    rows = []
    for name, a in sorted(apks.items()):
        bd, s = a["badging"], a["signature"]
        schemes = ", ".join(k for k, v in s["schemes"].items() if v) or "none"
        rows.append([name, a["variant"], fmt_size(a["size"]), f"`{a['sha256']}`",
                     "✅" if s["verifies"] else "❌", schemes,
                     "✅" if a["alignment"]["page_aligned_16k"] else "❌",
                     bd.get("versionName"), bd.get("versionCode"), bd.get("targetSdk"), bd.get("minSdk")])
    integ.append(md_table(["APK", "Variant", "Size", "SHA-256", "Signature", "Schemes", "Aligned (4 B + 16 KB)",
                           "versionName", "versionCode", "targetSdk", "minSdk"], rows))
    if data.get("size_changes"):
        integ.append("\n## Size compared with previous release\n")
        integ.append(md_table(["Variant", "Previous", "Now", "Change"],
                              [[v, fmt_size(p), fmt_size(n), f"{c:+.1f}%"] for v, p, n, c in data["size_changes"]]))
    integ.append("\n## Checks\n")
    integ.append(md_table(["Check", "Status", "Detail"],
                          [[k, v["status"], v["detail"]] for k, v in data["checks"].items()
                           if k in ("checksums", "signature", "certificate", "alignment", "metadata")]))
    integ.append("\nAPK Signature Scheme v2/v3 covers every byte of the APK, so a successful `apksigner verify` "
                 "also proves the file was not modified after signing.\n")
    (out / "APK_INTEGRITY_REPORT.md").write_text("\n".join(integ), encoding="utf-8")

    # --- dependency inventory
    deps = data["dependencies"]
    dep_md = [f"# Dependency inventory\n\nGenerated {data['generated']}. Vulnerabilities from {deps.get('source')} "
              f"({deps.get('queried', 0)} package versions queried).\n", "## Known vulnerabilities\n"]
    if deps["vulnerabilities"]:
        dep_md.append(md_table(["ID", "Severity", "Packages", "Summary", "Accepted"],
                               [[v["id"], v["severity"], ", ".join(v["packages"]), v["summary"][:140],
                                 v["accepted"] or ""] for v in deps["vulnerabilities"]]))
    else:
        dep_md.append("None found." if data["checks"].get("dependencies", {}).get("status") == "pass"
                      else "Not checked (see the security report).")
    dep_md.append("\n## Dart / Flutter packages (pubspec.lock)\n")
    dep_md.append(md_table(["Package", "Version", "Scope", "Source"],
                           [[d["name"], d["version"], d["scope"], d["source"]]
                            for d in deps["inventory"] if d["ecosystem"] == "Pub"]))
    dep_md.append("\n## Android libraries embedded in the APK (META-INF/*.version)\n")
    dep_md.append(md_table(["Library", "Version"], [[d["name"], d["version"]] for d in deps["inventory"]
                                                    if d["ecosystem"] == "Maven"]))
    emb = first.get("embedded", {})
    dep_md.append("\n## Native libraries\n")
    dep_md.append(md_table(["APK", "ABI", "Library", "Size", "SHA-256"],
                           [[n, x["abi"], x["lib"], f"{x['size']:,}", f"`{x['sha256']}`"]
                            for n, a in sorted(apks.items()) for x in a["embedded"]["native"]]))
    dep_md.append("\n## DEX files\n")
    dep_md.append(md_table(["APK", "File", "Size", "SHA-256"],
                           [[n, x["name"], f"{x['size']:,}", f"`{x['sha256']}`"]
                            for n, a in sorted(apks.items()) for x in a["embedded"]["dex"]]))
    dep_md.append("\nThe Flutter engine (`libflutter.so`) and Dart runtime have no OSV ecosystem; "
                  "keep Flutter on a current stable release.\n")
    (out / "DEPENDENCY_INVENTORY.md").write_text("\n".join(dep_md), encoding="utf-8")

    # --- consolidated report
    r = [f"# APK security report: {b.get('label', '?')} {b.get('versionName', '?')}\n",
         f"**Result: {icon} {gate}**\n",
         f"- Generated: {data['generated']} (verify_apk.py {SCRIPT_VERSION}, {data['host']})",
         f"- Release tag: {data.get('tag') or 'not given'}",
         f"- Package: `{b.get('package')}`, versionName {b.get('versionName')}, targetSdk {b.get('targetSdk')}, "
         f"minSdk {b.get('minSdk')}",
         f"- Signing certificate SHA-256: `{', '.join(first.get('signature', {}).get('cert_sha256', []))}`",
         f"- Expected certificate: `{data['expected_cert'] or 'not configured'}`\n"]
    if reasons:
        r.append("### Why not PASS\n")
        r += [f"- {x}" for x in reasons]
        r.append("")
    r.append("## 1. APK files\n")
    r.append(md_table(["APK", "Variant", "Size", "SHA-256", "versionCode", "Signature"],
                      [[n, a["variant"], fmt_size(a["size"]), f"`{a['sha256']}`", a["badging"].get("versionCode"),
                        "verified" if a["signature"]["verifies"] else "FAILED"] for n, a in sorted(apks.items())]))
    r.append("\n## 2. Checks\n")
    r.append(md_table(["Check", "Required", "Status", "Detail"],
                      [[k, "yes" if k in REQUIRED_CHECKS else "no", v["status"], v["detail"]]
                       for k, v in data["checks"].items()]))
    r.append("\n## 3. Manifest permission audit\n")
    rows = first.get("permission_audit", [])
    r.append(md_table(["Permission", "Declared", "Protection", "Why it is needed", "Justified"],
                      [[p["permission"].replace("android.permission.", ""), "yes" if p["declared"] else "no",
                        p["protection"], p["why"] if p["declared"] else "",
                        ("yes" if p["justified"] else "**NO**") if p["declared"] else "n/a"]
                       for p in sorted(rows, key=lambda p: (not p["declared"], p["permission"]))]))
    man = first.get("manifest", {})
    app = man.get("application", {})
    r.append("\n**Release configuration:** " + ", ".join(
        f"{k}={app.get(k)}" for k in ("debuggable", "testOnly", "allowBackup", "usesCleartextTraffic",
                                      "networkSecurityConfig")))
    r.append("\n**Components:**\n")
    r.append(md_table(["Type", "Name", "Exported", "Protected by"],
                      [[c["type"], c["name"], c["exported"], c["permission"] or ""]
                       for c in man.get("components", [])]))
    r.append(f"\n**Package visibility queries:** {', '.join(man.get('queries', [])) or 'none'}\n")
    r.append("## 4. Embedded code and endpoints\n")
    hosts = emb.get("hosts", {})
    acc_hosts = data["accepted"].get("hosts", {})
    r.append(md_table(["Host", "Found in", "Review note"],
                      [[h, ", ".join(w), acc_hosts.get(h) or next(
                          (v for k, v in acc_hosts.items() if k.startswith("*.") and h.endswith(k[1:])),
                          "**not reviewed**")] for h, w in sorted(hosts.items())]) if hosts else "No URLs found.")
    r.append("\n**Code markers:**\n")
    acc_m = data["accepted"].get("code_markers", {})
    markers = emb.get("markers", {})
    r.append(md_table(["Marker", "Meaning", "Found in", "Review note"],
                      [[m, CODE_MARKERS[m], ", ".join(w), acc_m.get(m, "**not reviewed**")]
                       for m, w in sorted(markers.items())]) if markers else "None.")
    secrets = [s for a in apks.values() for s in a["embedded"]["secrets"]]
    r.append("\n**Possible hardcoded secrets:** " + ("none found." if not secrets else ""))
    if secrets:
        r.append(md_table(["Kind", "File", "Masked", "Status"],
                          [[s["kind"], s["file"], s["masked"], s.get("accepted") or "**FAIL - review**"]
                           for s in secrets]))
    r.append("\n## 5. Dependency vulnerabilities\n")
    vulns = deps["vulnerabilities"]
    r.append(md_table(["ID", "Severity", "Packages", "Summary"],
                      [[v["id"], v["severity"], ", ".join(v["packages"]), v["summary"][:120]] for v in vulns])
             if vulns else f"No known vulnerabilities ({data['checks'].get('dependencies', {}).get('detail')}).")
    r.append("\nFull inventory: DEPENDENCY_INVENTORY.md\n")
    r.append("## 6. Malware scanning\n")
    mrows = []
    for sc in data["malware"]:
        if not sc:
            continue
        res_map = sc.get("results") or {}
        if not res_map:
            mrows.append([sc["scanner"], sc.get("version", ""), sc.get("date", ""), "-", sc.get("status", "")])
        for apk_name, v in sorted(res_map.items()):
            if isinstance(v, dict):
                v = (f"{v['stats'].get('malicious', 0)} malicious / {v['stats'].get('suspicious', 0)} suspicious of "
                     f"{sum(v['stats'].values())} engines ({v.get('analysis_date', '')[:10]})"
                     if v.get("known") else v.get("note") or v.get("error"))
            mrows.append([sc["scanner"], sc.get("version", ""), sc.get("date", ""), apk_name, v])
    mrows.append(["Google Play Protect", "-", "-", "-", "not applicable: the app is not distributed via Google Play"])
    r.append(md_table(["Scanner", "Version", "Date", "APK", "Result"], mrows))
    r.append("\nA clean antivirus result does not prove an APK is malware-free; it means none of these scanners "
             "recognised a known threat.\n")
    r.append("## 7. Static analysis (MobSF)\n")
    mob = data.get("mobsf")
    if mob and mob.get("results"):
        r.append(md_table(["APK", "Security score", "High", "Warning", "Accepted"],
                          [[n, v["security_score"], "; ".join(v["high"]) or "-", len(v["warning"]),
                            len(v["accepted"])] for n, v in mob["results"].items()]))
    else:
        r.append(f"Not run ({(mob or {}).get('status', 'no --mobsf-url given')}). Optional; see "
                 "docs/SECURITY_VERIFICATION.md.")
    r.append("\n## 8. Dynamic analysis\n")
    r.append(data.get("dynamic_notes") or "Not performed by this script. Complete the manual on-device checks in "
             "docs/RELEASE_CHECKLIST.md before announcing the release.")
    r.append("\n## 9. All findings\n")
    order = {FAIL: 0, WARN: 1, INFO: 2}
    r.append(md_table(["Severity", "Area", "APK", "Finding"],
                      [[f["severity"], f["area"], f["apk"] or "all", f["message"]]
                       for f in sorted(findings, key=lambda f: order[f["severity"]])]) if findings else "None.")
    r.append("\n## 10. Tools\n")
    r.append(md_table(["Tool", "Version"], [[k, v] for k, v in sorted(data["tools"].items())]))
    r.append("\n## 11. Outstanding risks and manual checks\n")
    r.append("- On-device checks (microphone only after a tap, no unexpected network traffic, cloud speech off by "
             "default, pairing over TLS): **manual**, see docs/RELEASE_CHECKLIST.md.\n"
             "- Reproducibility: APKs are built and signed on the maintainer's PC; CI verifies but does not rebuild "
             "them, so the APK is not proven to come from this exact source commit.\n"
             "- The Flutter engine and Dart runtime are not covered by OSV; keep Flutter updated.\n"
             "- Pairing trusts on first use; see docs/security.md limitations.\n")
    (out / "APK_SECURITY_REPORT.md").write_text("\n".join(r), encoding="utf-8")

    (out / "security-results.json").write_text(json.dumps(data, indent=2, default=list), encoding="utf-8")


# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------

def load_baseline(arg: str | None, res: Results) -> dict:
    if not arg:
        return {}
    p = Path(arg)
    if p.is_file():
        try:
            return {k: int(v) for k, v in json.loads(p.read_text(encoding="utf-8")).items()}
        except (ValueError, AttributeError):
            res.add(WARN, "size", f"could not read baseline {p}")
            return {}
    if p.is_dir():
        out = {}
        for a in p.glob("*.apk"):
            m = re.search(r"-(universal|arm64|armv7|x86_64)\.apk$", a.name)
            if m:
                out[m.group(1)] = a.stat().st_size
        return out
    res.add(WARN, "size", f"baseline {p} not found")
    return {}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--apks", required=True, help="folder containing the release APKs")
    ap.add_argument("--out", default="security-out", help="report folder (default: security-out)")
    ap.add_argument("--tag", help="release tag; must equal v<versionName>")
    ap.add_argument("--expect-variants", default="universal,arm64,armv7")
    ap.add_argument("--baseline", help="previous release: folder of APKs or JSON {variant: size}")
    ap.add_argument("--size-threshold", type=float, default=25.0, help="percent change that triggers a warning")
    ap.add_argument("--expected-sums", help="SHA256SUMS.txt to compare against (e.g. the one built locally)")
    ap.add_argument("--build-tools", help="Android SDK build-tools folder (default: newest under ANDROID_HOME)")
    ap.add_argument("--offline", action="store_true", help="no network: skip OSV.dev and VirusTotal")
    ap.add_argument("--clamav-docker", choices=["auto", "never"], default="auto")
    ap.add_argument("--vt-upload", action="store_true",
                    help="upload APKs unknown to VirusTotal (discloses the binary to VirusTotal and its partners)")
    ap.add_argument("--mobsf-url", help="local MobSF server, e.g. http://127.0.0.1:8000 (needs MOBSF_API_KEY)")
    ap.add_argument("--mobsf-allow-remote", action="store_true")
    ap.add_argument("--dynamic-notes", help="Markdown file with manual dynamic-test results to include")
    args = ap.parse_args()
    for stream in (sys.stdout, sys.stderr):  # Windows consoles default to a legacy code page
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")

    res = Results()
    apk_dir = Path(args.apks)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    apks = sorted(apk_dir.glob("*.apk"))
    if not apks:
        log(f"no .apk files in {apk_dir}")
        return 1
    policy = json.loads(POLICY_FILE.read_text(encoding="utf-8"))
    accepted = json.loads(ACCEPTED_FILE.read_text(encoding="utf-8")) if ACCEPTED_FILE.exists() else {}
    expected_cert = next((l.strip().lower().replace(":", "") for l in CERT_FILE.read_text(encoding="utf-8").splitlines()
                          if l.strip() and not l.startswith("#")), "") if CERT_FILE.exists() else ""

    tools = find_build_tools(args.build_tools)
    if not tools:
        log("Android SDK build-tools (apksigner, zipalign, aapt2) not found; set ANDROID_HOME or --build-tools")
        return 1
    res.tools["Android build-tools"] = tools["dir"]
    res.tools["apksigner"] = run([tools["apksigner"], "version"])[1].strip()
    res.tools["aapt2"] = run([tools["aapt2"], "version"])[1].strip()
    res.tools["Python"] = platform.python_version()
    res.tools["verify_apk.py"] = SCRIPT_VERSION
    if not shutil.which("java") and not os.environ.get("JAVA_HOME"):
        log("warning: Java not found; apksigner needs it")

    data: dict = {"generated": now_utc(), "host": f"{platform.system()} {platform.release()}",
                  "tag": args.tag, "expected_cert": expected_cert, "apks": {}, "accepted": accepted}
    hashes = {}
    for apk in apks:
        log(f"checking {apk.name}")
        sha = sha256_file(apk)
        hashes[apk.name] = sha
        _, badging_txt = run([tools["aapt2"], "dump", "badging", str(apk)])
        badging = parse_badging(badging_txt)
        if "package" not in badging:
            res.add(FAIL, "metadata", "aapt2 could not read the APK: " + badging_txt.strip()[:160], apk.name)
            res.check("metadata", "fail", "unreadable APK")
        _, xml_txt = run([tools["aapt2"], "dump", "xmltree", "--file", "AndroidManifest.xml", str(apk)])
        man = manifest_summary(parse_xmltree(xml_txt))
        entry = {
            "size": apk.stat().st_size, "sha256": sha, "badging": badging, "variant": variant_of(badging.get("abis", [])),
            "signature": check_signature(apk, tools, expected_cert, res),
            "alignment": check_alignment(apk, tools, res),
            "manifest": man,
            "permission_audit": check_manifest(apk, man, badging, policy, res),
        }
        try:
            entry["embedded"] = scan_embedded(apk, policy, accepted, res)
        except zipfile.BadZipFile as e:
            res.add(FAIL, "embedded", f"not a valid ZIP/APK: {e}", apk.name)
            res.check("embedded_content", "fail", "bad zip")
            entry["embedded"] = {"dex": [], "native": [], "maven": {}, "hosts": {}, "secrets": [], "markers": {}}
        data["apks"][apk.name] = entry
    res.check("checksums", "pass", f"SHA-256 computed for {len(apks)} APKs")

    # --- cross-variant consistency
    infos = data["apks"]
    for field in ("package", "versionName"):
        vals = {a["badging"].get(field) for a in infos.values()}
        if len(vals) != 1:
            res.add(FAIL, "metadata", f"APKs disagree on {field}: {sorted(map(str, vals))}")
            res.check("metadata", "fail", f"{field} differs between variants")
    certs = {tuple(a["signature"]["cert_sha256"]) for a in infos.values()}
    if len(certs) != 1:
        res.add(FAIL, "certificate", "APK variants are signed with different certificates")
        res.check("certificate", "fail", "variants differ")
    perms = {tuple(a["manifest"]["uses_permissions"]) for a in infos.values()}
    if len(perms) != 1:
        res.add(WARN, "manifest", "APK variants declare different permissions")
    codes = [a["badging"].get("versionCode", 0) for a in infos.values()]
    base_codes = set()
    for a in infos.values():
        abis, code = a["badging"].get("abis", []), a["badging"].get("versionCode", 0)
        base_codes.add(code - 1000 * ABI_CODE[abis[0]] if len(abis) == 1 and abis[0] in ABI_CODE
                       and code > 1000 * ABI_CODE[abis[0]] else code)
    if len(base_codes) != 1:
        res.add(FAIL, "metadata", f"versionCodes {codes} do not belong to one build (Flutter ABI rule abi*1000+code)")
        res.check("metadata", "fail", "versionCode mismatch")
    vname = next(iter(infos.values()))["badging"].get("versionName")
    if args.tag and args.tag.lstrip("v") != vname:
        res.add(FAIL, "metadata", f"release tag {args.tag} does not match versionName {vname}")
        res.check("metadata", "fail", "tag mismatch")
    variants = [a["variant"] for a in infos.values()]
    for want in filter(None, args.expect_variants.split(",")):
        if want not in variants:
            res.add(WARN, "metadata", f"expected variant '{want}' is missing (found {variants})")
    if len(set(variants)) != len(variants):
        res.add(FAIL, "metadata", f"duplicate variants {variants}: files from different builds mixed?")
        res.check("metadata", "fail", "duplicate variant")
    res.check("metadata", "pass", f"package, version and certificate consistent across {len(apks)} variants")

    # --- expected checksums (e.g. SHA256SUMS.txt produced at build time)
    if args.expected_sums:
        p = Path(args.expected_sums)
        if p.exists():
            exp = {}
            for line in p.read_text(encoding="utf-8").splitlines():
                m = re.match(r"^([0-9a-fA-F]{64})\s+\*?(.+)$", line.strip())
                if m:
                    exp[m.group(2).strip()] = m.group(1).lower()
            for name, sha in hashes.items():
                if name in exp and exp[name] != sha:
                    res.add(FAIL, "checksums", f"SHA-256 differs from {p.name}: file changed after build", name)
                    res.check("checksums", "fail", "checksum mismatch")
                elif name not in exp:
                    res.add(WARN, "checksums", f"not listed in {p.name}", name)
        else:
            res.add(WARN, "checksums", f"expected checksum file {p} not found")

    # --- size change
    baseline = load_baseline(args.baseline, res)
    data["size_changes"] = []
    for name, a in infos.items():
        prev = baseline.get(a["variant"])
        if prev:
            change = (a["size"] - prev) * 100.0 / prev
            data["size_changes"].append((a["variant"], prev, a["size"], change))
            if abs(change) > args.size_threshold:
                res.add(WARN, "size", f"size changed {change:+.1f}% vs previous release ({prev:,} -> {a['size']:,})",
                        name)

    # --- dependencies (merge Maven inventory from all variants)
    maven = {}
    for a in infos.values():
        maven.update(a["embedded"]["maven"])
    data["dependencies"] = check_dependencies(maven, accepted, args.offline, res)

    # --- malware
    log("malware scanning")
    data["malware"] = [scan_clamav(apks, res, args.clamav_docker), scan_defender(apks, res)]
    if not args.offline:
        data["malware"].append(scan_virustotal(apks, hashes, args.vt_upload, res))
    else:
        data["malware"].append({"scanner": "VirusTotal", "status": "skipped (offline)"})
    data["mobsf"] = scan_mobsf(apks, args.mobsf_url, accepted, args.mobsf_allow_remote, res) if args.mobsf_url else None

    if args.dynamic_notes and Path(args.dynamic_notes).exists():
        data["dynamic_notes"] = Path(args.dynamic_notes).read_text(encoding="utf-8")

    gate, reasons = res.gate()
    data.update(gate=gate, gate_reasons=reasons, checks=res.checks, findings=res.findings, tools=res.tools)
    write_reports(out, data)

    gh_out = os.environ.get("GITHUB_OUTPUT")
    if gh_out:
        with open(gh_out, "a", encoding="utf-8") as f:
            f.write(f"result={gate}\n")
    print(f"\nRESULT: {gate}", flush=True)
    for x in reasons[:30]:
        print(f"  - {x}")
    print(f"Reports: {out.resolve()}")
    return {"PASS": 0, "FAIL": 1, "WARNING": 2}[gate]


if __name__ == "__main__":
    sys.exit(main())
