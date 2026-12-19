using System.Globalization;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace MusicPortrait;

[System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]
sealed class MediaDiskCache
{
    internal sealed record Entry(int Version, string Title, string Artist, string Album, double Duration,
        DateTimeOffset FirstSeen, DateTimeOffset LastSeen, string HistorySource,
        string? ArtworkFile = null, string? ArtworkHash = null, string? ArtworkSource = null,
        string? LyricsFile = null, string? LyricsSource = null);
    readonly string _directory;
    readonly object _gate = new();
    static readonly JsonSerializerOptions JsonOptions = new() { WriteIndented = true };
    internal MediaDiskCache(string directory) => _directory = directory;
    internal string DirectoryPath => _directory;
    // This exact system placeholder was observed for unrelated albums during loading.
    internal static bool IsPlaceholder(string hash) => hash == "EF527A7F0530E47CC6241D907618587D44FBCCDC130AECC2BE5A07DDEE1566E9";
    static string Hash(byte[] bytes) => Convert.ToHexString(SHA256.HashData(bytes));
    static string Prefix(string title, string artist) => Hash(Encoding.UTF8.GetBytes(Program.TitleKey(title) + "|" + Program.TitleKey(artist)))[..12] + "-";
    static string Safe(string text, int length) => new string(text.Select(c => Path.GetInvalidFileNameChars().Contains(c) || char.IsControl(c) ? '_' : c).Take(length).ToArray()).TrimEnd(' ', '.');
    string Folder(string title, string artist, double duration) => Path.Combine(_directory,
        Prefix(title, artist) + Safe(title, 18) + " - " + Safe(artist, 12) + "-" + (int)Math.Round(duration));
    static bool ValidIdentity(string title, string artist, double duration) => !string.IsNullOrWhiteSpace(title)
        && !string.IsNullOrWhiteSpace(artist) && double.IsFinite(duration) && duration > 0 && duration < 86400;
    static Entry? ReadEntry(string folder)
    {
        string path = Path.Combine(folder, "metadata.json");
        try { return File.Exists(path) && new FileInfo(path).Length < 100_000 ? JsonSerializer.Deserialize<Entry>(File.ReadAllText(path)) : null; }
        catch { return null; }
    }
    static Entry NewEntry(string title, string artist, string album, double duration, string source, DateTimeOffset seen)
        => new(1, title, artist, album, duration, seen, seen, source);
    static void AtomicWrite(string path, byte[] bytes)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        string pending = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try {
            using (var file = new FileStream(pending, FileMode.CreateNew, FileAccess.Write, FileShare.None)) { file.Write(bytes); file.Flush(true); }
            File.Move(pending, path, true);
        } finally { if (File.Exists(pending)) File.Delete(pending); }
    }
    static void SaveEntry(string folder, Entry entry) => AtomicWrite(Path.Combine(folder, "metadata.json"), JsonSerializer.SerializeToUtf8Bytes(entry, JsonOptions));
    internal bool Record(string title, string artist, string album, double duration, string source, DateTimeOffset? seen = null)
    {
        if (!ValidIdentity(title, artist, duration)) return false;
        lock (_gate) try {
            var at = seen ?? DateTimeOffset.Now;
            string folder = Folder(title, artist, duration);
            var old = ReadEntry(folder);
            var entry = old == null ? NewEntry(title, artist, album, duration, source, at) : old with {
                Album = string.IsNullOrWhiteSpace(album) ? old.Album : album,
                FirstSeen = at < old.FirstSeen ? at : old.FirstSeen, LastSeen = at > old.LastSeen ? at : old.LastSeen
            };
            if (entry != old) SaveEntry(folder, entry);
            return true;
        } catch (Exception ex) { Program.Log("Media history cache: " + ex.Message); return false; }
    }
    internal byte[]? ReadArtwork(string title, string artist, string album, double duration)
    {
        if (!ValidIdentity(title, artist, duration) || !Directory.Exists(_directory)) return null;
        try {
            foreach (string folder in Directory.EnumerateDirectories(_directory, Prefix(title, artist) + "*")) {
                var entry = ReadEntry(folder);
                if (entry == null || entry.Version != 1 || entry.ArtworkFile == null || entry.ArtworkHash == null
                    || Path.GetFileName(entry.ArtworkFile) != entry.ArtworkFile || IsPlaceholder(entry.ArtworkHash)
                    || Program.TitleKey(entry.Title) != Program.TitleKey(title) || Program.TitleKey(entry.Artist) != Program.TitleKey(artist)
                    || Math.Abs(entry.Duration - duration) > 3
                    || (!string.IsNullOrWhiteSpace(album) && !string.IsNullOrWhiteSpace(entry.Album) && Program.TitleKey(album) != Program.TitleKey(entry.Album))) continue;
                string path = Path.Combine(folder, entry.ArtworkFile);
                if (!File.Exists(path) || new FileInfo(path).Length > 10 * 1024 * 1024) continue;
                var bytes = File.ReadAllBytes(path);
                if (Hash(bytes) == entry.ArtworkHash) return bytes;
            }
        } catch (Exception ex) { Program.Log("Artwork disk cache read: " + ex.Message); }
        return null;
    }
    internal bool SaveArtwork(string title, string artist, string album, double duration, byte[] bytes, string source)
    {
        if (!ValidIdentity(title, artist, duration) || bytes.Length == 0 || bytes.Length > 10 * 1024 * 1024) return false;
        string hash = Hash(bytes);
        if (IsPlaceholder(hash)) return false;
        lock (_gate) try {
            string folder = Folder(title, artist, duration);
            var entry = ReadEntry(folder) ?? NewEntry(title, artist, album, duration, "playback", DateTimeOffset.Now);
            if (entry.ArtworkHash == hash && entry.ArtworkFile != null && Path.GetFileName(entry.ArtworkFile) == entry.ArtworkFile
                && File.Exists(Path.Combine(folder, entry.ArtworkFile))) {
                string existing = Path.Combine(folder, entry.ArtworkFile);
                if (new FileInfo(existing).Length == bytes.Length && Hash(File.ReadAllBytes(existing)) == hash) return true;
            }
            using var stream = new MemoryStream(bytes);
            var image = BitmapDecoder.Create(stream, BitmapCreateOptions.DelayCreation, BitmapCacheOption.OnLoad).Frames[0];
            if (image.PixelWidth <= 0 || image.PixelHeight <= 0 || image.PixelWidth > 8192 || image.PixelHeight > 8192) return false;
            string fileName;
            if (bytes.Length > 2 && bytes[0] == 0xff && bytes[1] == 0xd8) fileName = "封面.jpg";
            else if (bytes.Length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50) fileName = "封面.png";
            else {
                using var encoded = new MemoryStream(); var encoder = new PngBitmapEncoder(); encoder.Frames.Add(image); encoder.Save(encoded);
                bytes = encoded.ToArray(); hash = Hash(bytes); fileName = "封面.png";
            }
            AtomicWrite(Path.Combine(folder, fileName), bytes);
            SaveEntry(folder, entry with { Album = string.IsNullOrWhiteSpace(album) ? entry.Album : album,
                ArtworkFile = fileName, ArtworkHash = hash, ArtworkSource = source });
            return true;
        } catch (Exception ex) { Program.Log("Artwork disk cache write: " + ex.Message); return false; }
    }
    internal bool SaveLyrics(string title, string artist, string album, double duration, List<(double Time, string Text)> lines, string source)
    {
        var valid = lines.Where(l => double.IsFinite(l.Time) && l.Time >= 0 && !string.IsNullOrWhiteSpace(l.Text)).OrderBy(l => l.Time).ToList();
        if (!ValidIdentity(title, artist, duration) || valid.Count < 3) return false;
        lock (_gate) try {
            string folder = Folder(title, artist, duration);
            var entry = ReadEntry(folder) ?? NewEntry(title, artist, album, duration, "playback", DateTimeOffset.Now);
            var text = new StringBuilder();
            foreach (var line in valid) {
                long hundredths = (long)Math.Round(line.Time * 100);
                text.Append('[').Append((hundredths / 6000).ToString("00", CultureInfo.InvariantCulture)).Append(':')
                    .Append((hundredths / 100 % 60).ToString("00", CultureInfo.InvariantCulture)).Append('.')
                    .Append((hundredths % 100).ToString("00", CultureInfo.InvariantCulture)).Append(']')
                    .AppendLine(line.Text.Replace('\r', ' ').Replace('\n', ' '));
            }
            string path = Path.Combine(folder, "歌词.lrc"), content = text.ToString();
            if (!File.Exists(path) || File.ReadAllText(path) != content) AtomicWrite(path, Encoding.UTF8.GetBytes(content));
            var updated = entry with { LyricsFile = "歌词.lrc", LyricsSource = source };
            if (updated != entry || !File.Exists(Path.Combine(folder, "metadata.json"))) SaveEntry(folder, updated);
            return true;
        } catch (Exception ex) { Program.Log("LRC disk cache write: " + ex.Message); return false; }
    }
    internal static void Verify(string directory)
    {
        var cache = new MediaDiskCache(directory);
        var image = BitmapSource.Create(2, 2, 96, 96, PixelFormats.Bgra32, null, new byte[] { 0,0,255,255, 0,255,0,255, 255,0,0,255, 255,255,255,255 }, 8);
        using var output = new MemoryStream(); var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(image)); encoder.Save(output);
        var bytes = output.ToArray();
        cache.Record("缓存验证/Live", "测试歌手", "测试专辑", 60, "self-test");
        if (cache.SaveArtwork("缓存验证/Live", "测试歌手", "测试专辑", 60, new byte[] { 1, 2, 3 }, "test")) throw new Exception("Invalid artwork accepted");
        if (!cache.SaveArtwork("缓存验证/Live", "测试歌手", "测试专辑", 60, bytes, "test")) throw new Exception("Artwork save failed");
        var reloaded = new MediaDiskCache(directory);
        if (reloaded.ReadArtwork("缓存验证/Live", "测试歌手", "测试专辑", 61)?.SequenceEqual(bytes) != true
            || reloaded.ReadArtwork("缓存验证", "测试歌手", "测试专辑", 60) != null
            || reloaded.ReadArtwork("缓存验证/Live", "其他歌手", "测试专辑", 60) != null
            || reloaded.ReadArtwork("缓存验证/Live", "测试歌手", "另一专辑", 60) != null
            || reloaded.ReadArtwork("缓存验证/Live", "测试歌手", "测试专辑", 80) != null)
            throw new Exception("Artwork identity/persistence failed");
        if (!cache.SaveLyrics("缓存验证/Live", "测试歌手", "测试专辑", 60, new() { (0, "首行"), (10.125, "中间"), (20, "末行") }, "test")) throw new Exception("LRC save failed");
        string folder = cache.Folder("缓存验证/Live", "测试歌手", 60);
        if (!File.ReadAllText(Path.Combine(folder, "歌词.lrc")).Contains("[00:10.12]中间")) throw new Exception("LRC timestamps failed");
        File.WriteAllBytes(Path.Combine(folder, "封面.png"), new byte[] { 1, 2, 3 });
        if (reloaded.ReadArtwork("缓存验证/Live", "测试歌手", "测试专辑", 60) != null) throw new Exception("Corrupted artwork accepted");
        if (!cache.SaveArtwork("缓存验证/Live", "测试歌手", "测试专辑", 60, bytes, "test")
            || reloaded.ReadArtwork("缓存验证/Live", "测试歌手", "测试专辑", 60)?.SequenceEqual(bytes) != true)
            throw new Exception("Corrupted artwork was not repaired");
        Program.Log("MEDIA-CACHE-CHECK PASS: artwork persistence, identity, album/version separation, invalid/corrupt input and LRC timestamps.");
    }
}
