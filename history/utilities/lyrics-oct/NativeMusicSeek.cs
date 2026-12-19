using System.Windows.Automation;

namespace MusicPortrait;

[System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]
static class NativeMusicSeek
{
    internal static bool Play()
    {
        try {
            foreach (var handle in Native.MusicWindows(includeHidden: true)) {
                var root = AutomationElement.FromHandle(handle);
                var button = root.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty, "TransportControl_PlayPauseStop"));
                if (button == null || !button.Current.IsEnabled) continue;
                if (button.Current.Name is "暂停" or "Pause") return true;
                if (button.Current.Name is not ("播放" or "Play")) continue;
                if (!button.TryGetCurrentPattern(InvokePattern.Pattern, out var pattern)) continue;
                ((InvokePattern)pattern).Invoke(); return true;
            }
        }
        catch (Exception ex) { Program.Log("Native play: " + ex.Message); }
        return false;
    }
    internal static bool Skip(bool next)
    {
        try {
            foreach (var handle in Native.MusicWindows(includeHidden: true)) {
                var root = AutomationElement.FromHandle(handle);
                var button = root.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty,
                    next ? "TransportControl_SkipForward" : "TransportControl_SkipBack"));
                if (button == null || !button.Current.IsEnabled || !button.TryGetCurrentPattern(InvokePattern.Pattern, out var pattern)) continue;
                ((InvokePattern)pattern).Invoke(); return true;
            }
        }
        catch (Exception ex) { Program.Log("Native skip: " + ex.Message); }
        return false;
    }
    internal static bool OpenQueue()
    {
        try {
            foreach (var handle in Native.MusicWindows(includeHidden: true)) {
                var root = AutomationElement.FromHandle(handle);
                var button = root.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty, "PlayQueueToggleButton"));
                if (button == null || !button.TryGetCurrentPattern(TogglePattern.Pattern, out var pattern)) continue;
                var toggle = (TogglePattern)pattern;
                if (toggle.Current.ToggleState != ToggleState.On) toggle.Toggle();
                return toggle.Current.ToggleState == ToggleState.On;
            }
        }
        catch (Exception ex) { Program.Log("Native queue: " + ex.Message); }
        return false;
    }
    internal static bool SetPosition(double seconds)
    {
        try {
            foreach (var handle in Native.MusicWindows(includeHidden: true)) {
                var root = AutomationElement.FromHandle(handle);
                var slider = root.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty, "LCDScrubber"));
                if (slider == null || !slider.TryGetCurrentPattern(RangeValuePattern.Pattern, out var pattern)) continue;
                var range = (RangeValuePattern)pattern;
                if (range.Current.IsReadOnly) continue;
                range.SetValue(Math.Clamp(seconds, range.Current.Minimum, range.Current.Maximum));
                return true;
            }
        }
        catch (Exception ex) { Program.Log("Native scrubber: " + ex.Message); }
        return false;
    }
}
