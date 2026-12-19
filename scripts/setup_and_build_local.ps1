# Local Setup & Build Script for Accutai Exam Portal (APK + Windows EXE)
# Run this script in PowerShell AS ADMINISTRATOR:
#   Set-ExecutionPolicy -Scope Process Bypass
#   .\Exam_portal_application\scripts\setup_and_build_local.ps1

$ErrorActionPreference = "Stop"

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "ERROR: Please run PowerShell as Administrator to install Visual Studio C++ Build Tools and Inno Setup." -ForegroundColor Red
    exit 1
}

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $ScriptDir
$AppDir = Join-Path $RootDir "app"

Write-Host "=== 1/6 Installing JDK 17, Visual Studio 2022 C++ Build Tools, Android Studio & Inno Setup ===" -ForegroundColor Cyan

if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
    winget install --id EclipseAdoptium.Temurin.17.JDK --exact --accept-package-agreements --accept-source-agreements
}

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) {
    Write-Host "Installing Visual Studio 2022 Build Tools (Desktop development with C++)..."
    winget install --id Microsoft.VisualStudio.2022.BuildTools --exact --accept-package-agreements --accept-source-agreements --override "--wait --quiet --norestart --nocache --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
}

$androidSdk = Join-Path $env:LOCALAPPDATA "Android\Sdk"
if (-not (Test-Path $androidSdk)) {
    Write-Host "Installing Android Studio (includes Android SDK)..."
    winget install --id Google.AndroidStudio --exact --accept-package-agreements --accept-source-agreements
    Write-Host "NOTE: If Android SDK is not yet downloaded, open Android Studio once to complete the initial SDK Wizard." -ForegroundColor Yellow
}

$iscc = "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
if (-not (Test-Path $iscc)) {
    winget install --id JRSoftware.InnoSetup --exact --accept-package-agreements --accept-source-agreements
}

Write-Host "=== 2/6 Installing Flutter SDK (if missing) ===" -ForegroundColor Cyan
$flutterDir = "C:\src\flutter"
$flutterBin = Join-Path $flutterDir "bin"
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    if (-not (Test-Path (Join-Path $flutterBin "flutter.bat"))) {
        New-Item -ItemType Directory -Force -Path "C:\src" | Out-Null
        git clone https://github.com/flutter/flutter.git -b stable $flutterDir
    }
    $env:PATH = "$flutterBin;$env:PATH"
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($userPath -notlike "*$flutterBin*") {
        [Environment]::SetEnvironmentVariable("Path", "$userPath;$flutterBin", "User")
    }
}

Write-Host "=== 3/6 Initializing Flutter Runners & Applying Logo Icons ===" -ForegroundColor Cyan
Set-Location $AppDir
flutter config --no-analytics
if (Test-Path $androidSdk) {
    flutter config --android-sdk $androidSdk
}
flutter doctor --android-licenses
flutter create . --platforms=android,windows --project-name accutai_exam_portal
flutter pub get
dart run flutter_launcher_icons

Write-Host "=== 4/6 Building Android APK ===" -ForegroundColor Cyan
flutter build apk --release

Write-Host "=== 5/6 Building Windows Desktop EXE ===" -ForegroundColor Cyan
flutter build windows --release

Write-Host "=== 6/6 Packaging Single Setup.exe with Inno Setup ===" -ForegroundColor Cyan
if (Test-Path $iscc) {
    & $iscc (Join-Path $AppDir "packaging\windows_installer.iss")
} else {
    Write-Host "Inno Setup not found at $iscc; portable EXE is in $AppDir\build\windows\x64\runner\Release\" -ForegroundColor Yellow
}

Write-Host "`nDone!" -ForegroundColor Green
Write-Host "APK:   $AppDir\build\app\outputs\flutter-apk\app-release.apk"
Write-Host "EXE:   $AppDir\build\windows\x64\runner\Release\accutai_exam_portal.exe"
Write-Host "Setup: $AppDir\dist\AccutaiExamPortal_Setup.exe"
