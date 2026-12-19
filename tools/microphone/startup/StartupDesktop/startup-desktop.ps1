[CmdletBinding(DefaultParameterSetName='Logon')]
param(
    [Parameter(Mandatory,ParameterSetName='Logon')]
    [ValidateRange(1,[long]::MaxValue)]
    [long]$InstalledUtcTicks,
    [Parameter(Mandatory,ParameterSetName='Preview')]
    [switch]$Preview,
    [Parameter(Mandatory,ParameterSetName='Preview')]
    [string]$PreviewDirectory
)
$ErrorActionPreference = 'Stop'
$stateRoot = if ($Preview) { $PreviewDirectory } else { Join-Path $env:LOCALAPPDATA 'Codex\StartupDesktop' }
[void][IO.Directory]::CreateDirectory($stateRoot)
$eventsPath = Join-Path $stateRoot 'events.jsonl'
$popupSeconds = 30
$officeDelaySeconds = if ($Preview) { 5 } else { 30 }
$betweenPopupsSeconds = 60

function Write-RunEvent([string]$Action, [string]$Detail = '') {
    $entry = [ordered]@{ time = [DateTimeOffset]::Now.ToString('o'); action = $Action; preview = [bool]$Preview; detail = $Detail }
    [IO.File]::AppendAllText($eventsPath, (ConvertTo-Json -InputObject $entry -Compress) + [Environment]::NewLine)
}

function Get-BootTime {
    $event = Get-WinEvent -FilterHashtable @{
        LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Boot'; Id = 27
    } -MaxEvents 1 -ErrorAction SilentlyContinue
    if ($event -and $event.TimeCreated) { return $event.TimeCreated.ToUniversalTime() }
    return (Get-CimInstance -ClassName Win32_OperatingSystem).LastBootUpTime.ToUniversalTime()
}

function Wait-Until([datetime]$Time) {
    $remaining = [Math]::Ceiling(($Time - [DateTime]::UtcNow).TotalMilliseconds)
    if ($remaining -gt 0) { Start-Sleep -Milliseconds ([int]$remaining) }
}

function Read-OfficeResult {
    if ($Preview) { return '办公模式已开启。（预览）' }
    if ($null -eq $script:officeProcess) { return '无法启动机械革命控制中心的模式切换。' }
    if (-not $script:officeProcess.HasExited) { return '正在切换到办公模式…' }
    if ($null -eq $script:officeExitCode) {
        $script:officeExitCode = $script:officeProcess.ExitCode
        Write-RunEvent 'office-result' ([string]$script:officeExitCode)
    }
    if ($script:officeExitCode -eq 0) { return '办公模式已开启，一键强冷已关闭。' }
    return '未能确认办公模式已开启。'
}

function Get-ModeCyclePath {
    return (Join-Path (Split-Path -Parent $PSScriptRoot) 'ModeCycle\RemoteModeCycle.exe')
}

function Request-BerserkMode($button) {
    if ($script:berserkStarted) { return }
    $script:berserkStarted = $true
    $script:berserkQueued = $true
    $button.Enabled = $false
    $button.Text = '切换中…'
    $script:body.Text = '正在切换到狂暴模式…'
    Write-RunEvent 'berserk-click'
}

function Show-StartupPrompt([bool]$IsClosePrompt) {
    $kind = if ($IsClosePrompt) { 'close' } else { 'office' }
    if (-not [StartupDesktopNative]::IsInputDesktop()) {
        Write-RunEvent "$kind-skipped" 'Desktop cannot receive input'
        return 'unavailable'
    }

    $script:promptIsClose = $IsClosePrompt
    $script:promptDecision = 'cancelled'
    $script:promptClock = [Diagnostics.Stopwatch]::new()
    $script:lastPromptTick = 0.0
    $script:berserkStarted = $false
    $script:berserkQueued = $false
    $script:berserkDone = $false
    $script:berserkProcess = $null
    $script:berserkCloseAt = -1.0
    $script:form = New-Object Windows.Forms.Form
    $script:form.Text = if ($IsClosePrompt) { '关闭全部标签提醒' } else { '办公模式提醒' }
    if ($Preview) { $script:form.Text += '（预览）' }
    $script:form.ClientSize = New-Object Drawing.Size(520,240)
    $script:form.StartPosition = 'CenterScreen'
    $script:form.FormBorderStyle = 'FixedDialog'
    $script:form.MaximizeBox = $false
    $script:form.MinimizeBox = $false
    $script:form.TopMost = $true
    $script:form.ShowIcon = $false
    $script:form.Font = New-Object Drawing.Font('Microsoft YaHei UI',10)
    $script:form.BackColor = [Drawing.Color]::White
    $script:form.AutoScaleMode = 'Dpi'

    $script:body = New-Object Windows.Forms.Label
    $script:body.Location = New-Object Drawing.Point(24,20)
    $script:body.Size = New-Object Drawing.Size(472,70)
    $script:body.Text = if ($IsClosePrompt) {
        '倒计时结束后，将关掉全部标签内容。' + [Environment]::NewLine + '如果要保留，请点击下方按钮取消。'
    } else {
        '倒计时结束后自动进入安静模式（办公模式）。' + [Environment]::NewLine + '想直接切狂暴模式，就点右下角的按钮。'
    }
    $script:form.Controls.Add($script:body)

    $script:countdown = New-Object Windows.Forms.Label
    $script:countdown.Location = New-Object Drawing.Point(24,102)
    $script:countdown.Size = New-Object Drawing.Size(472,42)
    $script:countdown.Font = New-Object Drawing.Font('Microsoft YaHei UI',18,[Drawing.FontStyle]::Bold)
    $script:countdown.Text = '剩余 00:30'
    $script:form.Controls.Add($script:countdown)

    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = if ($IsClosePrompt) { '取消关闭' } else { '狂暴模式' }
    $cancel.AccessibleName = $cancel.Text
    $cancel.Location = New-Object Drawing.Point(270,150)
    $cancel.Size = New-Object Drawing.Size(226,44)
    $cancel.BackColor = [Drawing.Color]::FromArgb(37,99,235)
    $cancel.ForeColor = [Drawing.Color]::White
    $cancel.FlatStyle = 'Flat'
    $cancel.FlatAppearance.BorderSize = 0
    $script:cancelButton = $cancel
    $cancel.Add_Click({
        if ($script:promptIsClose) { $script:form.Close(); return }
        Request-BerserkMode $script:cancelButton
    })
    $script:form.Controls.Add($cancel)
    if ($IsClosePrompt) {
        $script:form.AcceptButton = $cancel
        $script:form.CancelButton = $cancel
    }

    $footer = New-Object Windows.Forms.Label
    $footer.Location = New-Object Drawing.Point(24,205)
    $footer.Size = New-Object Drawing.Size(472,25)
    $footer.ForeColor = [Drawing.Color]::DimGray
    $footer.Text = if ($IsClosePrompt) {
        '只取消本次。关闭弹窗或按 Esc 也会取消。'
    } else { '不按就等倒计时结束，自动进入安静模式。' }
    $script:form.Controls.Add($footer)

    $script:timer = New-Object Windows.Forms.Timer
    $script:timer.Interval = 200
    $script:timer.Add_Tick({
        $elapsed = $script:promptClock.Elapsed.TotalSeconds
        if ($elapsed - $script:lastPromptTick -gt 5 -or
            -not [StartupDesktopNative]::CanSeePrompt($script:form.Handle)) {
            $script:promptDecision = 'interrupted'
            $script:form.Close()
            return
        }
        $script:lastPromptTick = $elapsed
        if (-not $script:promptIsClose -and $script:berserkQueued -and $null -eq $script:berserkProcess) {
            if ($null -eq $script:officeProcess -or $script:officeProcess.HasExited) {
                $script:berserkQueued = $false
                try {
                    $script:berserkProcess = Start-Process -FilePath (Get-ModeCyclePath) -ArgumentList @('--set','狂暴') -PassThru -WindowStyle Hidden
                    Write-RunEvent 'berserk-intent'
                } catch {
                    $script:body.Text = '无法启动狂暴模式切换。'
                    Write-RunEvent 'berserk-launch-failed' $_.Exception.GetType().Name
                    $script:cancelButton.Enabled = $true
                }
            } else {
                $script:body.Text = '正在切办公模式，稍后自动切狂暴模式…'
            }
        }
        if ($null -ne $script:berserkProcess -and -not $script:berserkDone -and $script:berserkProcess.HasExited) {
            $script:berserkDone = $true
            $code = $script:berserkProcess.ExitCode
            Write-RunEvent 'berserk-result' ([string]$code)
            $script:body.Text = if ($code -eq 0) { '狂暴模式已开启。' } else { '未能确认狂暴模式已开启。' }
            $script:cancelButton.Text = '狂暴模式'
            if ($code -eq 0) { $script:berserkCloseAt = $elapsed + 2.5 }
        }
        if ($script:berserkCloseAt -gt 0 -and $elapsed -ge $script:berserkCloseAt) {
            $script:promptDecision = 'berserk'
            $script:form.Close()
            return
        }
        $seconds = [Math]::Max(0,[int][Math]::Ceiling($popupSeconds - $elapsed))
        $script:countdown.Text = ('剩余 00:{0:00}' -f $seconds)
        if ($seconds -eq 0) {
            $script:promptDecision = 'deadline'
            $script:form.Close()
        }
    })
    $script:form.Add_Shown({
        if (-not [StartupDesktopNative]::ShowPrompt($script:form.Handle)) {
            $script:promptDecision = 'interrupted'
            $script:form.Close()
            return
        }
        $script:form.Activate()
        $script:promptClock.Start()
        $script:timer.Start()
    })
    try {
        Write-RunEvent "$kind-opened"
        [void]$script:form.ShowDialog()
    } finally {
        $script:timer.Dispose()
        if ($script:berserkProcess) { $script:berserkProcess.Dispose() }
        $script:form.Dispose()
    }
    Write-RunEvent "$kind-$($script:promptDecision)" $script:promptClock.Elapsed.TotalSeconds.ToString('F3')
    return $script:promptDecision
}

$mutexName = if ($Preview) { 'Local\CodexStartupDesktopPreview' } else { 'Local\CodexStartupDesktop' }
$mutex = [Threading.Mutex]::new($false,$mutexName)
$owned = $false
try {
    try { $owned = $mutex.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { $owned = $true }
    if (-not $owned) { Write-RunEvent 'duplicate-skipped'; return }

    if ($Preview) {
        $boot = [DateTime]::UtcNow
    } else {
        $boot = Get-BootTime
        if ($boot.Ticks -le $InstalledUtcTicks) { Write-RunEvent 'installation-boot-skipped'; return }
        if ($boot -gt [DateTime]::UtcNow) { throw 'Boot time is in the future' }
        $stamp = Join-Path $stateRoot 'last-boot.txt'
        if ((Test-Path -LiteralPath $stamp) -and [IO.File]::ReadAllText($stamp) -eq [string]$boot.Ticks) {
            Write-RunEvent 'boot-already-handled'
            return
        }
        $nextStamp = $stamp + '.new'
        [IO.File]::WriteAllText($nextStamp, [string]$boot.Ticks)
        if (Test-Path -LiteralPath $stamp) { [IO.File]::Replace($nextStamp,$stamp,$stamp+'.previous') }
        else { [IO.File]::Move($nextStamp,$stamp) }
    }
    Write-RunEvent 'start' $boot.ToString('o')

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class StartupDesktopNative {
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] static extern IntPtr GetThreadDesktop(uint threadId);
    [DllImport("user32.dll", EntryPoint="GetUserObjectInformationW")]
    static extern bool GetUserObjectInformation(IntPtr handle, int index, out int value, int bytes, out int needed);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out int value, int bytes);

    public static bool IsInputDesktop() {
        int receivesInput, needed;
        return GetUserObjectInformation(GetThreadDesktop(GetCurrentThreadId()), 6, out receivesInput, 4, out needed)
            && receivesInput != 0;
    }

    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr window, int command);

    public static bool ShowPrompt(IntPtr window) {
        if (!IsInputDesktop()) return false;
        // STARTF_USESHOWWINDOW may hide the first window of a hidden process.
        if (!IsWindowVisible(window)) ShowWindow(window, 5);
        return CanSeePrompt(window);
    }

    public static bool CanSeePrompt(IntPtr window) {
        int cloaked;
        return IsInputDesktop() && IsWindowVisible(window)
            && DwmGetWindowAttribute(window, 14, out cloaked, 4) == 0 && cloaked == 0;
    }

    delegate bool EnumWindowProc(IntPtr window, IntPtr parameter);
    [DllImport("user32.dll", SetLastError=true)] static extern bool EnumWindows(EnumWindowProc callback, IntPtr parameter);
    [DllImport("user32.dll")] static extern int GetWindowLongW(IntPtr window, int index);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr window, uint command);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassNameW(IntPtr window, StringBuilder name, int size);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr window);
    [DllImport("user32.dll", SetLastError=true)] static extern bool PostMessageW(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", EntryPoint="GetUserObjectInformationW", CharSet=CharSet.Unicode)]
    static extern bool GetDesktopName(IntPtr desktop, int index, StringBuilder name, int bytes, out int needed);
    [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr OpenProcess(uint access, bool inherit, uint processId);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern bool QueryFullProcessImageNameW(IntPtr process, uint flags, StringBuilder name, ref int size);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);

    public static bool TaskbarCandidate(bool visible, bool cloaked, uint style, uint extended, bool owned, bool shell) {
        // Same rules as sayall_windows::desktop_actions::taskbar_candidate.
        return visible && !cloaked && !shell
            && (style & (0x08000000u | 0x40000000u)) == 0
            && (extended & 0x00000080u) == 0
            && ((extended & 0x08000000u) == 0 || (extended & 0x00040000u) != 0)
            && (!owned || (extended & 0x00040000u) != 0);
    }

    public static bool ShouldCloseProcess(string name) {
        // Unknown identity is skipped rather than risking a protected process.
        return !String.IsNullOrEmpty(name)
            && !String.Equals(name, "Alma.exe", StringComparison.OrdinalIgnoreCase)
            && !String.Equals(name, "alma-server.exe", StringComparison.OrdinalIgnoreCase)
            && !String.Equals(name, "magpie-windows-amd64.exe", StringComparison.OrdinalIgnoreCase);
    }

    static string ProcessName(uint processId) {
        IntPtr process = OpenProcess(0x1000, false, processId);
        if (process == IntPtr.Zero) return null;
        try {
            int size = 32768;
            var name = new StringBuilder(size);
            return QueryFullProcessImageNameW(process, 0, name, ref size)
                ? System.IO.Path.GetFileName(name.ToString()) : null;
        } finally { CloseHandle(process); }
    }

    public sealed class CloseTarget {
        public IntPtr Window;
        public uint ProcessId;
        public string ProcessName;
        public bool WouldClose;
    }

    public static List<CloseTarget> CollectCloseTargets() {
        var desktop = new StringBuilder(256);
        int needed;
        if (!GetDesktopName(GetThreadDesktop(GetCurrentThreadId()), 2, desktop, desktop.Capacity * 2, out needed)
            || desktop.ToString() != "Default") throw new InvalidOperationException("Expected Default desktop");
        var targets = new List<CloseTarget>();
        if (!EnumWindows(delegate(IntPtr window, IntPtr parameter) {
            uint style = unchecked((uint)GetWindowLongW(window, -16));
            uint extended = unchecked((uint)GetWindowLongW(window, -20));
            int cloaked = 0;
            DwmGetWindowAttribute(window, 14, out cloaked, 4);
            var name = new StringBuilder(256);
            GetClassNameW(window, name, name.Capacity);
            string cls = name.ToString();
            bool shell = cls == "Progman" || cls == "WorkerW" || cls == "Shell_TrayWnd" || cls == "Shell_SecondaryTrayWnd";
            if (TaskbarCandidate(IsWindowVisible(window), cloaked != 0, style, extended,
                GetWindow(window, 4) != IntPtr.Zero, shell)) {
                uint processId;
                GetWindowThreadProcessId(window, out processId);
                string processName = ProcessName(processId);
                targets.Add(new CloseTarget { Window = window, ProcessId = processId,
                    ProcessName = processName, WouldClose = ShouldCloseProcess(processName) });
            }
            return true;
        }, IntPtr.Zero)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        return targets;
    }

    public static int CloseTaskbarWindows() {
        int failed = 0;
        foreach (var target in CollectCloseTargets()) {
            if (!target.WouldClose) continue;
            uint processId;
            GetWindowThreadProcessId(target.Window, out processId);
            // Recheck window identity and the exclusion immediately before WM_CLOSE; never kill.
            if (IsWindow(target.Window) && processId == target.ProcessId
                && ShouldCloseProcess(ProcessName(processId))
                && !PostMessageW(target.Window, 0x0010, IntPtr.Zero, IntPtr.Zero)) failed++;
        }
        return failed == 0 ? 0 : 1;
    }
}
'@
    [Windows.Forms.Application]::EnableVisualStyles()

    Wait-Until $boot.AddSeconds($officeDelaySeconds)
    $firstStarted = [DateTime]::UtcNow
    [void](Show-StartupPrompt $false)

    if ($script:berserkStarted) {
        Write-RunEvent 'office-skipped' 'berserk requested from prompt'
    } else {
        Write-RunEvent 'office-intent' 'countdown finished without berserk'
        $modeExe = Get-ModeCyclePath
        try {
            $script:officeProcess = Start-Process -FilePath $modeExe -ArgumentList @('--quiet-office') -PassThru -WindowStyle Hidden
        } catch { Write-RunEvent 'office-launch-failed' $_.Exception.GetType().Name }
    }

    Wait-Until $firstStarted.AddSeconds($betweenPopupsSeconds)
    [void](Read-OfficeResult)
    $decision = Show-StartupPrompt $true
    if ($decision -ne 'deadline') { return }
    if ($Preview) { Write-RunEvent 'preview-would-close'; return }
    if (-not [StartupDesktopNative]::IsInputDesktop()) { Write-RunEvent 'close-skipped' 'Desktop cannot receive input'; return }

    Write-RunEvent 'close-request-intent'
    $closeExitCode = [StartupDesktopNative]::CloseTaskbarWindows()
    Write-RunEvent 'close-request-returned' ([string]$closeExitCode)
    exit $closeExitCode
} catch {
    Write-RunEvent 'error' $_.Exception.Message
    throw
} finally {
    if ($script:officeProcess) { $script:officeProcess.Dispose() }
    if ($owned) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}


