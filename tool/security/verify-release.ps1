<#
.SYNOPSIS
  Verify release APKs on this PC before uploading them (Windows wrapper for verify_apk.py).

.EXAMPLE
  .\tool\security\verify-release.ps1 -ApkDir D:\1_AIProjects\SonyRemote-release\v0.2.0 -Tag v0.2.0 `
      -Baseline D:\1_AIProjects\SonyRemote-release\v0.1.0

  Result: exit code 0 = PASS, 1 = FAIL, 2 = WARNING. Reports go to <ApkDir>\security-out
  unless -OutDir is given. Also runs Microsoft Defender on every APK.
  Start Docker Desktop first if ClamAV is not installed (ClamAV runs in Docker).

  Optional environment variables (never put them in files you commit):
    $env:VT_API_KEY     VirusTotal hash lookup
    $env:MOBSF_API_KEY  local MobSF server (with -MobsfUrl http://127.0.0.1:8000)
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$ApkDir,
    [string]$Tag,
    [string]$Baseline,
    [string]$OutDir,
    [string]$BuildTools,
    [string]$MobsfUrl,
    [switch]$Offline,
    [switch]$VtUpload
)

$ErrorActionPreference = 'Stop'
$repo = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$script = Join-Path $PSScriptRoot 'verify_apk.py'

if (-not $BuildTools) {
    $sdkRoots = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT, 'D:\1_AIProjects\LakbayPH\dev\Android\Sdk',
                  "$env:LOCALAPPDATA\Android\Sdk") | Where-Object { $_ -and (Test-Path "$_\build-tools") }
    foreach ($root in $sdkRoots) {
        $bt = Get-ChildItem "$root\build-tools" -Directory |
              Where-Object { Test-Path "$($_.FullName)\aapt2.exe" } |
              Sort-Object { [version]($_.Name -replace '[^\d.].*$', '') } -Descending | Select-Object -First 1
        if ($bt) { $BuildTools = $bt.FullName; break }
    }
}
if (-not $BuildTools) { throw 'Android SDK build-tools not found. Pass -BuildTools <sdk>\build-tools\<version>.' }

$python = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $python) { $python = (Get-Command py -ErrorAction SilentlyContinue).Source }
if (-not $python) { throw 'Python 3 not found on PATH.' }

if (-not $OutDir) { $OutDir = Join-Path $ApkDir 'security-out' }
$sums = Join-Path $ApkDir 'SHA256SUMS.txt'

$pyArgs = @('-I', $script, '--apks', $ApkDir, '--out', $OutDir, '--build-tools', $BuildTools)
if ($Tag) { $pyArgs += @('--tag', $Tag) }
if ($Baseline) { $pyArgs += @('--baseline', $Baseline) }
if (Test-Path $sums) { $pyArgs += @('--expected-sums', $sums) }
if ($Offline) { $pyArgs += '--offline' }
if ($VtUpload) { $pyArgs += '--vt-upload' }
if ($MobsfUrl) { $pyArgs += @('--mobsf-url', $MobsfUrl) }

Write-Host "Build-tools: $BuildTools"
Write-Host "Reports:     $OutDir"
& $python @pyArgs
$code = $LASTEXITCODE
switch ($code) {
    0 { Write-Host "`nPASS - safe to upload to a draft release." -ForegroundColor Green }
    2 { Write-Host "`nWARNING - read $OutDir\APK_SECURITY_REPORT.md before uploading." -ForegroundColor Yellow }
    default { Write-Host "`nFAIL - do not publish. See $OutDir\APK_SECURITY_REPORT.md" -ForegroundColor Red }
}
exit $code
