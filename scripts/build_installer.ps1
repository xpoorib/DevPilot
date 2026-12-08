<#
.SYNOPSIS
  Builds the Windows installer for DevPilot.

.DESCRIPTION
  Runs a release build (unless -SkipBuild), reads the version from pubspec.yaml,
  locates Inno Setup, compiles installer\devpilot.iss and prints the SHA-256 of
  the result.

  The version is read from pubspec.yaml and passed to the installer with
  /DAppVersion so the two cannot drift. Inno Setup is found through its registry
  entry, the conventional install paths and PATH, in that order.

.PARAMETER SkipBuild
  Package an existing build\windows\x64\runner\Release instead of rebuilding.

.PARAMETER OutputDir
  Where to copy the finished installer. Defaults to build\installer.

.EXAMPLE
  .\scripts\build_installer.ps1
.EXAMPLE
  .\scripts\build_installer.ps1 -SkipBuild
#>
[CmdletBinding()]
param(
  [switch]$SkipBuild,
  [string]$OutputDir = ''
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

function Fail($message) {
  Write-Host "error: $message" -ForegroundColor Red
  exit 1
}

# --- Version ---------------------------------------------------------------
$pubspec = Join-Path $repoRoot 'pubspec.yaml'
if (-not (Test-Path $pubspec)) { Fail "pubspec.yaml not found at $pubspec" }

$versionLine = Select-String -Path $pubspec -Pattern '^version:\s*(.+)$' | Select-Object -First 1
if (-not $versionLine) { Fail 'No version: line in pubspec.yaml' }

# pubspec uses "1.0.0+3"; the installer wants "1.0.0".
$rawVersion = $versionLine.Matches[0].Groups[1].Value.Trim()
$appVersion = ($rawVersion -split '\+')[0]
if ($appVersion -notmatch '^\d+\.\d+\.\d+') {
  Fail "Version '$rawVersion' in pubspec.yaml is not a semver version"
}
Write-Host "DevPilot $appVersion (pubspec: $rawVersion)"

# --- Release build ---------------------------------------------------------
$releaseDir = Join-Path $repoRoot 'build\windows\x64\runner\Release'
$exe = Join-Path $releaseDir 'devpilot.exe'

if ($SkipBuild) {
  if (-not (Test-Path $exe)) {
    Fail "-SkipBuild was given but no release build exists at $releaseDir. Run without -SkipBuild first."
  }
  Write-Host "Using existing build in $releaseDir"
} else {
  Push-Location $repoRoot
  try {
    Write-Host 'flutter build windows --release'
    & flutter build windows --release
    $buildExit = $LASTEXITCODE
    if ($buildExit -ne 0) { Fail "flutter build windows failed with exit code $buildExit" }
  } finally {
    Pop-Location
  }
  if (-not (Test-Path $exe)) { Fail "Build reported success but $exe is missing" }
}

# --- Locate Inno Setup -----------------------------------------------------
function Find-Iscc {
  $candidates = @()

  # 1. Registry: both views, per-machine and per-user.
  $registryKeys = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1'
  )
  foreach ($key in $registryKeys) {
    try {
      $value = (Get-ItemProperty -Path $key -ErrorAction Stop).InstallLocation
      if ($value) { $candidates += (Join-Path $value 'ISCC.exe') }
    } catch { }
  }

  # 2. Conventional install paths.
  foreach ($base in @(${env:ProgramFiles(x86)}, $env:ProgramFiles)) {
    if ($base) {
      $candidates += (Join-Path $base 'Inno Setup 6\ISCC.exe')
    }
  }

  # 3. PATH.
  $onPath = Get-Command ISCC.exe -ErrorAction SilentlyContinue
  if ($onPath) { $candidates += $onPath.Source }

  foreach ($candidate in $candidates) {
    if ($candidate -and (Test-Path $candidate)) { return $candidate }
  }
  return $null
}

$iscc = Find-Iscc
if (-not $iscc) {
  Fail @'
Inno Setup 6 was not found.

Install it, then re-run this script:

    winget install --id JRSoftware.InnoSetup -e

Or download it from https://jrsoftware.org/isdl.php
'@
}
Write-Host "Inno Setup: $iscc"

# --- Compile ---------------------------------------------------------------
$iss = Join-Path $repoRoot 'installer\devpilot.iss'
if (-not (Test-Path $iss)) { Fail "Installer script not found: $iss" }

Write-Host 'Compiling installer...'
& $iscc "/DAppVersion=$appVersion" $iss
$isccExit = $LASTEXITCODE
if ($isccExit -ne 0) { Fail "ISCC failed with exit code $isccExit" }

# --- Report ----------------------------------------------------------------
$expected = Join-Path $repoRoot "build\installer\DevPilot-$appVersion-windows-x64-setup.exe"
if (-not (Test-Path $expected)) { Fail "ISCC returned success but $expected is missing" }

if ($OutputDir) {
  if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }
  Copy-Item $expected -Destination $OutputDir -Force
  $expected = Join-Path $OutputDir (Split-Path -Leaf $expected)
}

$hash = (Get-FileHash -Path $expected -Algorithm SHA256).Hash
$sizeMb = [math]::Round((Get-Item $expected).Length / 1MB, 1)

Write-Host ''
Write-Host 'Installer built' -ForegroundColor Green
Write-Host "  File:   $expected"
Write-Host "  Size:   $sizeMb MB"
Write-Host "  SHA256: $hash"
Write-Host ''
Write-Host 'This build is unsigned. Windows SmartScreen will warn on first run;'
Write-Host 'see docs/INSTALLATION.md for the signing procedure.'
