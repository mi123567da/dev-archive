using System.IO;
using System.Net.Http;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace MusicPortrait;

[System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]
static class MediaCacheImport
{
    internal sealed record Played(string Title, string Artist, double Duration, DateTimeOffset Seen, string Source);
    internal sealed record Artwork(long Id, string Path, int Width, int Height);
    internal sealed record Preparation(List<Played> History, List<Artwork> Artworks);
    internal sealed record Catalog(long TrackId, string TrackName, string ArtistName, string CollectionName, double TrackTimeMillis, string? ArtworkUrl100);
    internal sealed record Outcome(string Title, string Artist, double Duration, bool Lyrics, bool Artwork, long? CatalogId, string? Error);
    static readonly JsonSerializerOptions JsonOptions = new() { PropertyNameCaseInsensitive = true, WriteIndented = true };
    static Catalog? Match(IEnumerable<Catalog> catalog, Played track) => catalog
        .Where(c => c.TrackId > 0 && !string.IsNullOrWhiteSpace(c.TrackName) && !string.IsNullOrWhiteSpace(c.ArtistName)
            && Program.TitleKey(c.TrackName) == Program.TitleKey(track.Title) && Program.ArtistsMatch(c.ArtistName, track.Artist)
            && Math.Abs(c.TrackTimeMillis / 1000 - track.Duration) < 8)
        .OrderBy(c => Math.Abs(c.TrackTimeMillis / 1000 - track.Duration)).FirstOrDefault();
    static void WriteJson(string path, object data)
    {
        string pending = path + ".tmp";
        using (var file = new FileStream(pending, FileMode.Create, FileAccess.Write, FileShare.None)) {
            JsonSerializer.Serialize(file, data, JsonOptions); file.Flush(true);
        }
        File.Move(pending, path, true);
    }
    internal static async Task Run(string preparationPath, string catalogPath, string targetDirectory, string reportDirectory)
    {
        var prep = JsonSerializer.Deserialize<Preparation>(File.ReadAllText(preparationPath), JsonOptions) ?? throw new InvalidDataException("No prepared history");
        var catalog = JsonSerializer.Deserialize<List<Catalog>>(File.ReadAllText(catalogPath), JsonOptions) ?? new();
        Directory.CreateDirectory(reportDirectory);
        var cache = new MediaDiskCache(Path.Combine(targetDirectory, "media-cache"));
        var lyrics = new LyricDiskCache(Path.Combine(targetDirectory, "lyrics-cache"));
        var outcomes = new List<Outcome>(); var missingLyrics = new List<Played>();
        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(16) };
        var nextSearch = DateTimeOffset.MinValue;
        var history = prep.History.Where(t => !string.IsNullOrWhiteSpace(t.Title) && !string.IsNullOrWhiteSpace(t.Artist)
            && double.IsFinite(t.Duration) && t.Duration > 0).ToList();
        foreach (var track in history) {
            bool hasLyrics = false, hasArtwork = cache.ReadArtwork(track.Title, track.Artist, "", track.Duration) != null;
            Catalog? match = Match(catalog, track); string? error = null;
            try {
                // Search is a fallback for songs absent from the existing local catalog mapping.
                if (match == null && !hasArtwork) {
                    foreach (string country in new[] { "cn", "tw" }) {
                        var delay = nextSearch - DateTimeOffset.UtcNow;
                        if (delay > TimeSpan.Zero) await Task.Delay(delay);
                        nextSearch = DateTimeOffset.UtcNow.AddSeconds(3.1);
                        string url = "https://itunes.apple.com/search?media=music&entity=song&limit=25&country=" + country
                            + "&term=" + Uri.EscapeDataString(track.Title + " " + track.Artist);
                        using var json = JsonDocument.Parse(await http.GetStringAsync(url));
                        var found = json.RootElement.GetProperty("results").Deserialize<List<Catalog>>(JsonOptions) ?? new();
                        catalog.AddRange(found.Where(c => c.TrackId > 0));
                        match = Match(found, track);
                        if (match != null) break;
                    }
                }
            } catch (Exception ex) { error = "Catalog: " + ex.Message; }
            string album = match == null ? "" : Program.Simplify(match.CollectionName ?? "");
            cache.Record(track.Title, track.Artist, album, track.Duration, track.Source, track.Seen);
            var lines = lyrics.Read(track.Title, track.Artist, track.Duration);
            if (lines.Count >= 3) hasLyrics = cache.SaveLyrics(track.Title, track.Artist, album, track.Duration, lines, "existing lyric cache");
            if (!hasLyrics) missingLyrics.Add(track);
            try {
                if (match != null && !hasArtwork) {
                    var local = prep.Artworks.Where(a => a.Id == match.TrackId && File.Exists(a.Path)).OrderByDescending(a => a.Width * a.Height).FirstOrDefault();
                    byte[]? bytes = null; string source = "";
                    if (local != null && new FileInfo(local.Path).Length <= 10 * 1024 * 1024) {
                        bytes = File.ReadAllBytes(local.Path); source = "Apple Music local artwork; catalog=" + match.TrackId;
                    }
                    if (bytes == null && Uri.TryCreate(match.ArtworkUrl100, UriKind.Absolute, out var uri)
                        && uri.Scheme == "https" && (uri.Host == "mzstatic.com" || uri.Host.EndsWith(".mzstatic.com", StringComparison.OrdinalIgnoreCase))) {
                        string url = Regex.Replace(uri.AbsoluteUri, @"/\d+x\d+bb\.jpg$", "/800x800bb.jpg");
                        using var response = await http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead);
                        response.EnsureSuccessStatusCode();
                        if (response.Content.Headers.ContentLength > 10 * 1024 * 1024) throw new InvalidDataException("Artwork too large");
                        using var input = await response.Content.ReadAsStreamAsync(); using var buffer = new MemoryStream();
                        byte[] chunk = new byte[16384]; int count;
                        while ((count = await input.ReadAsync(chunk)) > 0) {
                            if (buffer.Length + count > 10 * 1024 * 1024) throw new InvalidDataException("Artwork too large");
                            buffer.Write(chunk, 0, count);
                        }
                        bytes = buffer.ToArray(); source = "Apple artwork CDN; catalog=" + match.TrackId;
                    }
                    if (bytes != null) hasArtwork = cache.SaveArtwork(track.Title, track.Artist, album, track.Duration, bytes, source);
                }
                if (!hasArtwork) hasArtwork = cache.ReadArtwork(track.Title, track.Artist, album, track.Duration) != null;
            } catch (Exception ex) { error = (error == null ? "" : error + "; ") + "Artwork: " + ex.Message; }
            outcomes.Add(new(track.Title, track.Artist, track.Duration, hasLyrics, hasArtwork, match?.TrackId, error));
            WriteJson(Path.Combine(reportDirectory, "回填进度.json"), new {
                Updated = DateTimeOffset.Now, Complete = false, Total = history.Count, Processed = outcomes.Count,
                Lyrics = outcomes.Count(o => o.Lyrics), Artwork = outcomes.Count(o => o.Artwork), Outcomes = outcomes
            });
            WriteJson(Path.Combine(reportDirectory, "缺失歌词.json"), missingLyrics);
            WriteJson(Path.Combine(reportDirectory, "已匹配目录.json"), catalog.DistinctBy(c => c.TrackId).ToList());
            Console.WriteLine($"{outcomes.Count}/{history.Count} lyrics={outcomes.Count(o => o.Lyrics)} artwork={outcomes.Count(o => o.Artwork)} {track.Title}");
        }
        WriteJson(Path.Combine(reportDirectory, "回填进度.json"), new {
            Updated = DateTimeOffset.Now, Complete = true, Total = history.Count, Processed = outcomes.Count,
            Lyrics = outcomes.Count(o => o.Lyrics), Artwork = outcomes.Count(o => o.Artwork), Outcomes = outcomes
        });
        Program.Log($"MEDIA-IMPORT COMPLETE: {outcomes.Count} heard tracks, {outcomes.Count(o => o.Lyrics)} LRC, {outcomes.Count(o => o.Artwork)} covers.");
    }
}
