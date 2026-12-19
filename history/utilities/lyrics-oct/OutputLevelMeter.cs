using NAudio.CoreAudioApi;

namespace MusicPortrait;

// Only reads the local output level; no recording, file storage or network access.
sealed class OutputLevelMeter : IDisposable
{
    MMDeviceEnumerator? _enumerator;
    MMDevice? _device;
    double _nextDeviceCheck;

    internal double ReadPeak(double now)
    {
        try {
            if (now >= _nextDeviceCheck) {
                _nextDeviceCheck = now + 3;
                _enumerator ??= new MMDeviceEnumerator();
                var current = _enumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
                if (_device?.ID == current.ID) current.Dispose();
                else { _device?.Dispose(); _device = current; }
            }
            return Math.Clamp(_device?.AudioMeterInformation.MasterPeakValue ?? 0, 0, 1);
        }
        catch {
            _device?.Dispose(); _device = null;
            return 0;
        }
    }

    public void Dispose() { _device?.Dispose(); _enumerator?.Dispose(); }
}
