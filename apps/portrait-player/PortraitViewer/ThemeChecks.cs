using System.Diagnostics;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace MusicPortrait;

[System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]
static class ThemeChecks
{
    internal static void Run(string directory)
    {
        Directory.CreateDirectory(directory);
        var cache = new AlbumThemeCache(Path.Combine(directory, "test-palette-cache.json"));
        var cases = new[] {
            ("蓝色专辑", Color.FromRgb(35, 105, 210), 216d, "color"),
            ("黄色专辑", Color.FromRgb(235, 180, 30), 44d, "color"),
            ("红色专辑", Color.FromRgb(220, 45, 55), 357d, "color"),
            ("绿色专辑", Color.FromRgb(36, 170, 75), 137d, "color"),
            ("黑白封面", Colors.Gray, -1d, "mono"),
            ("低饱和封面", Color.FromRgb(104, 107, 105), -1d, "color"),
            ("缺失封面", Colors.Transparent, -1d, "missing"),
            ("杂色封面", Colors.Transparent, -2d, "mixed"),
            ("损坏封面", Colors.Transparent, -1d, "invalid")
        };
        var results = new List<object>(); var artworkCases = new List<AlbumArtwork>();
        using var trigger = new EventWaitHandle(false, EventResetMode.AutoReset);
        var window = new PortraitWindow(trigger);
        foreach (var (name, color, expectedHue, kind) in cases) {
            byte[]? bytes = kind == "missing" ? null : kind == "invalid" ? new byte[] { 1, 2, 3 } : Cover(color, kind);
            var watch = Stopwatch.StartNew(); var artwork = cache.Load(bytes); watch.Stop();
            var theme = artwork.Theme; artworkCases.Add(artwork);
            var brightest = AlbumTheme.Composite(theme[ThemeColor.GlowSecondary], AlbumTheme.Composite(theme[ThemeColor.Glow], theme[ThemeColor.Top]));
            double textContrast = AlbumTheme.Contrast(theme[ThemeColor.Text], brightest);
            double mutedContrast = AlbumTheme.Contrast(theme[ThemeColor.Muted], brightest);
            Check(textContrast >= 7, name + ": active lyric contrast");
            Check(mutedContrast >= 4.5, name + ": inactive lyric contrast");
            if (expectedHue == -1) Check(theme.Seed.Neutral, name + ": neutral fallback");
            if (expectedHue >= 0) {
                double hue = AlbumTheme.ToHsl(AlbumTheme.Unpack(theme.Seed.Primary)).H;
                double delta = Math.Abs(expectedHue - hue); Check(Math.Min(delta, 360 - delta) < 15, name + ": artwork hue preserved");
                Check(!theme.Seed.Neutral, name + ": chromatic theme");
            }
            bool? cacheHit = null;
            if (artwork.Image != null) {
                int count = cache.Analyses; var second = cache.Load(bytes);
                Check(second.CacheHit && count == cache.Analyses, name + ": cached palette reused"); cacheHit = second.CacheHit;
            }
            window.RenderThemePreview(artwork, name, Path.Combine(directory, name + ".png"));
            results.Add(new { name, primary = $"#{theme.Seed.Primary:X6}", neutral = theme.Seed.Neutral,
                textContrast = Math.Round(textContrast, 2), mutedContrast = Math.Round(mutedContrast, 2), cacheHit, decodeMs = watch.ElapsedMilliseconds });
        }
        var brushes = new ThemeBrushes(); var blue = artworkCases[0].Theme; var red = artworkCases[2].Theme; var green = artworkCases[3].Theme;
        Check(Enum.GetValues<ThemeColor>().All(key => !brushes[key].CanFreeze), "Shared palette brushes must remain mutable after template rendering");
        brushes.Apply(blue, false); Color start = brushes[ThemeColor.Base].Color;
        Check(brushes.Lyrics.GradientStops[0].Color == blue[ThemeColor.Accent]
            && brushes.Lyrics.GradientStops[1].Color == blue[ThemeColor.Progress]
            && brushes.Lyrics.GradientStops[2].Color == blue[ThemeColor.Accent], "Lyric gradient must use the current album palette");
        if (SystemParameters.ClientAreaAnimation) {
            brushes.UpdateLyricsFlow(0); double firstOffset = brushes.Lyrics.GradientStops[1].Offset;
            brushes.UpdateLyricsFlow(4.5);
            Check(Math.Abs(brushes.Lyrics.GradientStops[1].Offset - firstOffset) > .2, "Lyric colour field must travel over time");
            Check(brushes.Lyrics.GradientStops[1].Color == blue[ThemeColor.Progress], "Flow must preserve the album palette");
        }
        var wave = new AmbientWave(brushes);
        wave.Update(1, true, 1); wave.Update(1, true, 2);
        Check(wave.Amplitude > 40 && wave.Amplitude + 4 < wave.Height / 2, "Enhanced wave must remain inside its drawing area");
        double loudAmplitude = wave.Amplitude;
        wave.Update(0, false, 3);
        Check(wave.Amplitude < loudAmplitude, "Wave must settle after playback pauses");
        brushes.Apply(red, true); Check(brushes[ThemeColor.Base].Color == start, "Theme switch must start from current color");
        Check(PumpUntil(() => brushes[ThemeColor.Base].Color != start && brushes[ThemeColor.Base].Color != red[ThemeColor.Base], 1500), "Theme must have an interpolated state");
        Color middle = brushes[ThemeColor.Base].Color; brushes.Apply(green, true);
        Check(brushes[ThemeColor.Base].Color == middle, "Interrupted transition must not jump");
        Check(PumpUntil(() => brushes[ThemeColor.Base].Color == green[ThemeColor.Base], 2000), "Theme transition must finish at new palette");
        Check(PumpUntil(() => Enum.GetValues<ThemeColor>().All(key => brushes[key].Color == green[key]), 2000), "All shared theme variables must commit to the same palette");
        WriteGallery(directory, cases.Take(4).Select(c => Path.Combine(directory, c.Item1 + ".png")).ToArray());
        File.WriteAllText(Path.Combine(directory, "verification.json"), JsonSerializer.Serialize(new {
            passed = true, aspect = "5:8", cases = results, smoothTransition = true, interruptibleTransition = true,
            notes = "Synthetic cover tests, not actual song artwork. Text contrast checked against both glows fully composited over the brightest background."
        }, new JsonSerializerOptions { WriteIndented = true }));
        window.Close();
        Program.Log("THEME-CHECK PASS: 9 cover cases, hue, contrast, cache, smooth/interrupted transitions, 5:8 previews.");
    }
    static bool PumpUntil(Func<bool> condition, int timeout)
    {
        var frame = new DispatcherFrame(); var watch = Stopwatch.StartNew();
        var timer = new DispatcherTimer(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(16) };
        timer.Tick += (_, _) => { if (condition() || watch.ElapsedMilliseconds > timeout) frame.Continue = false; };
        timer.Start(); Dispatcher.PushFrame(frame); timer.Stop(); return condition();
    }
    static byte[] Cover(Color color, string kind)
    {
        const int size = 96; var data = new byte[size * size * 4];
        for (int y = 0; y < size; y++) for (int x = 0; x < size; x++) {
            Color pixel;
            if (kind == "mono") pixel = (x / 12 + y / 12) % 2 == 0 ? Colors.White : Colors.Black;
            else if (kind == "mixed") pixel = AlbumTheme.Hsl((x / 16 + y / 16 * 6) * 31, .8, .5);
            else pixel = AlbumTheme.Mix(Colors.Black, color, .55 + .45 * x / (size - 1));
            int at = (y * size + x) * 4; data[at] = pixel.B; data[at + 1] = pixel.G; data[at + 2] = pixel.R; data[at + 3] = 255;
        }
        var bitmap = BitmapSource.Create(size, size, 96, 96, PixelFormats.Bgra32, null, data, size * 4);
        var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(bitmap)); using var stream = new MemoryStream(); encoder.Save(stream); return stream.ToArray();
    }
    static void WriteGallery(string directory, string[] images)
    {
        var visual = new DrawingVisual();
        using (var dc = visual.RenderOpen()) for (int i = 0; i < images.Length; i++) {
            var image = new BitmapImage(); image.BeginInit(); image.CacheOption = BitmapCacheOption.OnLoad; image.UriSource = new Uri(images[i]); image.EndInit();
            dc.DrawImage(image, new Rect(i % 2 * 600, i / 2 * 960, 600, 960));
        }
        var render = new RenderTargetBitmap(1200, 1920, 96, 96, PixelFormats.Pbgra32); render.Render(visual);
        var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(render)); using var file = File.Create(Path.Combine(directory, "四色主题对照.png")); encoder.Save(file);
    }
    static void Check(bool valid, string message) { if (!valid) throw new InvalidOperationException(message); }
}
