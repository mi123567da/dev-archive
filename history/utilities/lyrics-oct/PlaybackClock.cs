namespace MusicPortrait;

// The media app may publish a timeline only on pause, seek, or track changes.
// A monotonic clock advances between those publications, independently of network/metadata requests.
sealed class PlaybackClock
{
    bool _ready, _playing;
    double _anchorPosition, _anchorSeconds, _lastReported, _duration;
    internal void Reset() => _ready = false;
    internal void Observe(double reported, DateTimeOffset updated, bool playing, double duration,
        DateTimeOffset utcNow, double monotonicSeconds)
    {
        _duration = Math.Max(duration, 1);
        bool reportChanged = !_ready || Math.Abs(reported - _lastReported) > .001;
        if (reportChanged)
        {
            double age = updated == default ? 0 : Math.Max(0, (utcNow - updated).TotalSeconds);
            _anchorPosition = Math.Clamp(reported + (playing && age < _duration ? age : 0), 0, _duration);
            _anchorSeconds = monotonicSeconds;
        }
        else if (playing != _playing)
        {
            _anchorPosition = Position(monotonicSeconds);
            _anchorSeconds = monotonicSeconds;
        }
        _lastReported = reported;
        _playing = playing;
        _ready = true;
    }
    internal double Position(double monotonicSeconds) => _ready
        ? Math.Clamp(_anchorPosition + (_playing ? Math.Max(0, monotonicSeconds - _anchorSeconds) : 0), 0, _duration)
        : 0;

    internal static void Verify()
    {
        var c = new PlaybackClock(); var utc = DateTimeOffset.UtcNow;
        c.Observe(10, utc, true, 300, utc, 0);
        c.Observe(10, utc, true, 300, utc.AddSeconds(20), 20);
        Check(Math.Abs(c.Position(20) - 30) < .01, "Timeline must advance beyond five seconds");
        c.Observe(10, utc.AddSeconds(21), true, 300, utc.AddSeconds(21), 21);
        Check(Math.Abs(c.Position(21) - 31) < .01, "Repeated timestamps must not rewind an unchanged position");
        c.Observe(5, utc.AddSeconds(22), true, 300, utc.AddSeconds(22), 22);
        Check(Math.Abs(c.Position(22) - 5) < .01, "Backward seek must take effect immediately");
        c.Observe(7, utc.AddSeconds(24), false, 300, utc.AddSeconds(24), 24);
        Check(Math.Abs(c.Position(40) - 7) < .01, "Pause must freeze the timeline");
        c.Observe(7, utc.AddSeconds(41), true, 300, utc.AddSeconds(41), 41);
        Check(Math.Abs(c.Position(44) - 10) < .01, "Resume must continue without including paused time");
        c.Reset(); Check(c.Position(50) == 0, "Track reset must clear the previous timeline");
    }
    static void Check(bool valid, string message) { if (!valid) throw new InvalidOperationException(message); }
}
