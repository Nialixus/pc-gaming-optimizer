<#
.SYNOPSIS
    Compiles src/<Device>/install.ps1 and uninstall.ps1 into standalone,
    UAC-elevated Windows executables under output/<Device>/.
.EXAMPLE
    .\scripts\build.ps1 -Device rog-ally-z1-extreme
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Device
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
$CscPath = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$LauncherCs = Join-Path $RepoRoot 'src\Launcher.cs'
$ManifestPath = Join-Path $RepoRoot 'src\app.manifest'
$DeviceSrcDir = Join-Path $RepoRoot "src\$Device"
$DeviceOutDir = Join-Path $RepoRoot "output\$Device"

if (-not (Test-Path -LiteralPath $CscPath)) {
    throw "csc.exe not found at $CscPath"
}
if (-not (Test-Path -LiteralPath $DeviceSrcDir)) {
    throw "Device source folder not found: $DeviceSrcDir"
}

New-Item -Path $DeviceOutDir -ItemType Directory -Force | Out-Null

$targets = @(
    @{ Script = (Join-Path $DeviceSrcDir 'install.ps1'); OutExe = (Join-Path $DeviceOutDir 'installer.exe') }
    @{ Script = (Join-Path $DeviceSrcDir 'uninstall.ps1'); OutExe = (Join-Path $DeviceOutDir 'uninstaller.exe') }
)

foreach ($t in $targets) {
    if (-not (Test-Path -LiteralPath $t.Script)) {
        throw "Missing script: $($t.Script)"
    }

    & $CscPath `
        /nologo `
        /target:exe `
        /optimize+ `
        /platform:anycpu `
        "/win32manifest:$ManifestPath" `
        "/resource:$($t.Script),embedded.ps1" `
        "/out:$($t.OutExe)" `
        $LauncherCs

    if ($LASTEXITCODE -ne 0) {
        throw "Failed to compile $($t.OutExe)"
    }
    Write-Host "[OK] Built $($t.OutExe)" -ForegroundColor Green
}
