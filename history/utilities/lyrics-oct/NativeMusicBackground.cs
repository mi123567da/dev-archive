using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Threading;

namespace MusicPortrait;

// Keeps the installed Apple Music process playing; does not inject code into it.
[System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]
sealed class NativeMusicBackground : IDisposable
{
    readonly Dispatcher _dispatcher;
    readonly Dictionary<nint, nint> _parked = new();
    readonly ITaskbarList _taskbar;
    readonly CancellationTokenSource _stop = new();
    readonly HookProc _mouseProc, _keyProc;
    System.Windows.Forms.Control? _hookControl;
    nint _mouseHook, _keyHook;
    volatile Target[] _targets = Array.Empty<Target>();
    volatile bool _disposed;
    bool _swallowMouseUp, _swallowF4Up;
    sealed record Target(nint Handle, double RightInset, double TopInset, double Width, double Height);
    internal int ParkedCount => _parked.Keys.Count(IsWindow);
    internal bool HandlersReady => !_disposed && _mouseHook != 0 && _keyHook != 0;

    internal NativeMusicBackground(Dispatcher dispatcher)
    {
        _dispatcher = dispatcher; _mouseProc = MouseHook; _keyProc = KeyHook;
        _taskbar = (ITaskbarList)new TaskbarList(); _taskbar.HrInit();
        var thread = new Thread(HookLoop) { IsBackground = true, Name = "Apple Music close to tray" };
        thread.SetApartmentState(ApartmentState.STA); thread.Start();
        _ = Task.Run(ObserveCloseButtons);
    }
    void HookLoop()
    {
        nint oldDpi = SetThreadDpiAwarenessContext(-4);
        using var control = new System.Windows.Forms.Control(); _ = control.Handle; _hookControl = control;
        try {
            _mouseHook = SetWindowsHookEx(14, _mouseProc, GetModuleHandle(null), 0);
            _keyHook = SetWindowsHookEx(13, _keyProc, GetModuleHandle(null), 0);
            if (_mouseHook == 0 || _keyHook == 0) throw new Win32Exception(Marshal.GetLastWin32Error());
            Program.Log("Apple Music close-to-tray input handlers ready.");
            if (!_disposed) System.Windows.Forms.Application.Run();
        }
        catch (Exception ex) { Program.Log("Close-to-tray unavailable: " + ex.Message); }
        finally {
            if (_mouseHook != 0) UnhookWindowsHookEx(_mouseHook);
            if (_keyHook != 0) UnhookWindowsHookEx(_keyHook);
            if (oldDpi != 0) SetThreadDpiAwarenessContext(oldDpi);
            _hookControl = null;
        }
    }
    async Task ObserveCloseButtons()
    {
        nint lastTracked = 0;
        // UI Automation runs outside the input hook/message loop so a slow app
        // cannot hold up mouse input. Coordinates are physical on mixed-DPI screens.
        while (!_stop.IsCancellationRequested) {
            try {
                nint oldDpi = SetThreadDpiAwarenessContext(-4);
                try {
                    var targets = new List<Target>();
                    foreach (nint handle in Native.MusicWindows(includeHidden: true)) {
                        if (Native.IsIconic(handle) || !IsWindowVisible(handle)) {
                            if (Native.IsIconic(handle)) _ = _dispatcher.BeginInvoke(() => {
                                if (!_disposed && Native.IsIconic(handle) && !_parked.ContainsKey(handle)) Park(handle);
                            });
                            targets.Add(new Target(handle, 0, 0, 0, 0)); continue;
                        }
                        var root = AutomationElement.FromHandle(handle);
                        var button = root.FindFirst(TreeScope.Descendants, new AndCondition(
                            new PropertyCondition(AutomationElement.AutomationIdProperty, "Close"),
                            new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Button)));
                        var bounds = button?.Current.BoundingRectangle ?? System.Windows.Rect.Empty;
                        if (!bounds.IsEmpty && bounds.Width > 0 && lastTracked != handle) {
                            lastTracked = handle; Program.Log($"Native close button tracked: window={handle}, bounds={bounds}.");
                        }
                        Native.GetWindowRect(handle, out var rect);
                        targets.Add(bounds.IsEmpty ? new Target(handle, 0, 0, 0, 0) :
                            new Target(handle, rect.Right - bounds.Right, bounds.Top - rect.Top, bounds.Width, bounds.Height));
                    }
                    _targets = targets.ToArray();
                }
                finally { if (oldDpi != 0) SetThreadDpiAwarenessContext(oldDpi); }
            }
            catch (Exception) { /* A closing/restarting native window is expected. */ }
            try { await Task.Delay(250, _stop.Token); } catch (OperationCanceledException) { break; }
        }
    }
    nint MouseHook(int code, nint message, nint data)
    {
        if (code >= 0 && !_disposed) {
            if (message == 0x202 && _swallowMouseUp) { _swallowMouseUp = false; return 1; }
            if (message == 0x201) {
                var input = Marshal.PtrToStructure<MouseInput>(data);
                nint root = GetAncestor(WindowFromPoint(input.Point), 2);
                var target = _targets.FirstOrDefault(t => t.Handle == root);
                if (target != null && !Native.IsIconic(root) && IsWindowVisible(root)) {
                    Native.GetWindowRect(root, out var rect);
                    bool close = target.Width > 0 && input.Point.X >= rect.Right - target.RightInset - target.Width
                        && input.Point.X < rect.Right - target.RightInset
                        && input.Point.Y >= rect.Top + target.TopInset && input.Point.Y < rect.Top + target.TopInset + target.Height;
                    if (!close) {
                        nint point = (nint)((input.Point.Y & 0xffff) << 16 | (input.Point.X & 0xffff));
                        close = SendMessageTimeout(root, 0x84, 0, point, 2, 20, out var hit) != 0 && hit == 20;
                    }
                    if (close) { _swallowMouseUp = true; _dispatcher.BeginInvoke(() => Park(root)); return 1; }
                }
            }
        }
        return CallNextHookEx(_mouseHook, code, message, data);
    }
    nint KeyHook(int code, nint message, nint data)
    {
        if (code >= 0 && !_disposed) {
            var input = Marshal.PtrToStructure<KeyInput>(data);
            if (input.Key == 0x73) {
                if ((message == 0x101 || message == 0x105) && _swallowF4Up) { _swallowF4Up = false; return 1; }
                nint root = GetAncestor(GetForegroundWindow(), 2);
                if ((message == 0x100 || message == 0x104) && (input.Flags & 0x20) != 0 && _targets.Any(t => t.Handle == root)) {
                    _swallowF4Up = true; _dispatcher.BeginInvoke(() => Park(root)); return 1;
                }
            }
        }
        return CallNextHookEx(_keyHook, code, message, data);
    }
    internal void ParkAll() { foreach (var handle in Native.MusicWindows(includeHidden: true)) Park(handle); }
    void Park(nint handle)
    {
        if (_disposed || !IsWindow(handle)) return;
        if (!_parked.ContainsKey(handle)) _parked[handle] = GetWindowLongPtr(handle, -20);
        // Keep the native UIA transport available while using the Shell API to
        // remove its taskbar item. A TOOLWINDOW style produces a tiny desktop bar.
        Native.ShowWindow(handle, 6);
        try { _taskbar.DeleteTab(handle); } catch (COMException ex) { Program.Log("Hide taskbar item: " + ex.Message); }
        Program.Log($"Apple Music parked in tray: window={handle}; process and playback retained.");
    }
    internal void Restore(nint handle, bool activate = true)
    {
        if (!IsWindow(handle)) { _parked.Remove(handle); return; }
        if (_parked.Remove(handle, out var style)) {
            SetWindowLongPtr(handle, -20, style);
        }
        Native.ShowWindow(handle, activate ? 9 : 4);
        try { _taskbar.AddTab(handle); } catch (COMException) { }
        if (activate) SetForegroundWindow(handle);
    }
    internal void QuitMusic()
    {
        foreach (var handle in Native.MusicWindows(includeHidden: true)) {
            Restore(handle, false); PostMessage(handle, 0x10, 0, 0);
        }
        Program.Log("Explicit Apple Music exit requested from tray.");
    }
    internal void RefreshParked()
    {
        foreach (var handle in _parked.Keys.ToArray()) {
            if (!IsWindow(handle)) { _parked.Remove(handle); continue; }
            try {
                if (Native.IsIconic(handle)) _taskbar.DeleteTab(handle);
                else if (IsWindowVisible(handle)) { _parked.Remove(handle); _taskbar.AddTab(handle); }
            }
            catch (COMException) { }
        }
    }
    public void Dispose()
    {
        _disposed = true; _stop.Cancel();
        try { _hookControl?.BeginInvoke((Action)System.Windows.Forms.Application.ExitThread); } catch (InvalidOperationException) { }
        foreach (var handle in _parked.Keys.ToArray()) Restore(handle, false);
        Marshal.FinalReleaseComObject(_taskbar);
    }
    delegate nint HookProc(int code, nint message, nint data);
    [ComImport, Guid("56FDF344-FD6D-11D0-958A-006097C9A090")] class TaskbarList { }
    [ComImport, Guid("56FDF342-FD6D-11D0-958A-006097C9A090"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ITaskbarList
    {
        void HrInit(); void AddTab(nint handle); void DeleteTab(nint handle); void ActivateTab(nint handle); void SetActiveAlt(nint handle);
    }
    [StructLayout(LayoutKind.Sequential)] struct Point { internal int X, Y; }
    [StructLayout(LayoutKind.Sequential)] struct MouseInput { internal Point Point; internal uint MouseData, Flags, Time; internal nuint Extra; }
    [StructLayout(LayoutKind.Sequential)] struct KeyInput { internal uint Key, Scan, Flags, Time; internal nuint Extra; }
    [DllImport("user32.dll", SetLastError = true)] static extern nint SetWindowsHookEx(int id, HookProc proc, nint module, uint thread);
    [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(nint hook);
    [DllImport("user32.dll")] static extern nint CallNextHookEx(nint hook, int code, nint message, nint data);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern nint GetModuleHandle(string? name);
    [DllImport("user32.dll")] static extern nint SetThreadDpiAwarenessContext(nint context);
    [DllImport("user32.dll")] static extern nint WindowFromPoint(Point point);
    [DllImport("user32.dll")] static extern nint GetAncestor(nint handle, uint flags);
    [DllImport("user32.dll")] static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(nint handle);
    [DllImport("user32.dll")] static extern bool IsWindow(nint handle);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(nint handle);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] static extern nint GetWindowLongPtr(nint handle, int index);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] static extern nint SetWindowLongPtr(nint handle, int index, nint value);
    [DllImport("user32.dll")] static extern nint SendMessageTimeout(nint h, uint msg, nint w, nint l, uint flags, uint timeout, out nint result);
    [DllImport("user32.dll")] static extern bool PostMessage(nint h, uint msg, nint w, nint l);
}
