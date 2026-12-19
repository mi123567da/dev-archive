using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Text.Json;

namespace MusicPortrait;

[System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]
static class LyricLookup
{
    internal sealed record Result(List<(double Time, string Text)> Lines, string Source, bool ExactMatch = true);
    internal sealed record Track(string Title, string Artist, double Duration);
    internal static void ConfigureNetwork()
    {
        // Only the lyric providers use this client. System/browser proxy settings stay unchanged.
        var handler = new SocketsHttpHandler
        {
            UseProxy = false,
            MaxConnectionsPerServer = 4,
            PooledConnectionLifetime = TimeSpan.FromMinutes(2),
            ConnectTimeout = TimeSpan.FromSeconds(3),
            ConnectCallback = async (ctx, cancellationToken) =>
            {
                var addresses = await Dns.GetHostAddressesAsync(ctx.DnsEndPoint.Host, cancellationToken).ConfigureAwait(false);
                var v4 = addresses.Where(a => a.AddressFamily == AddressFamily.InterNetwork).ToList();
                var v6 = addresses.Where(a => a.AddressFamily == AddressFamily.InterNetworkV6).ToList();
                var candidates = new List<IPAddress>(addresses.Length);
                if (v4.Count > 0)
                {
                    candidates.AddRange(v4.Take(2));
                    if (v6.Count > 0) candidates.Add(v6[0]);
                    candidates.AddRange(v4.Skip(2));
                    if (v6.Count > 1) candidates.AddRange(v6.Skip(1));
                }
                else
                {
                    candidates.AddRange(v6);
                }

                const int totalBudgetMs = 3000;
                const int perAttemptCapMs = 1000;
                long startTick = Environment.TickCount64;
                using var overallCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
                overallCts.CancelAfter(totalBudgetMs);

                Exception? lastError = null;
                var triedFamilies = new List<string>(candidates.Count);

                foreach (var address in candidates)
                {
                    long remainingMs = totalBudgetMs - (Environment.TickCount64 - startTick);
                    if (remainingMs <= 0 || overallCts.IsCancellationRequested) break;

                    int attemptMs = (int)Math.Min(perAttemptCapMs, remainingMs);
                    using var attemptCts = CancellationTokenSource.CreateLinkedTokenSource(overallCts.Token);
                    attemptCts.CancelAfter(attemptMs);

                    var socket = new Socket(address.AddressFamily, SocketType.Stream, ProtocolType.Tcp) { NoDelay = true };
                    triedFamilies.Add(address.AddressFamily == AddressFamily.InterNetwork ? "IPv4" : "IPv6");
                    try
                    {
                        await socket.ConnectAsync(address, ctx.DnsEndPoint.Port, attemptCts.Token).ConfigureAwait(false);
                        return new NetworkStream(socket, ownsSocket: true);
                    }
                    catch (Exception ex) when (cancellationToken.IsCancellationRequested)
                    {
                        socket.Dispose();
                        if (ex is OperationCanceledException) throw;
                        throw new OperationCanceledException("Connection canceled.", ex, cancellationToken);
                    }
                    catch (Exception ex)
                    {
                        socket.Dispose();
                        lastError = ex;
                    }
                }

                string families = triedFamilies.Count > 0 ? string.Join(",", triedFamilies) : "none";
                Program.Log($"HTTP connect failed for {ctx.DnsEndPoint.Host}:{ctx.DnsEndPoint.Port} (tried={families}): {lastError?.Message ?? "no DNS addresses"}");
                throw lastError as HttpRequestException
                    ?? new HttpRequestException($"Unable to connect to {ctx.DnsEndPoint.Host}:{ctx.DnsEndPoint.Port}: {lastError?.Message ?? "no DNS addresses"}", lastError);
            }
        };
        Lyricify.Lyrics.Providers.Web.BaseApi.HttpClient = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(4) };
    }
    static async Task<Result> Search(string source, Func<Task<Result>> query)
    {
        try { return await query(); }
        catch (Exception ex) { Program.Log("Lyric source " + source + ": " + ex.Message); return new(new(), source); }
    }
    internal static async Task<Result> Find(string title, string artist, double duration)
    {
        var pending = new List<Task<Result>> {
            Search("QQ", () => PortraitWindow.QueryQqResult(title, artist, duration)),
            Search("Netease", () => PortraitWindow.QueryNeteaseResult(title, artist, duration))
        };
        Result? looseFallback = null;
        while (pending.Count > 0) {
            var completed = await Task.WhenAny(pending); pending.Remove(completed);
            var result = await completed;
            if (result.Lines.Count >= 3) {
                if (result.ExactMatch) return result;
                looseFallback ??= result;
            }
        }
        return looseFallback ?? new(new(), "none");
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
