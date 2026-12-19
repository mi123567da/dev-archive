namespace MusicPortrait;

sealed class LyricBrowseState
{
    const double FollowDelay = 8;
    int? _anchor;
    double _resumeAt;
    internal bool Browsing => _anchor.HasValue;
    internal void Reset() => _anchor = null;
    internal int Anchor(int playing, int count, double now)
    {
        if (count == 0 || now >= _resumeAt) Reset();
        return _anchor.HasValue ? Math.Clamp(_anchor.Value, 0, count - 1) : playing;
    }
    internal void Scroll(int wheelDelta, int playing, int count, double now)
    {
        if (wheelDelta == 0 || count == 0) return;
        int current = Anchor(playing, count, now);
        int steps = Math.Max(1, Math.Abs(wheelDelta / 120));
        _anchor = Math.Clamp(current - Math.Sign(wheelDelta) * steps, 0, count - 1);
        _resumeAt = now + FollowDelay;
    }
    internal static void Verify()
    {
        var state = new LyricBrowseState();
        if (state.Anchor(4, 20, 0) != 4) throw new Exception("Lyrics must follow playback initially");
        state.Scroll(120, 4, 20, 0);
        if (!state.Browsing || state.Anchor(5, 20, 1) != 3) throw new Exception("Wheel must browse earlier lines independently of playback");
        state.Scroll(-240, 5, 20, 2);
        if (state.Anchor(6, 20, 9) != 5) throw new Exception("Wheel down must browse later lines and renew follow delay");
        if (state.Anchor(7, 20, 10) != 7 || state.Browsing) throw new Exception("Idle browsing must return to playback");
        state.Scroll(12000, 4, 20, 11);
        if (state.Anchor(4, 20, 12) != 0) throw new Exception("Do not browse before the first line");
        state.Scroll(-12000, 4, 20, 13);
        if (state.Anchor(4, 20, 14) != 19) throw new Exception("Do not browse beyond the last line");
        state.Reset();
        if (state.Anchor(0, 2, 14) != 0 || state.Browsing) throw new Exception("Changing songs must clear browsing");
        state.Scroll(120, 0, 0, 15);
        if (state.Browsing) throw new Exception("Unavailable lyrics must not enter browsing mode");
    }
}
