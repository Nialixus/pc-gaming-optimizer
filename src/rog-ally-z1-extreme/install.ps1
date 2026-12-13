<#
.SYNOPSIS
    ASUS ROG Ally (RC71L - Ryzen Z1 Extreme) Gaming Optimizer.
    Creates a System Restore Point first, incrementally backs up original values
    to <WorkDir>\backup\original_state.json, skips already-applied tweaks, and
    applies ONLY proven APU-safe Windows optimizations (zero game config edits).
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

function Get-RegistryBackupEntry {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name
    )
    $exists = $false
    $value = $null
    $kind = $null

    if (Test-Path -LiteralPath $Path) {
        $key = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
        if ($null -ne $key -and ($key.GetValueNames() -contains $Name)) {
            $exists = $true
            $value = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $kind = $key.GetValueKind($Name).ToString()
        }
    }

    return [PSCustomObject]@{
        Path   = $Path
        Name   = $Name
        Exists = $exists
        Value  = $value
        Kind   = $kind
    }
}

function Test-RegistryValueMatches {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$TargetValue,
        [Parameter(Mandatory)][string]$Kind
    )
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    $key = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($null -eq $key -or -not ($key.GetValueNames() -contains $Name)) { return $false }

    $current = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    if ($Kind -eq 'DWord') {
        try {
            $curU32 = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int]$current), 0)
            $tgtU32 = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int64]$TargetValue -band 0xffffffffL), 0)
            return ($curU32 -eq $tgtU32)
        } catch {
            return ([string]$current -eq [string]$TargetValue)
        }
    }
    return ([string]$current -eq [string]$TargetValue)
}

function Set-RegistryTargetValue {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Value,
        [Parameter(Mandatory)][ValidateSet('DWord', 'String', 'ExpandString')][string]$Kind
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }
    if ($Kind -eq 'DWord') {
        $intVal = [BitConverter]::ToInt32([BitConverter]::GetBytes([uint32]([int64]$Value -band 0xffffffffL)), 0)
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $intVal -PropertyType DWord -Force | Out-Null
    } else {
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Kind -Force | Out-Null
    }
}

function Get-PowerSettingIndex {
    param(
        [Parameter(Mandatory)][string]$SubGroup,
        [Parameter(Mandatory)][string]$Setting
    )
    $output = (powercfg /qh SCHEME_CURRENT $SubGroup $Setting) -join "`n"
    $ac = $null
    $dc = $null
    if ($output -match 'Current AC Power Setting Index:\s*0x([0-9a-fA-F]+)') {
        $ac = [Convert]::ToUInt32($Matches[1], 16)
    }
    if ($output -match 'Current DC Power Setting Index:\s*0x([0-9a-fA-F]+)') {
        $dc = [Convert]::ToUInt32($Matches[1], 16)
    }
    return [PSCustomObject]@{
        SubGroup = $SubGroup
        Setting  = $Setting
        AC       = $ac
        DC       = $dc
    }
}

function Ensure-BackupProperty {
    param(
        [Parameter(Mandatory)]$BackupObject,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$DefaultValue
    )
    if (-not ($BackupObject.PSObject.Properties.Name -contains $Name)) {
        $BackupObject | Add-Member -NotePropertyName $Name -NotePropertyValue $DefaultValue
    }
}

function ConvertTo-List {
    param($Items)
    $list = New-Object System.Collections.Generic.List[object]
    if ($null -ne $Items) {
        foreach ($item in @($Items)) {
            if ($null -ne $item) { $list.Add($item) }
        }
    }
    return ,$list
}

$BackupDir = Join-Path $WorkDir 'backup'
$BackupJsonPath = Join-Path $BackupDir 'original_state.json'

# === Proven APU-Safe Registry Targets (ROG Ally RC71L / Z1 Extreme) ===
# Deliberately excludes desktop-only tweaks that hurt Z1 Extreme TDP budget:
#   - disabledynamictick (BCD)
#   - GlobalTimerResolutionRequests
#   - LATENCYHINTPERF=100
#   - EnablePrefetcher=0
#   - Disabling USB Ethernet hardware offloads
$RegistryTargets = @(
    # CPU Power Throttling & Foreground Thread Quantum
    @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling'; Name = 'PowerThrottlingOff'; Value = 1; Kind = 'DWord' }
    @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl'; Name = 'Win32PrioritySeparation'; Value = 38; Kind = 'DWord' }

    # MMCSS Game Scheduler
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name = 'SystemResponsiveness'; Value = 0; Kind = 'DWord' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name = 'NetworkThrottlingIndex'; Value = 0xffffffff; Kind = 'DWord' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name = 'GPU Priority'; Value = 8; Kind = 'DWord' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name = 'Priority'; Value = 6; Kind = 'DWord' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name = 'Scheduling Category'; Value = 'High'; Kind = 'String' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name = 'SFIO Priority'; Value = 'High'; Kind = 'String' }

    # NTFS & Boot Overhead
    @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'; Name = 'NtfsDisableLastAccessUpdate'; Value = 0x80000001; Kind = 'DWord' }
    @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'; Name = 'HiberbootEnabled'; Value = 0; Kind = 'DWord' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Serialize'; Name = 'StartupDelayInMSec'; Value = 0; Kind = 'DWord' }

    # Telemetry, Delivery Optimization & Edge Background
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; Name = 'DODownloadMode'; Value = 0; Kind = 'DWord' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name = 'AllowTelemetry'; Value = 0; Kind = 'DWord' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableWindowsConsumerFeatures'; Value = 1; Kind = 'DWord' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name = 'BackgroundModeEnabled'; Value = 0; Kind = 'DWord' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name = 'StartupBoostEnabled'; Value = 0; Kind = 'DWord' }

    # Fullscreen Optimizations & GameDVR
    @{ Path = 'HKCU:\Software\Microsoft\GameBar'; Name = 'AutoGameModeEnabled'; Value = 1; Kind = 'DWord' }
    @{ Path = 'HKCU:\Software\Microsoft\GameBar'; Name = 'AllowAutoGameMode'; Value = 1; Kind = 'DWord' }
    @{ Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_Enabled'; Value = 0; Kind = 'DWord' }
    @{ Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_FSEBehaviorMode'; Value = 2; Kind = 'DWord' }
    @{ Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_HonorUserFSEBehaviorMode'; Value = 1; Kind = 'DWord' }
    @{ Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_DXGIHonorFSEWindowsCompatible'; Value = 1; Kind = 'DWord' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'; Name = 'AppCaptureEnabled'; Value = 0; Kind = 'DWord' }

    # DWM / UI Overhead (saves iGPU/VRAM on Radeon 780M)
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Name = 'EnableTransparency'; Value = 0; Kind = 'DWord' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'; Name = 'VisualFXSetting'; Value = 2; Kind = 'DWord' }
    @{ Path = 'HKCU:\Control Panel\Desktop'; Name = 'MenuShowDelay'; Value = '0'; Kind = 'String' }
    @{ Path = 'HKCU:\Control Panel\Desktop\WindowMetrics'; Name = 'MinAnimate'; Value = '0'; Kind = 'String' }
)

# === Power Plan Targets (AC only) ===
$PowerTargets = @(
    @{ SubGroup = 'SUB_PROCESSOR'; Setting = 'CPMINCORES'; AC = 100 }
    @{ SubGroup = 'SUB_PROCESSOR'; Setting = 'PROCTHROTTLEMIN'; AC = 100 }
    @{ SubGroup = 'SUB_PROCESSOR'; Setting = 'PROCTHROTTLEMAX'; AC = 100 }
    @{ SubGroup = 'SUB_PROCESSOR'; Setting = 'PERFBOOSTMODE'; AC = 2 }
    @{ SubGroup = 'SUB_DISK'; Setting = 'DISKIDLE'; AC = 0 }
)

# === Safe Background Services to Disable ===
$ServiceTargets = @(
    'SysMain',
    'DiagTrack',
    'WSearch',
    'MapsBroker',
    'dmwappushservice',
    'RetailDemo',
    'DPS',
    'WdiSystemHost',
    'WdiServiceHost',
    'TrkWks',
    'Spooler',
    'WerSvc',
    'PcaSvc',
    'lfsvc',
    'SEMgrSvc',
    'wisvc',
    'WpnService'
)

# === Telemetry & Diagnostic Scheduled Tasks ===
$ScheduledTaskTargets = @(
    @{ TaskPath = '\Microsoft\Windows\Application Experience\'; TaskName = 'MareBackup' }
    @{ TaskPath = '\Microsoft\Windows\Application Experience\'; TaskName = 'Microsoft Compatibility Appraiser Exp' }
    @{ TaskPath = '\Microsoft\Windows\Application Experience\'; TaskName = 'SdbinstMergeDbTask' }
    @{ TaskPath = '\Microsoft\Windows\Application Experience\'; TaskName = 'StartupAppTask' }
    @{ TaskPath = '\Microsoft\Windows\Customer Experience Improvement Program\'; TaskName = 'Consolidator' }
    @{ TaskPath = '\Microsoft\Windows\Customer Experience Improvement Program\'; TaskName = 'UsbCeip' }
    @{ TaskPath = '\Microsoft\Windows\DiskDiagnostic\'; TaskName = 'Microsoft-Windows-DiskDiagnosticDataCollector' }
)

# === Non-Essential Startup Entries (only disabled if present) ===
$StartupRunPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$StartupNamesToDisable = @(
    'Opera Browser Assistant',
    'EADM'
)

$TurboSchemeGuid = '6fecc5ae-f350-48a5-b669-b472cb895ccf'

Write-Host '============================================================' -ForegroundColor Cyan
Write-Host '   ROG Ally Z1 Extreme - Gaming Optimizer (Reversible)      ' -ForegroundColor Cyan
Write-Host '============================================================' -ForegroundColor Cyan

# 1. Create System Restore Point FIRST
Write-Host "`n[1/6] Creating Windows System Restore Point..." -ForegroundColor Green
try {
    Enable-ComputerRestore -Drive 'C:\' -ErrorAction SilentlyContinue
    $srFreqKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    Set-ItemProperty -LiteralPath $srFreqKey -Name 'SystemRestorePointCreationFrequency' -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
    Checkpoint-Computer -Description 'Before ROG Ally Z1E Optimization' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
    Write-Host '  [OK] Restore point "Before ROG Ally Z1E Optimization" created.' -ForegroundColor Green
} catch {
    Write-Host "  [!] Failed to create restore point: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host '  [!] Aborting BEFORE making any changes.' -ForegroundColor Yellow
    Read-Host 'Press Enter to exit'
    exit 1
}

# 2. Incremental Backup (preserves existing originals)
Write-Host "`n[2/6] Backing up original settings..." -ForegroundColor Green
if (-not (Test-Path -LiteralPath $BackupDir)) {
    New-Item -Path $BackupDir -ItemType Directory -Force | Out-Null
}

if (Test-Path -LiteralPath $BackupJsonPath) {
    $backup = Get-Content -LiteralPath $BackupJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Write-Host "  [i] Loaded existing backup from $($backup.CreatedAt)." -ForegroundColor Yellow
} else {
    $activeSchemeLine = (powercfg /getactivescheme) -join ' '
    $activeSchemeGuid = $null
    if ($activeSchemeLine -match '([0-9a-fA-F-]{36})') { $activeSchemeGuid = $Matches[1] }

    $backup = [PSCustomObject]@{
        CreatedAt            = (Get-Date).ToString('o')
        Device               = 'rog-ally-z1-extreme'
        ActivePowerPlanGuid  = $activeSchemeGuid
        PowerSettings        = @()
        Registry             = @()
        StartupRunEntries    = @()
        Services             = @()
        ScheduledTasks       = @()
    }
}

Ensure-BackupProperty -BackupObject $backup -Name 'PowerSettings' -DefaultValue @()
Ensure-BackupProperty -BackupObject $backup -Name 'Registry' -DefaultValue @()
Ensure-BackupProperty -BackupObject $backup -Name 'StartupRunEntries' -DefaultValue @()
Ensure-BackupProperty -BackupObject $backup -Name 'Services' -DefaultValue @()
Ensure-BackupProperty -BackupObject $backup -Name 'ScheduledTasks' -DefaultValue @()

$added = 0

$regList = ConvertTo-List $backup.Registry
foreach ($t in $RegistryTargets) {
    if ($null -eq ($regList | Where-Object { $_.Path -eq $t.Path -and $_.Name -eq $t.Name } | Select-Object -First 1)) {
        $regList.Add((Get-RegistryBackupEntry -Path $t.Path -Name $t.Name))
        $added++
    }
}
$backup.Registry = $regList.ToArray()

$startupList = ConvertTo-List $backup.StartupRunEntries
foreach ($name in $StartupNamesToDisable) {
    if ($null -eq ($startupList | Where-Object { $_.Path -eq $StartupRunPath -and $_.Name -eq $name } | Select-Object -First 1)) {
        $startupList.Add((Get-RegistryBackupEntry -Path $StartupRunPath -Name $name))
        $added++
    }
}
$backup.StartupRunEntries = $startupList.ToArray()

$svcList = ConvertTo-List $backup.Services
foreach ($svcName in $ServiceTargets) {
    if ($null -eq ($svcList | Where-Object { $_.Name -eq $svcName } | Select-Object -First 1)) {
        $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
        if ($null -ne $svc) {
            $svcList.Add([PSCustomObject]@{
                Name      = $svc.Name
                StartType = $svc.StartType.ToString()
                Status    = $svc.Status.ToString()
            })
            $added++
        }
    }
}
$backup.Services = $svcList.ToArray()

$pwrList = ConvertTo-List $backup.PowerSettings
foreach ($pt in $PowerTargets) {
    if ($null -eq ($pwrList | Where-Object { $_.SubGroup -eq $pt.SubGroup -and $_.Setting -eq $pt.Setting } | Select-Object -First 1)) {
        $pwrList.Add((Get-PowerSettingIndex -SubGroup $pt.SubGroup -Setting $pt.Setting))
        $added++
    }
}
$backup.PowerSettings = $pwrList.ToArray()

$taskList = ConvertTo-List $backup.ScheduledTasks
foreach ($tt in $ScheduledTaskTargets) {
    if ($null -eq ($taskList | Where-Object { $_.TaskPath -eq $tt.TaskPath -and $_.TaskName -eq $tt.TaskName } | Select-Object -First 1)) {
        $task = Get-ScheduledTask -TaskPath $tt.TaskPath -TaskName $tt.TaskName -ErrorAction SilentlyContinue
        if ($null -ne $task) {
            $taskList.Add([PSCustomObject]@{
                TaskPath = $task.TaskPath
                TaskName = $task.TaskName
                State    = $task.State.ToString()
            })
            $added++
        }
    }
}
$backup.ScheduledTasks = $taskList.ToArray()

$backup | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $BackupJsonPath -Encoding UTF8
Write-Host "  [OK] Backup saved to $BackupJsonPath (+$added new entries)." -ForegroundColor Green

# 3. Registry Optimizations
Write-Host "`n[3/6] Applying scheduler, power throttling, policy & DWM tweaks..." -ForegroundColor Green
foreach ($t in $RegistryTargets) {
    if (Test-RegistryValueMatches -Path $t.Path -Name $t.Name -TargetValue $t.Value -Kind $t.Kind) {
        Write-Host "  [SKIP] $($t.Name) already optimized." -ForegroundColor DarkGray
    } else {
        try {
            Set-RegistryTargetValue -Path $t.Path -Name $t.Name -Value $t.Value -Kind $t.Kind
            Write-Host "  [OK] $($t.Name) -> $($t.Value)"
        } catch {
            Write-Host "  [WARN] Skipped $($t.Name) (protected): $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
}

# 4. Turbo Power Plan (AC)
Write-Host "`n[4/6] Applying Turbo power plan & AC CPU/NVMe settings..." -ForegroundColor Green
$activeLine = (powercfg /getactivescheme) -join ' '
$schemes = (powercfg /list) -join "`n"
if ($schemes -match [regex]::Escape($TurboSchemeGuid)) {
    if ($activeLine -match [regex]::Escape($TurboSchemeGuid)) {
        Write-Host '  [SKIP] Active power plan is already Turbo.' -ForegroundColor DarkGray
    } else {
        powercfg /setactive $TurboSchemeGuid | Out-Null
        Write-Host '  [OK] Active power plan -> Turbo'
    }
}
$powerChanged = $false
foreach ($pt in $PowerTargets) {
    $cur = Get-PowerSettingIndex -SubGroup $pt.SubGroup -Setting $pt.Setting
    if ($null -ne $cur.AC -and $cur.AC -eq [uint32]$pt.AC) {
        Write-Host "  [SKIP] Power $($pt.Setting) (AC) already $($pt.AC)." -ForegroundColor DarkGray
    } else {
        try {
            powercfg /setacvalueindex SCHEME_CURRENT $pt.SubGroup $pt.Setting $pt.AC | Out-Null
            Write-Host "  [OK] Power $($pt.Setting) (AC) -> $($pt.AC)"
            $powerChanged = $true
        } catch {
            Write-Host "  [WARN] Skipped power $($pt.Setting): $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
}
if ($powerChanged) { powercfg /setactive SCHEME_CURRENT | Out-Null }

# 5. Services & Scheduled Tasks
Write-Host "`n[5/6] Disabling non-essential background services & tasks..." -ForegroundColor Green
foreach ($svcName in $ServiceTargets) {
    $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
    if ($null -eq $svc) { continue }
    if ($svc.StartType -eq 'Disabled' -and $svc.Status -eq 'Stopped') {
        Write-Host "  [SKIP] Service $svcName already Disabled." -ForegroundColor DarkGray
    } else {
        Stop-Service -Name $svcName -Force -ErrorAction SilentlyContinue
        Set-Service -Name $svcName -StartupType Disabled -ErrorAction SilentlyContinue
        Write-Host "  [OK] Service $svcName -> Disabled"
    }
}
foreach ($tt in $ScheduledTaskTargets) {
    $task = Get-ScheduledTask -TaskPath $tt.TaskPath -TaskName $tt.TaskName -ErrorAction SilentlyContinue
    if ($null -eq $task) { continue }
    if ($task.State -eq 'Disabled') {
        Write-Host "  [SKIP] Task $($tt.TaskName) already Disabled." -ForegroundColor DarkGray
    } else {
        try {
            Disable-ScheduledTask -TaskPath $tt.TaskPath -TaskName $tt.TaskName -ErrorAction Stop | Out-Null
            Write-Host "  [OK] Task $($tt.TaskName) -> Disabled"
        } catch {
            Write-Host "  [WARN] Skipped task $($tt.TaskName) (protected): $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
}

# 6. Startup Apps & DNS Flush
Write-Host "`n[6/6] Disabling heavy startup entries & flushing DNS..." -ForegroundColor Green
foreach ($name in $StartupNamesToDisable) {
    $entry = Get-Item -LiteralPath $StartupRunPath -ErrorAction SilentlyContinue
    if ($null -ne $entry -and ($entry.GetValueNames() -contains $name)) {
        Remove-ItemProperty -LiteralPath $StartupRunPath -Name $name -Force -ErrorAction SilentlyContinue
        Write-Host "  [OK] Disabled startup entry: $name"
    } else {
        Write-Host "  [SKIP] Startup entry $name already disabled." -ForegroundColor DarkGray
    }
}
ipconfig /flushdns | Out-Null
Write-Host '  [OK] Flushed DNS resolver cache.'

Write-Host "`n============================================================" -ForegroundColor Cyan
Write-Host '  Done! Reboot your ROG Ally to apply all optimizations.    ' -ForegroundColor Cyan
Write-Host '  To undo everything anytime, run uninstaller.exe.          ' -ForegroundColor Yellow
Write-Host '============================================================' -ForegroundColor Cyan
Read-Host 'Press Enter to exit'
