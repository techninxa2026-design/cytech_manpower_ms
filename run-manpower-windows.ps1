# Windows PowerShell 5.1+ — Cytech Manpower Android, NOT IDCOLDA Solar.
# Builds a debug APK for QA, optionally installs it, or builds signed release
# APK/AAB artifacts without changing the installed application or its data.
param(
    [ValidateSet('Check', 'Build', 'Install', 'Release')]
    [string]$Action = 'Build',
    [string]$DeviceId = ''
)

$ErrorActionPreference = 'Stop'
$project = $PSScriptRoot
Set-Location -LiteralPath $project

$pubspecPath = Join-Path $project 'pubspec.yaml'
$gradlePath = Join-Path $project 'android\app\build.gradle.kts'
if (!(Test-Path -LiteralPath $pubspecPath) -or !(Test-Path -LiteralPath $gradlePath)) {
    throw 'Not a complete Flutter Android project.'
}
$pubspec = Get-Content -LiteralPath $pubspecPath -Raw
$gradle = Get-Content -LiteralPath $gradlePath -Raw
if ($pubspec -notmatch '(?m)^name:\s*cytech_mms\s*$' -or
    $gradle -notmatch 'applicationId\s*=\s*"com\.techninxa\.cytech_mms"') {
    throw 'Wrong repository. Run from cytech_manpower_ms. Never install the IDCOLDA Solar APK for Manpower.'
}

$apk = Join-Path $project 'build\app\outputs\flutter-apk\app-debug.apk'
$releaseApk = Join-Path $project 'build\app\outputs\flutter-apk\app-release.apk'
$releaseBundle = Join-Path $project 'build\app\outputs\bundle\release\app-release.aab'

function Invoke-Checked([string]$exe, [string[]]$arguments) {
    & $exe @arguments
    if ($LASTEXITCODE -ne 0) {
        throw ('Command failed: ' + $exe + ' ' + ($arguments -join ' '))
    }
}

if (!(Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Flutter is not on PATH. Open the terminal where flutter doctor works.'
}
Write-Host 'Verified project: Cytech Manpower (com.techninxa.cytech_mms)' -ForegroundColor Green
Write-Host 'Production API is fixed in app source: https://cytechbd.com/api/v1/manpower' -ForegroundColor Green

Invoke-Checked -exe 'flutter' -arguments @('pub', 'get')
Invoke-Checked -exe 'flutter' -arguments @('analyze', '--no-fatal-infos')
Invoke-Checked -exe 'flutter' -arguments @('test')

if ($Action -eq 'Check') {
    Write-Host 'Manpower source analysis and tests passed.' -ForegroundColor Green
    exit 0
}

if ($Action -eq 'Release') {
    Invoke-Checked -exe 'flutter' -arguments @('build', 'appbundle', '--release')
    Invoke-Checked -exe 'flutter' -arguments @('build', 'apk', '--release')
    if (!(Test-Path -LiteralPath $releaseBundle) -or !(Test-Path -LiteralPath $releaseApk)) {
        throw 'Release build completed without both expected signed artifacts.'
    }
    Write-Host ('Production AAB: ' + $releaseBundle) -ForegroundColor Green
    Write-Host ('Production APK: ' + $releaseApk) -ForegroundColor Green
    Write-Host 'These release builds require the company upload keystore in android/key.properties.'
    exit 0
}

Invoke-Checked -exe 'flutter' -arguments @('build', 'apk', '--debug')
if (!(Test-Path -LiteralPath $apk)) {
    throw ('APK missing after successful build: ' + $apk)
}
Write-Host ('Manpower debug APK: ' + $apk) -ForegroundColor Green

if ($Action -eq 'Build') {
    Write-Host 'No device was changed. Use -Action Install -DeviceId <deviceId> to install.'
    exit 0
}
if ([string]::IsNullOrWhiteSpace($DeviceId)) {
    Invoke-Checked -exe 'flutter' -arguments @('devices')
    throw 'Specify -DeviceId to select the correct connected Android device.'
}

$adbCommand = Get-Command adb -ErrorAction SilentlyContinue
$adbExe = if ($adbCommand) { $adbCommand.Source } else { $null }
if (!$adbExe) {
    foreach ($sdkRoot in @($env:ANDROID_SDK_ROOT, $env:ANDROID_HOME, (Join-Path $env:LOCALAPPDATA 'Android\Sdk'))) {
        if ([string]::IsNullOrWhiteSpace($sdkRoot)) { continue }
        $candidate = Join-Path $sdkRoot 'platform-tools\adb.exe'
        if (Test-Path -LiteralPath $candidate) { $adbExe = $candidate; break }
    }
}
if (!$adbExe) { throw 'ADB not found. Install Android SDK platform-tools.' }

$devices = & $adbExe devices
if ($LASTEXITCODE -ne 0) { throw 'Unable to list Android devices.' }
if (-not ($devices | Select-String -SimpleMatch ($DeviceId + [char]9 + 'device'))) {
    throw ('Device not authorized: ' + $DeviceId + '. Unlock it, accept the USB debugging prompt, and retry.')
}

# Refuse to downgrade any installed Manpower application.
$versionMatch = [regex]::Match($pubspec, '(?m)^version:\s*\S+\+(\d+)\s*$')
if (!$versionMatch.Success) { throw 'No Android version code in pubspec.yaml.' }
$buildCode = [int]$versionMatch.Groups[1].Value
$installedPackage = & $adbExe -s $DeviceId shell dumpsys package com.techninxa.cytech_mms 2>$null
$installedVersionMatch = [regex]::Match(($installedPackage -join [Environment]::NewLine), 'versionCode=(\d+)')
if ($installedVersionMatch.Success) {
    $installedCode = [int]$installedVersionMatch.Groups[1].Value
    if ($installedCode -gt $buildCode) {
        throw ("Manpower downgrade blocked: installed=$installedCode, build=$buildCode. Build a properly signed newer version; do not uninstall.")
    }
}

Write-Host 'Installing Manpower only. Existing IDCOLDA data is untouched.' -ForegroundColor Cyan
Invoke-Checked -exe $adbExe -arguments @('-s', $DeviceId, 'install', '-r', $apk)
Write-Host 'Manpower installed successfully.' -ForegroundColor Green
Invoke-Checked -exe $adbExe -arguments @('-s', $DeviceId, 'shell', 'monkey', '-p', 'com.techninxa.cytech_mms', '-c', 'android.intent.category.LAUNCHER', '1')
Write-Host 'Launched Cytech Manpower. Use your existing Manpower credentials.' -ForegroundColor Green
