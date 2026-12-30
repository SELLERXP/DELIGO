param([switch]$CheckAll)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$config = Join-Path $env:LOCALAPPDATA 'Deligo\dev-config.json'
if (!(Test-Path -LiteralPath $config -PathType Leaf)) { throw "Missing client configuration: $config" }
$raw = Get-Content -LiteralPath $config -Raw | ConvertFrom-Json
if ($raw.SUPABASE_URL -notmatch '^https://' -or $raw.SUPABASE_PUBLISHABLE_KEY -notmatch '^sb_publishable_') {
    throw 'The configuration must contain a Supabase HTTPS URL and publishable key.'
}
$public = @{ SUPABASE_URL = $raw.SUPABASE_URL; SUPABASE_PUBLISHABLE_KEY = $raw.SUPABASE_PUBLISHABLE_KEY }
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("deligo-partner-" + [guid]::NewGuid().ToString() + '.json')
$report = Join-Path $HOME 'Downloads\Deligo_Step48_Summary.txt'
$log = Join-Path $env:LOCALAPPDATA ("Deligo\checks\step48_" + (Get-Date -Format 'yyyyMMdd_HHmmss'))
New-Item -ItemType Directory -Force -Path $log | Out-Null
"DELIGO STEP 48 - Partner Android (test only)" | Set-Content -LiteralPath $report
"Log directory: $log" | Add-Content -LiteralPath $report
function Invoke-Check($label, [string[]]$arguments) {
    $logFile = Join-Path $log "$label.log"
    Write-Host "Running $label"
    # Keep full logs on this computer. Do not print client configuration.
    $old = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & flutter @arguments 2>&1 | Out-File -LiteralPath $logFile -Encoding utf8
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $old }
    "$label exit code: $code" | Add-Content -LiteralPath $report
    if ($code -ne 0) {
        Get-Content -LiteralPath $logFile -Tail 50 | Add-Content -LiteralPath $report
        throw "Failed: $label. See $report. Existing APKs were not overwritten."
    }
}
try {
    [System.IO.File]::WriteAllText($tmp, ($public | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding($false)))
    $apps = @('deligo_admin','deligo_partner')
    if ($CheckAll) { $apps += @('deligo_rider','deligo_driver') }
    foreach ($app in $apps) {
        Push-Location (Join-Path $root $app)
        try {
            Invoke-Check "${app}_pub" @('pub','get')
            Invoke-Check "${app}_analyze" @('analyze','--no-fatal-infos')
            Invoke-Check "${app}_test" @('test','--reporter','expanded')
        } finally { Pop-Location }
    }
    Push-Location (Join-Path $root 'deligo_partner')
    try {
        Invoke-Check 'partner_android' @('build','apk','--release','--target-platform','android-arm64','--split-per-abi','--no-pub',"--dart-define-from-file=$tmp")
        $apk = 'build\app\outputs\flutter-apk\app-arm64-v8a-release.apk'
        if (!(Test-Path -LiteralPath $apk -PathType Leaf)) { throw 'APK missing after build.' }
        $dest = Join-Path $HOME 'Downloads\Deligo_Partner_ARM64_TEST.apk'
        Copy-Item -LiteralPath $apk -Destination $dest -Force
        "SUCCESS: $dest" | Add-Content -LiteralPath $report
        Get-Item -LiteralPath $dest | Select-Object Name, @{Name='Size_MB';Expression={[math]::Round($_.Length / 1MB,2)}}
        Write-Host "APK ready: $dest (test-signed)" -ForegroundColor Green
    } finally { Pop-Location }
} finally {
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
}
