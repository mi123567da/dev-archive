using System.Diagnostics;
using NAudio.CoreAudioApi;

namespace MusicPortrait;

static class MusicVolume
{
    internal static double? Read() => Visit(null);
    internal static void Set(double value) => Visit(Math.Clamp(value, 0, 1));

    static double? Visit(double? value)
    {
        var processIds = Process.GetProcessesByName("AppleMusic").Select(p => p.Id).ToHashSet();
        foreach (var process in Process.GetProcessesByName("AMPLibraryAgent")) {
            try { if (process.MainModule?.FileName.Contains("AppleInc.AppleMusicWin", StringComparison.OrdinalIgnoreCase) == true) processIds.Add(process.Id); }
            catch { }
            finally { process.Dispose(); }
        }
        double? active = null, inactive = null;
        using var enumerator = new MMDeviceEnumerator();
        foreach (var device in enumerator.EnumerateAudioEndPoints(DataFlow.Render, DeviceState.Active)) {
            using (device) {
                try {
                    var sessions = device.AudioSessionManager.Sessions;
                    for (int i = 0; i < sessions.Count; i++) {
                        using var session = sessions[i];
                        if (!processIds.Contains((int)session.GetProcessID)) continue;
                        var volume = session.SimpleAudioVolume;
                        double sessionVolume = volume.Mute ? 0 : volume.Volume;
                        if (session.State == NAudio.CoreAudioApi.Interfaces.AudioSessionState.AudioSessionStateActive) active ??= sessionVolume;
                        else inactive ??= sessionVolume;
                        if (value.HasValue) { volume.Volume = (float)value.Value; if (value.Value > 0) volume.Mute = false; }
                    }
                }
                catch { /* A disconnected endpoint must not prevent adjusting another one. */ }
            }
        }
        // Windows may retain a silent/stale session at 100% while the active
        // Apple Music output session is at 0%. Prefer the session carrying audio.
        return active ?? inactive;
    }
}
