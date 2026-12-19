using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace MusicPortrait;

sealed class ThemeBrushes
{
    readonly List<(Animatable Target, DependencyProperty Property, ThemeColor Key)> _bindings = new();
    readonly Dictionary<ThemeColor, SolidColorBrush> _solid = new();
    readonly DispatcherTimer _commitTimer;
    internal AlbumTheme Theme { get; private set; } = AlbumTheme.Default;
    internal SolidColorBrush this[ThemeColor key] => _solid[key];
    internal LinearGradientBrush Background { get; }
    internal RadialGradientBrush Halo { get; }
    internal RadialGradientBrush SecondaryHalo { get; }
    internal LinearGradientBrush Wave { get; }
    internal LinearGradientBrush Lyrics { get; }
    internal ThemeBrushes()
    {
        _commitTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(900) };
        _commitTimer.Tick += (_, _) => {
            _commitTimer.Stop();
            foreach (var (target, property, key) in _bindings) HoldColor(target, property, Theme[key]);
        };
        foreach (ThemeColor key in Enum.GetValues<ThemeColor>()) {
            var brush = new SolidColorBrush(Theme[key]); _solid[key] = brush; Bind(brush, SolidColorBrush.ColorProperty, key);
        }
        Background = new LinearGradientBrush(new GradientStopCollection {
            Stop(ThemeColor.Top, 0), Stop(ThemeColor.Base, .55), Stop(ThemeColor.Bottom, 1)
        }, new Point(0, 0), new Point(0, 1));
        Halo = new RadialGradientBrush(new GradientStopCollection { Stop(ThemeColor.Glow, 0), Stop(ThemeColor.AccentClear, 1) });
        SecondaryHalo = new RadialGradientBrush(new GradientStopCollection { Stop(ThemeColor.GlowSecondary, 0), Stop(ThemeColor.AccentClear, 1) });
        Halo.Center = Halo.GradientOrigin = new Point(.28, .16); Halo.RadiusX = .9; Halo.RadiusY = .7;
        SecondaryHalo.Center = SecondaryHalo.GradientOrigin = new Point(.85, .7); SecondaryHalo.RadiusX = .85; SecondaryHalo.RadiusY = .65;
        Wave = new LinearGradientBrush(new GradientStopCollection {
            Stop(ThemeColor.AccentClear, 0), Stop(ThemeColor.Accent, .22), Stop(ThemeColor.Text, .5),
            Stop(ThemeColor.Accent, .78), Stop(ThemeColor.AccentClear, 1)
        }, new Point(0, 0), new Point(1, 0));
        // Keep the gradient stops directly registered with the theme bindings.
        Lyrics = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(1, 1) };
        Lyrics.GradientStops.Add(Stop(ThemeColor.Accent, 0));
        Lyrics.GradientStops.Add(Stop(ThemeColor.Progress, .5));
        Lyrics.GradientStops.Add(Stop(ThemeColor.Accent, 1));
    }
    // Move only the colour field; glyph positions and lyric layout remain stable.
    internal void UpdateLyricsFlow(double seconds)
    {
        if (!SystemParameters.ClientAreaAnimation) return;
        double phase = seconds * Math.PI / 9;
        Lyrics.GradientStops[1].Offset = .5 + .23 * Math.Sin(phase);
        Lyrics.StartPoint = new Point(-.12 + .12 * Math.Sin(phase * .63), .15 + .22 * Math.Cos(phase * .81));
        Lyrics.EndPoint = new Point(1.12 + .12 * Math.Sin(phase * .63), .85 + .22 * Math.Sin(phase * .81));
    }
    GradientStop Stop(ThemeColor key, double offset)
    {
        var stop = new GradientStop(Theme[key], offset); Bind(stop, GradientStop.ColorProperty, key); return stop;
    }
    internal void Bind(Animatable target, DependencyProperty property, ThemeColor key)
    {
        HoldColor(target, property, Theme[key]); _bindings.Add((target, property, key));
    }
    // WPF templates/drawing caches may otherwise freeze shared theme resources.
    // An unchanging clock keeps them mutable, without a per-frame animation.
    static void HoldColor(Animatable target, DependencyProperty property, Color color)
    {
        target.BeginAnimation(property, null);
        target.SetValue(property, color);
        target.BeginAnimation(property, new ColorAnimation(color, color, Duration.Forever), HandoffBehavior.SnapshotAndReplace);
    }
    internal void Apply(AlbumTheme theme, bool animate)
    {
        _commitTimer.Stop();
        Theme = theme;
        foreach (var (target, property, key) in _bindings) {
            Color from = (Color)target.GetValue(property), to = theme[key];
            if (animate && from != to) target.BeginAnimation(property, new ColorAnimation(from, to, TimeSpan.FromMilliseconds(850)) {
                EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut }
            }, HandoffBehavior.SnapshotAndReplace);
            else HoldColor(target, property, to);
        }
        if (animate) _commitTimer.Start();
    }
}
