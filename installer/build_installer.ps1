# Builds the kiosk release and packs it into build\installer\DomikoshaPOS-Setup-<version>.exe
#
# Test build (windowed, own install/data, points at a test backend):
#   powershell -File installer\build_installer.ps1 -ApiBaseUrl http://192.168.0.14:8001/api/v1
#   -> build\installer\DomikoshaPOS-TEST-Setup-<version>.exe
param([string]$ApiBaseUrl = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$version = ((Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value)

$isTest = $ApiBaseUrl -ne ''
if ($isTest) {
    flutter build windows --release "--dart-define=API_BASE_URL=$ApiBaseUrl" --dart-define=KIOSK=false "--dart-define=APP_VERSION=$version"
} else {
    flutter build windows --release "--dart-define=APP_VERSION=$version"   # KIOSK=true by default
}
if ($LASTEXITCODE -ne 0) { throw 'flutter build failed' }

# x64 Visual C++ runtime next to the exe (this script runs as 64-bit PowerShell,
# so System32 is the real 64-bit folder).
$release = Join-Path $root 'build\windows\x64\runner\Release'
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
    Copy-Item (Join-Path $env:WINDIR "System32\$dll") $release -Force
}

$iscc = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 not found (winget install JRSoftware.InnoSetup)' }
$defines = @("/DAppVersion=$version")
if ($isTest) { $defines += '/DTest' }
& $iscc @defines (Join-Path $PSScriptRoot 'pos_desktop.iss')
if ($LASTEXITCODE -ne 0) { throw 'ISCC failed' }
