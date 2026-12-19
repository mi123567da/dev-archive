namespace MusicPortrait;

sealed class LyricRetryState
{
    internal int Generation { get; private set; }
    internal bool InProgress { get; private set; }
    internal int Attempts { get; private set; }
    internal double NextAttempt { get; private set; }

    internal void Reset() { Generation++; InProgress = false; Attempts = 0; NextAttempt = 0; }
    internal bool TryBegin(double now, double duration)
    {
        if (InProgress || now < NextAttempt || duration <= 0) return false;
        InProgress = true; Attempts++; return true;
    }
    internal void Complete(int generation, double now, bool matched)
    {
        if (generation != Generation) return;
        InProgress = false;
        NextAttempt = matched ? double.PositiveInfinity : now + Math.Min(60, 5 * Math.Pow(2, Math.Min(Attempts - 1, 4)));
    }
    internal static void Verify()
    {
        var state = new LyricRetryState(); state.Reset();
        if (state.TryBegin(0, 0)) throw new Exception("Wait for song duration before searching");
        if (!state.TryBegin(0, 277) || state.TryBegin(1, 277)) throw new Exception("Do not duplicate in-flight searches");
        int generation = state.Generation; state.Complete(generation, 1, false);
        if (state.TryBegin(5, 277) || !state.TryBegin(6, 277)) throw new Exception("Empty lookup must retry after backoff");
        state.Reset(); state.TryBegin(7, 277); state.Complete(generation, 8, false);
        if (!state.InProgress) throw new Exception("Old song lookup must not reset new song request");
        state.Complete(state.Generation, 8, true);
        if (state.TryBegin(100, 277)) throw new Exception("Matched song must stop retries");
    }
}
