[CmdletBinding()]
param(
    [string] $DesktopPath = [Environment]::GetFolderPath('Desktop'),
    [string] $DestinationDirectory = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Start11 Tools\Desktop Items'),
    [string] $RegistryRoot = 'HKCU:\Software\Stardock\Start8\Start8.ini',
    [string] $OrganizerShortcutName = '整理桌面到Start11.lnk',
    [switch] $NoPrompt,
    [switch] $SkipBackup
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'DesktopToStart11.psm1') -Force

$stateDirectory = Join-Path $env:LOCALAPPDATA 'DesktopToStart11'
$logPath = Join-Path $stateDirectory 'organizer.log'
$mutex = $null
$mutexAcquired = $false

function Write-OrganizerLog {
    param([string] $Message)
    New-Item -ItemType Directory -Path $stateDirectory -Force | Out-Null
    Add-Content -LiteralPath $logPath -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f [DateTime]::Now, $Message) -Encoding UTF8
}

function Show-OrganizerMessage {
    param([string] $Message, [bool] $IsError = $false)
    if ($NoPrompt) { return }
    Add-Type -AssemblyName System.Windows.Forms
    $icon = if ($IsError) { [Windows.Forms.MessageBoxIcon]::Error } else { [Windows.Forms.MessageBoxIcon]::Information }
    [Windows.Forms.MessageBox]::Show($Message, '整理桌面到 Start11', 'OK', $icon) | Out-Null
}

function Get-NumericRegistryProperties {
    param([Parameter(Mandatory)] [string] $Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    $key = Get-Item -LiteralPath $Path
    @(
        $key.GetValueNames() |
            Where-Object { $_ -match '^\d+$' } |
            Sort-Object { [int]$_ } |
            ForEach-Object {
                [pscustomobject]@{
                    Name = $_
                    Value = $key.GetValue($_, $null, 'DoNotExpandEnvironmentNames')
                }
            }
    )
}

function Get-RegistrySnapshot {
    param([Parameter(Mandatory)] [string] $ContentsRoot)
    $snapshot = @()
    if (-not (Test-Path -LiteralPath $ContentsRoot)) { return $snapshot }
    foreach ($key in Get-ChildItem -LiteralPath $ContentsRoot) {
        $values = @{}
        foreach ($property in Get-NumericRegistryProperties -Path $key.PSPath) {
            $values[$property.Name] = [string]$property.Value
        }
        $snapshot += [pscustomobject]@{ Path = $key.PSPath; Values = $values }
    }
    $snapshot
}

function Restore-RegistrySnapshot {
    param([object[]] $Snapshot)
    foreach ($key in $Snapshot) {
        New-Item -Path $key.Path -Force | Out-Null
        foreach ($property in Get-NumericRegistryProperties -Path $key.Path) {
            Remove-ItemProperty -LiteralPath $key.Path -Name $property.Name -ErrorAction SilentlyContinue
        }
        foreach ($name in $key.Values.Keys) {
            New-ItemProperty -LiteralPath $key.Path -Name $name -Value $key.Values[$name] -PropertyType String -Force | Out-Null
        }
    }
}

function Backup-Start11Registry {
    if ($SkipBackup) { return $null }
    if (-not $RegistryRoot.StartsWith('HKCU:\', [StringComparison]::OrdinalIgnoreCase)) {
        throw "无法备份非 HKCU 注册表路径：$RegistryRoot"
    }

    $backupDirectory = Join-Path $stateDirectory 'Backups'
    New-Item -ItemType Directory -Path $backupDirectory -Force | Out-Null
    $backupPath = Join-Path $backupDirectory ('Start11-{0:yyyyMMdd-HHmmss-fff}.reg' -f [DateTime]::Now)
    $nativePath = 'HKEY_CURRENT_USER\' + $RegistryRoot.Substring(6)
    & reg.exe export $nativePath $backupPath /y | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $backupPath)) {
        throw 'Start11 注册表备份失败，已停止整理。'
    }
    $backupPath
}

function Send-Start11Refresh {
    if (-not $RegistryRoot.StartsWith('HKCU:\Software\Stardock\Start8', [StringComparison]::OrdinalIgnoreCase)) { return }
    if (-not ('DesktopToStart11.NativeMethods' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace DesktopToStart11 {
    public static class NativeMethods {
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern uint RegisterWindowMessage(string lpString);
        [DllImport("user32.dll", SetLastError = true)]
        public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, IntPtr lParam, uint flags, uint timeout, out UIntPtr result);
        [DllImport("shell32.dll")]
        public static extern void SHChangeNotify(uint eventId, uint flags, IntPtr item1, IntPtr item2);
    }
}
'@
    }

    $message = [DesktopToStart11.NativeMethods]::RegisterWindowMessage('S11_ForceReload')
    $result = [UIntPtr]::Zero
    [DesktopToStart11.NativeMethods]::SendMessageTimeout([IntPtr]0xffff, $message, [UIntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$result) | Out-Null
    [DesktopToStart11.NativeMethods]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
}

try {
    $mutex = New-Object Threading.Mutex($false, 'Local\DesktopToStart11.Organizer')
    $mutexAcquired = $mutex.WaitOne(0)
    if (-not $mutexAcquired) { throw '整理程序已经在运行，请稍后再试。' }

    $groupsKey = Join-Path $RegistryRoot 'Groups11'
    $contentsRoot = Join-Path $RegistryRoot 'GroupContents11'
    if (-not (Test-Path -LiteralPath $groupsKey)) {
        throw '未找到 Start11 的 Windows 11 分组配置。请先打开 Start11，并确认使用支持分组的菜单样式。'
    }

    $groupValues = @(Get-NumericRegistryProperties -Path $groupsKey | ForEach-Object { [string]$_.Value })
    $targetGroupName = '不常用'
    $toolsGroupId = Find-Start11GroupId -GroupValues $groupValues -GroupName $targetGroupName
    if ([string]::IsNullOrWhiteSpace($toolsGroupId)) {
        $targetGroupName = 'Tools'
        $toolsGroupId = Find-Start11GroupId -GroupValues $groupValues -GroupName $targetGroupName
    }
    if ([string]::IsNullOrWhiteSpace($toolsGroupId)) {
        throw '未找到名为“不常用”或 Tools 的 Start11 分组。请先创建其中一个分组。'
    }

    $toolsKey = Join-Path $contentsRoot $toolsGroupId
    if (-not (Test-Path -LiteralPath $toolsKey)) {
        New-Item -Path $toolsKey | Out-Null
    }
    $candidates = @(Get-DesktopCandidate -DesktopPath $DesktopPath -OrganizerShortcutName $OrganizerShortcutName)
    if ($candidates.Count -eq 0) {
        Write-OrganizerLog 'No desktop items found; no changes made.'
        Show-OrganizerMessage ("桌面没有需要整理的新内容。{0} 分组未产生重复项。" -f $targetGroupName)
        return
    }

    New-Item -ItemType Directory -Path $DestinationDirectory -Force | Out-Null
    $backupPath = Backup-Start11Registry
    $snapshot = @(Get-RegistrySnapshot -ContentsRoot $contentsRoot)
    $moves = New-Object Collections.Generic.List[object]

    try {
        foreach ($item in $candidates) {
            $destinationPath = Get-AvailableDestinationPath -DestinationDirectory $DestinationDirectory -Name $item.Name -Directory:$item.PSIsContainer
            Move-Item -LiteralPath $item.FullName -Destination $destinationPath -ErrorAction Stop
            $moves.Add([pscustomobject]@{ OldPath = $item.FullName; NewPath = $destinationPath })
        }

        foreach ($groupKey in Get-ChildItem -LiteralPath $contentsRoot) {
            foreach ($property in Get-NumericRegistryProperties -Path $groupKey.PSPath) {
                $updated = [string]$property.Value
                foreach ($move in $moves) {
                    $updated = Update-Start11PinPath -Value $updated -OldRoot $move.OldPath -NewRoot $move.NewPath
                }
                if ($updated -cne [string]$property.Value) {
                    Set-ItemProperty -LiteralPath $groupKey.PSPath -Name $property.Name -Value $updated
                }
            }
        }

        foreach ($move in $moves) {
            $currentProperties = @(Get-NumericRegistryProperties -Path $toolsKey)
            $currentValues = @($currentProperties | ForEach-Object { [string]$_.Value })
            Write-Verbose ("Tools pins before adding {0}: {1}" -f $move.NewPath, $currentProperties.Count)
            $alreadyPinned = $false
            foreach ($value in $currentValues) {
                if (Test-EquivalentPinPath -Left (Get-Start11PinPath -Value $value) -Right $move.NewPath) {
                    $alreadyPinned = $true
                    break
                }
            }
            if ($alreadyPinned) { continue }

            $slot = Get-NextStart11Slot -Values $currentValues -ColumnCount 6
            $nextName = if ($currentProperties.Count -eq 0) { 0 } else { 1 + (($currentProperties | ForEach-Object { [int]$_.Name } | Measure-Object -Maximum).Maximum) }
            $pinValue = New-Start11PinValue -Path $move.NewPath -Column $slot.Column -Row $slot.Row -Order $slot.Order
            New-ItemProperty -LiteralPath $toolsKey -Name ([string]$nextName) -Value $pinValue -PropertyType String -Force | Out-Null
            Write-Verbose ("Added Tools pin value {0}" -f $nextName)
        }
    }
    catch {
        Restore-RegistrySnapshot -Snapshot $snapshot
        for ($index = $moves.Count - 1; $index -ge 0; $index--) {
            $move = $moves[$index]
            if ((Test-Path -LiteralPath $move.NewPath) -and -not (Test-Path -LiteralPath $move.OldPath)) {
                Move-Item -LiteralPath $move.NewPath -Destination $move.OldPath -ErrorAction SilentlyContinue
            }
        }
        throw
    }

    Send-Start11Refresh
    $backupText = if ($backupPath) { "`nStart11 备份：$backupPath" } else { '' }
    Write-OrganizerLog ("Moved {0} item(s) to {1}; Tools group {2}." -f $moves.Count, $DestinationDirectory, $toolsGroupId)
    Show-OrganizerMessage ("已整理 {0} 项到 Start11 的{3}分组。`n存放位置：{1}{2}" -f $moves.Count, $DestinationDirectory, $backupText, $targetGroupName)
}
catch {
    $message = $_.Exception.Message
    try { Write-OrganizerLog ("ERROR: $message") } catch { }
    Show-OrganizerMessage $message $true
    if ($NoPrompt) { throw }
}
finally {
    if ($mutexAcquired -and $mutex) { $mutex.ReleaseMutex() | Out-Null }
    if ($mutex) { $mutex.Dispose() }
}
