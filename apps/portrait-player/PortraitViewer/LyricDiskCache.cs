using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace MusicPortrait;

[System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]
sealed class LyricDiskCache
{
    internal sealed record Line(double Time, string Text);
    internal sealed record Entry(int Version, string Title, string Artist, double Duration, string Source,
        DateTimeOffset Saved, List<Line> Lines);
    readonly string _directory;
    internal LyricDiskCache(string directory) => _directory = directory;
    static string Hash(string value) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(value)))[..16];
    string Prefix(string title) => Hash(Program.TitleKey(title)) + "-";
    internal List<(double Time, string Text)> Read(string title, string artist, double duration)
    {
        if (duration <= 0 || !Directory.Exists(_directory)) return new();
        foreach (string path in Directory.EnumerateFiles(_directory, Prefix(title) + "*.json")) {
            try {
                if (new FileInfo(path).Length > 2_000_000) continue;
                var entry = JsonSerializer.Deserialize<Entry>(File.ReadAllText(path));
                if (entry == null || entry.Version != 1 || entry.Lines.Count < 3
                    || Program.TitleKey(entry.Title) != Program.TitleKey(title)
                    || !Program.ArtistsMatch(entry.Artist, artist) || Math.Abs(entry.Duration - duration) > 3) continue;
                return entry.Lines.Where(l => double.IsFinite(l.Time) && l.Time >= 0 && !string.IsNullOrWhiteSpace(l.Text))
                    .OrderBy(l => l.Time).Select(l => (l.Time, l.Text)).ToList();
            } catch (Exception ex) { Program.Log("Lyric cache read: " + ex.Message); }
        }
        return new();
    }
    internal void Save(string title, string artist, double duration, List<(double Time, string Text)> lines, string source)
    {
        if (duration <= 0 || lines.Count < 3) return;
        string? pending = null;
        try {
            Directory.CreateDirectory(_directory);
            string path = Path.Combine(_directory, Prefix(title) + Hash(Program.TitleKey(artist)) + "-" + (int)Math.Round(duration) + ".json");
            pending = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            var entry = new Entry(1, title, artist, duration, source, DateTimeOffset.Now,
                lines.Select(l => new Line(l.Time, l.Text)).ToList());
            File.WriteAllText(pending, JsonSerializer.Serialize(entry)); File.Move(pending, path, true);
        } catch (Exception ex) { Program.Log("Lyric cache write: " + ex.Message); }
        finally { if (pending != null && File.Exists(pending)) File.Delete(pending); }
    }
    internal static void Verify(string directory)
    {
        var cache = new LyricDiskCache(directory);
        var lines = new List<(double, string)> { (0, "首行"), (10, "中间"), (20, "末行") };
        cache.Save("缓存验证 Live", "测试歌手", 60, lines, "test");
        var second = new LyricDiskCache(directory);
        if (second.Read("缓存验证 Live", "测试歌手", 61).Count != 3
            || second.Read("缓存验证", "测试歌手", 60).Count != 0
            || second.Read("缓存验证 Live", "其他歌手", 60).Count != 0
            || second.Read("缓存验证 Live", "测试歌手", 80).Count != 0)
            throw new Exception("Persistent lyric cache identity/round-trip failed");
    }
}
