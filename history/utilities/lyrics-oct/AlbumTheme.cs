using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace MusicPortrait;

enum ThemeColor { Base, Top, Bottom, Glow, GlowSecondary, Accent, AccentClear, Text, Muted, Progress, Track, Glass, Stroke, Popup }
record ThemeSeed(uint Primary, uint Secondary, bool Neutral);

sealed class AlbumTheme
{
    internal ThemeSeed Seed { get; }
    internal IReadOnlyDictionary<ThemeColor, Color> Colors { get; }
    internal static AlbumTheme Default => new(new ThemeSeed(0x909090, 0xAAAAAA, true));

    internal AlbumTheme(ThemeSeed seed)
    {
        Seed = seed;
        var (h, s, _) = ToHsl(Unpack(seed.Primary));
        var (secondHue, secondSaturation, _) = ToHsl(Unpack(seed.Secondary));
        s = seed.Neutral ? 0 : Math.Clamp(s, .32, .85);
        secondSaturation = seed.Neutral ? 0 : Math.Clamp(secondSaturation, .25, .75);
        Color accent = Hsl(h, s * .85, .73), secondary = Hsl(secondHue, secondSaturation * .75, .65);
        Color top = Hsl(h, s * .7, .135), text = Hsl(h, s * .035, .98);
        Color glow = Alpha(Hsl(h, s, .42), 75), secondGlow = Alpha(Hsl(secondHue, secondSaturation, .32), 42);
        Color brightest = Composite(secondGlow, Composite(glow, top));
        Colors = new Dictionary<ThemeColor, Color> {
            [ThemeColor.Base] = Hsl(h, s * .55, .037), [ThemeColor.Top] = top,
            [ThemeColor.Bottom] = Hsl(secondHue, secondSaturation * .55, .022),
            [ThemeColor.Glow] = glow, [ThemeColor.GlowSecondary] = secondGlow,
            [ThemeColor.Accent] = accent, [ThemeColor.AccentClear] = Alpha(accent, 0),
            [ThemeColor.Text] = text, [ThemeColor.Muted] = EnsureContrast(Hsl(h, s * .16, .7), brightest, 4.5),
            [ThemeColor.Progress] = Mix(text, accent, .35), [ThemeColor.Track] = Alpha(accent, 47),
            [ThemeColor.Glass] = Alpha(secondary, 20), [ThemeColor.Stroke] = Alpha(accent, 155),
            [ThemeColor.Popup] = Hsl(h, s * .2, .11)
        };
    }
    internal Color this[ThemeColor key] => Colors[key];
    internal static Color Alpha(Color c, byte a) => Color.FromArgb(a, c.R, c.G, c.B);
    internal static Color Composite(Color front, Color back) => Mix(back, front, front.A / 255d);
    internal static Color Mix(Color a, Color b, double t) => Color.FromRgb((byte)Math.Round(a.R + (b.R - a.R) * t), (byte)Math.Round(a.G + (b.G - a.G) * t), (byte)Math.Round(a.B + (b.B - a.B) * t));
    internal static Color Unpack(uint rgb) => Color.FromRgb((byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);
    internal static uint Pack(Color c) => (uint)(c.R << 16 | c.G << 8 | c.B);
    internal static (double H, double S, double L) ToHsl(Color c)
    {
        double r = c.R / 255d, g = c.G / 255d, b = c.B / 255d;
        double max = Math.Max(r, Math.Max(g, b)), min = Math.Min(r, Math.Min(g, b)), d = max - min, l = (max + min) / 2;
        if (d < .0001) return (0, 0, l);
        double h = max == r ? (g - b) / d + (g < b ? 6 : 0) : max == g ? (b - r) / d + 2 : (r - g) / d + 4;
        return (h * 60, d / (1 - Math.Abs(2 * l - 1)), l);
    }
    internal static Color Hsl(double hue, double saturation, double lightness)
    {
        double h = (hue % 360 + 360) % 360 / 60, c = (1 - Math.Abs(2 * lightness - 1)) * saturation;
        double x = c * (1 - Math.Abs(h % 2 - 1)), m = lightness - c / 2;
        var (r, g, b) = h switch { < 1 => (c, x, 0d), < 2 => (x, c, 0d), < 3 => (0d, c, x), < 4 => (0d, x, c), < 5 => (x, 0d, c), _ => (c, 0d, x) };
        return Color.FromRgb((byte)Math.Round((r + m) * 255), (byte)Math.Round((g + m) * 255), (byte)Math.Round((b + m) * 255));
    }
    internal static double Luminance(Color c)
    {
        static double Linear(byte b) { double v = b / 255d; return v <= .04045 ? v / 12.92 : Math.Pow((v + .055) / 1.055, 2.4); }
        return .2126 * Linear(c.R) + .7152 * Linear(c.G) + .0722 * Linear(c.B);
    }
    internal static double Contrast(Color a, Color b) => (Math.Max(Luminance(a), Luminance(b)) + .05) / (Math.Min(Luminance(a), Luminance(b)) + .05);
    static Color EnsureContrast(Color c, Color background, double minimum)
    {
        while (Contrast(c, background) < minimum && c != System.Windows.Media.Colors.White) c = Mix(c, System.Windows.Media.Colors.White, .12);
        return c;
    }
}

record AlbumArtwork(BitmapSource? Image, AlbumTheme Theme, string Hash, bool CacheHit);

sealed class AlbumThemeCache
{
    readonly string _path;
    readonly Dictionary<string, ThemeSeed> _seeds;
    internal int Analyses { get; private set; }
    internal AlbumThemeCache(string path)
    {
        _path = path;
        try { _seeds = File.Exists(path) && new FileInfo(path).Length < 512_000 ? JsonSerializer.Deserialize<Dictionary<string, ThemeSeed>>(File.ReadAllText(path)) ?? new() : new(); }
        catch { _seeds = new(); }
        if (_seeds.Count > 512) _seeds.Clear();
    }
    internal AlbumArtwork Load(byte[]? bytes)
    {
        if (bytes == null || bytes.Length == 0 || bytes.Length > 10 * 1024 * 1024) return new(null, AlbumTheme.Default, "missing", false);
        try {
            string hash = Convert.ToHexString(SHA256.HashData(bytes));
            using var stream = new MemoryStream(bytes);
            var image = new BitmapImage(); image.BeginInit(); image.CacheOption = BitmapCacheOption.OnLoad;
            image.DecodePixelWidth = 900; image.StreamSource = stream; image.EndInit(); image.Freeze();
            if (_seeds.TryGetValue(hash, out var cached)) return new(image, new AlbumTheme(cached), hash, true);
            ThemeSeed seed = Analyze(image); Analyses++; _seeds[hash] = seed;
            if (_seeds.Count > 512) _seeds.Remove(_seeds.Keys.First());
            try {
                Directory.CreateDirectory(Path.GetDirectoryName(_path)!);
                File.WriteAllText(_path + ".tmp", JsonSerializer.Serialize(_seeds)); File.Move(_path + ".tmp", _path, true);
            }
            catch { /* Read-only storage must not prevent playback or theming. */ }
            return new(image, new AlbumTheme(seed), hash, false);
        }
        catch { return new(null, AlbumTheme.Default, "invalid", false); }
    }
    internal static ThemeSeed Analyze(BitmapSource source)
    {
        var small = new TransformedBitmap(source, new ScaleTransform(48d / source.PixelWidth, 48d / source.PixelHeight));
        var pixels = new FormatConvertedBitmap(small, PixelFormats.Bgra32, null, 0);
        int stride = pixels.PixelWidth * 4; var data = new byte[stride * pixels.PixelHeight]; pixels.CopyPixels(data, stride, 0);
        var bins = new double[12, 4]; int chromatic = 0, total = 0;
        for (int i = 0; i < data.Length; i += 4) {
            if (data[i + 3] < 200) continue;
            total++; var color = Color.FromRgb(data[i + 2], data[i + 1], data[i]);
            var (h, s, l) = AlbumTheme.ToHsl(color);
            if (s < .15 || l < .035 || l > .94) continue;
            chromatic++; int bin = (int)Math.Round(h / 30) % 12;
            double weight = (.3 + .7 * s) * (.6 + .4 * (1 - Math.Abs(l - .5) * 2));
            bins[bin, 0] += weight; bins[bin, 1] += color.R * weight; bins[bin, 2] += color.G * weight; bins[bin, 3] += color.B * weight;
        }
        if (total == 0 || chromatic < total * .06) return AlbumTheme.Default.Seed;
        int first = Enumerable.Range(0, 12).MaxBy(i => bins[i, 0]);
        int second = Enumerable.Range(0, 12).Where(i => Math.Min(Math.Abs(i - first), 12 - Math.Abs(i - first)) >= 2).MaxBy(i => bins[i, 0]);
        Color Average(int bin) => Color.FromRgb((byte)(bins[bin, 1] / bins[bin, 0]), (byte)(bins[bin, 2] / bins[bin, 0]), (byte)(bins[bin, 3] / bins[bin, 0]));
        Color primary = Average(first); var (hue, saturation, _) = AlbumTheme.ToHsl(primary);
        double allWeight = Enumerable.Range(0, 12).Sum(i => bins[i, 0]);
        if (bins[first, 0] / allWeight < .18) primary = AlbumTheme.Hsl(hue, saturation * .65, .45);
        Color secondary = bins[second, 0] > allWeight * .10 ? Average(second) : AlbumTheme.Hsl(hue, saturation * .5, .4);
        return new(AlbumTheme.Pack(primary), AlbumTheme.Pack(secondary), false);
    }
}
