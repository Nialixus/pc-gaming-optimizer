<#
.SYNOPSIS
    ASUS ROG Ally (RC71L - Ryzen Z1 Extreme) Full Uninstaller / Reverter.
    Restores every original setting recorded in <WorkDir>\backup\original_state.json.
#>
[CmdletBinding()]
param(
    [string]$WorkDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($WorkDir)) {
    $WorkDir = Split-Path -Parent $PSCommandPath
}

function Restore-RegistryEntry {
    param([Parameter(Mandatory)]$Entry)

    if (-not $Entry.Exists) {
        if (Test-Path -LiteralPath $Entry.Path) {
            $key = Get-Item -LiteralPath $Entry.Path -ErrorAction SilentlyContinue
            if ($null -ne $key -and ($key.GetValueNames() -contains $Entry.Name)) {
                Remove-ItemProperty -LiteralPath $Entry.Path -Name $Entry.Name -Force -ErrorAction SilentlyContinue
                Write-Host "  [OK] Removed added value: $($Entry.Name)"
            }
        }
        return
    }

    if (-not (Test-Path -LiteralPath $Entry.Path)) {
        New-Item -Path $Entry.Path -Force | Out-Null
    }
    try {
        if ($Entry.Kind -eq 'DWord') {
            $intVal = [BitConverter]::ToInt32([BitConverter]::GetBytes([uint32]([int64]$Entry.Value -band 0xffffffffL)), 0)
            New-ItemProperty -LiteralPath $Entry.Path -Name $Entry.Name -Value $intVal -PropertyType DWord -Force | Out-Null
        } else {
            New-ItemProperty -LiteralPath $Entry.Path -Name $Entry.Name -Value $Entry.Value -PropertyType $Entry.Kind -Force | Out-Null
        }
        Write-Host "  [OK] Restored $($Entry.Name) -> $($Entry.Value)"
    } catch {
        Write-Host "  [WARN] Could not restore $($Entry.Name) (protected): $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

$BackupJsonPath = Join-Path $WorkDir 'backup\original_state.json'

Write-Host '============================================================' -ForegroundColor Cyan
Write-Host '   ROG Ally Z1 Extreme - Full Uninstaller / Reverter        ' -ForegroundColor Cyan
Write-Host '============================================================' -ForegroundColor Cyan

if (-not (Test-Path -LiteralPath $BackupJsonPath)) {
    Write-Host "[!] Backup file not found: $BackupJsonPath" -ForegroundColor Red
    Write-Host '    Make sure backup\original_state.json is next to uninstaller.exe.' -ForegroundColor Yellow
    Read-Host 'Press Enter to exit'
    exit 1
}

$backup = Get-Content -LiteralPath $BackupJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
Write-Host "Restoring original state captured at: $($backup.CreatedAt)`n" -ForegroundColor Green

# 1. Registry
Write-Host '[1/8] Restoring Windows registry settings...' -ForegroundColor Green
foreach ($entry in @($backup.Registry)) {
    if ($null -ne $entry) { Restore-RegistryEntry -Entry $entry }
}

# 2. Startup entries
Write-Host "`n[2/8] Restoring startup apps..." -ForegroundColor Green
foreach ($entry in @($backup.StartupRunEntries)) {
    if ($null -ne $entry) { Restore-RegistryEntry -Entry $entry }
}

# 3. Power plan & settings
Write-Host "`n[3/8] Restoring power plan & power settings..." -ForegroundColor Green
if (-not [string]::IsNullOrWhiteSpace($backup.ActivePowerPlanGuid)) {
    powercfg /setactive $backup.ActivePowerPlanGuid | Out-Null
    Write-Host "  [OK] Power plan restored to GUID: $($backup.ActivePowerPlanGuid)"
}
if ($backup.PSObject.Properties.Name -contains 'PowerSettings' -and $null -ne $backup.PowerSettings) {
    foreach ($ps in @($backup.PowerSettings)) {
        if ($null -eq $ps) { continue }
        if ($null -ne $ps.AC) { powercfg /setacvalueindex SCHEME_CURRENT $ps.SubGroup $ps.Setting $ps.AC | Out-Null }
        if ($null -ne $ps.DC) { powercfg /setdcvalueindex SCHEME_CURRENT $ps.SubGroup $ps.Setting $ps.DC | Out-Null }
        Write-Host "  [OK] Power $($ps.Setting) restored (AC=$($ps.AC), DC=$($ps.DC))"
    }
    powercfg /setactive SCHEME_CURRENT | Out-Null
}

# 4. Services
Write-Host "`n[4/8] Restoring background services..." -ForegroundColor Green
foreach ($svcBackup in @($backup.Services)) {
    if ($null -eq $svcBackup) { continue }
    $svc = Get-Service -Name $svcBackup.Name -ErrorAction SilentlyContinue
    if ($null -ne $svc) {
        Set-Service -Name $svcBackup.Name -StartupType $svcBackup.StartType -ErrorAction SilentlyContinue
        if ($svcBackup.Status -eq 'Running' -or $svcBackup.Status -eq 'StartPending') {
            Start-Service -Name $svcBackup.Name -ErrorAction SilentlyContinue
        }
        Write-Host "  [OK] Service $($svcBackup.Name) -> $($svcBackup.StartType) ($($svcBackup.Status))"
    }
}

# 5. Scheduled Tasks
Write-Host "`n[5/8] Restoring scheduled tasks..." -ForegroundColor Green
if ($backup.PSObject.Properties.Name -contains 'ScheduledTasks' -and $null -ne $backup.ScheduledTasks) {
    foreach ($tb in @($backup.ScheduledTasks)) {
        if ($null -eq $tb) { continue }
        if ($tb.State -ne 'Disabled') {
            Enable-ScheduledTask -TaskPath $tb.TaskPath -TaskName $tb.TaskName -ErrorAction SilentlyContinue | Out-Null
            Write-Host "  [OK] Task $($tb.TaskName) -> Enabled"
        }
    }
} else {
    Write-Host '  [i] No scheduled task backups recorded.' -ForegroundColor DarkGray
}

# 6. Network Adapter Properties (if recorded from older v2 runs)
Write-Host "`n[6/8] Restoring network adapter settings (if present)..." -ForegroundColor Green
if ($backup.PSObject.Properties.Name -contains 'NetAdapterProperties' -and $null -ne $backup.NetAdapterProperties) {
    $restarted = @{}
    foreach ($nb in @($backup.NetAdapterProperties)) {
        if ($null -eq $nb) { continue }
        Set-NetAdapterAdvancedProperty -Name $nb.AdapterName -RegistryKeyword $nb.Keyword -RegistryValue $nb.OriginalValue -NoRestart -ErrorAction SilentlyContinue
        $restarted[$nb.AdapterName] = $true
        Write-Host "  [OK] NIC $($nb.AdapterName) $($nb.Keyword) -> $($nb.OriginalValue)"
    }
    foreach ($adapterName in $restarted.Keys) {
        Restart-NetAdapter -Name $adapterName -ErrorAction SilentlyContinue
    }
} else {
    Write-Host '  [i] No network adapter backups recorded.' -ForegroundColor DarkGray
}

# 7. BCD Settings (Hypervisor / VBS & any older entries)
Write-Host "`n[7/8] Restoring BCD settings..." -ForegroundColor Green
if ($backup.PSObject.Properties.Name -contains 'BcdSettings' -and $null -ne $backup.BcdSettings) {
    foreach ($bb in @($backup.BcdSettings)) {
        if ($null -eq $bb) { continue }
        try {
            if (-not $bb.Exists) {
                bcdedit /deletevalue $bb.Name | Out-Null
                Write-Host "  [OK] Removed added BCD value: $($bb.Name)"
            } else {
                bcdedit /set $bb.Name $bb.OriginalValue | Out-Null
                Write-Host "  [OK] Restored BCD $($bb.Name) -> $($bb.OriginalValue)"
            }
        } catch {
            Write-Host "  [WARN] Could not restore BCD $($bb.Name): $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
} else {
    Write-Host '  [i] No BCD backups recorded.' -ForegroundColor DarkGray
}

# 8. Defender Exclusions (remove only what installer added)
Write-Host "`n[8/8] Restoring Windows Defender exclusions..." -ForegroundColor Green
if ($backup.PSObject.Properties.Name -contains 'DefenderExclusions' -and $null -ne $backup.DefenderExclusions) {
    foreach ($de in @($backup.DefenderExclusions)) {
        if ($null -eq $de -or $de.AlreadyExist) { continue }
        try {
            if ($de.Type -eq 'Process') {
                Remove-MpPreference -ExclusionProcess $de.Value -ErrorAction Stop
                Write-Host "  [OK] Removed Defender process exclusion: $($de.Value)"
            } elseif ($de.Type -eq 'Path') {
                Remove-MpPreference -ExclusionPath $de.Value -ErrorAction Stop
                Write-Host "  [OK] Removed Defender path exclusion: $($de.Value)"
            }
        } catch {
            Write-Host "  [WARN] Could not remove Defender exclusion ($($de.Value)): $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
} else {
    Write-Host '  [i] No Defender exclusion backups recorded.' -ForegroundColor DarkGray
}

Write-Host "`n============================================================" -ForegroundColor Cyan
Write-Host '  All backed-up settings have been restored!                ' -ForegroundColor Cyan
Write-Host '  Reboot your ROG Ally to finish reverting.                 ' -ForegroundColor Cyan
Write-Host '============================================================' -ForegroundColor Cyan
Read-Host 'Press Enter to exit'
