using System.IO;
using System.Text.Json;

namespace MusicPortrait;

[System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]
static class LyricLookup
{
    internal sealed record Result(List<(double Time, string Text)> Lines, string Source);
    internal sealed record Track(string Title, string Artist, double Duration);
    internal static void ConfigureNetwork()
    {
        // Only the lyric providers use this client. System/browser proxy settings stay unchanged.
        Lyricify.Lyrics.Providers.Web.BaseApi.HttpClient = new System.Net.Http.HttpClient(
            new System.Net.Http.HttpClientHandler { UseProxy = false, MaxConnectionsPerServer = 4 }) { Timeout = TimeSpan.FromSeconds(8) };
    }
    static async Task<Result> Search(string source, Func<Task<List<(double, string)>>> query)
    {
        try { return new(await query(), source); }
        catch (Exception ex) { Program.Log("Lyric source " + source + ": " + ex.Message); return new(new(), source); }
    }
    internal static async Task<Result> Find(string title, string artist, double duration)
    {
        var pending = new List<Task<Result>> {
            Search("QQ", () => PortraitWindow.QueryQq(title, artist, duration)),
            Search("Netease", () => PortraitWindow.QueryNetease(title, artist, duration))
        };
        while (pending.Count > 0) {
            var completed = await Task.WhenAny(pending); pending.Remove(completed);
            var result = await completed; if (result.Lines.Count >= 3) return result;
        }
        return new(new(), "none");
    }
    internal static async Task Prefetch(string manifest, string directory)
    {
        var tracks = JsonSerializer.Deserialize<List<Track>>(File.ReadAllText(manifest),
            new JsonSerializerOptions { PropertyNameCaseInsensitive = true }) ?? new();
        tracks = tracks.Where(t => !string.IsNullOrWhiteSpace(t.Title) && !string.IsNullOrWhiteSpace(t.Artist) && t.Duration > 0)
            .DistinctBy(t => Program.TitleKey(t.Title) + "|" + Program.TitleKey(t.Artist) + "|" + (int)Math.Round(t.Duration)).ToList();
        var cache = new LyricDiskCache(directory); var outcomes = new List<object>(); int cached = 0, fetched = 0, failed = 0;
        string report = Path.Combine(Path.GetDirectoryName(manifest)!, "预缓存进度.json");
        void SaveProgress(bool complete) => File.WriteAllText(report, JsonSerializer.Serialize(new {
            updated = DateTimeOffset.Now, complete, total = tracks.Count, processed = outcomes.Count, cached, fetched, failed, outcomes
        }, new JsonSerializerOptions { WriteIndented = true }));
        SaveProgress(false);
        foreach (var track in tracks) {
            if (cache.Read(track.Title, track.Artist, track.Duration).Count >= 3) {
                cached++; outcomes.Add(new { track.Title, track.Artist, status = "cached" });
            } else {
                var result = await Find(track.Title, track.Artist, track.Duration);
                if (result.Lines.Count >= 3) {
                    cache.Save(track.Title, track.Artist, track.Duration, result.Lines, result.Source); fetched++;
                    outcomes.Add(new { track.Title, track.Artist, status = "saved", lines = result.Lines.Count, source = result.Source });
                } else { failed++; outcomes.Add(new { track.Title, track.Artist, status = "unmatched" }); }
                await Task.Delay(350);
            }
            SaveProgress(false);
        }
        SaveProgress(true);
    }
}
