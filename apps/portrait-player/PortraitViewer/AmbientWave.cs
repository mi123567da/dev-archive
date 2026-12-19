using System.Windows;
using System.Windows.Media;


namespace MusicPortrait;

// A small ambient ornament driven by output level, not a frequency spectrum.
sealed class AmbientWave : FrameworkElement
{
    double _phase, _lastFrame;
    Pen _line = null!, _glow = null!;
    internal double Energy { get; private set; }
    internal double Amplitude => 1.5 + 40 * Math.Sqrt(Energy);

    internal AmbientWave(ThemeBrushes theme)
    {
        Width = 520; Height = 96; IsHitTestVisible = false;
        _line = new Pen(theme.Wave, 1.7) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
        _glow = new Pen(theme.Wave, 8) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
    }
    internal void Update(double peak, bool playing, double now)
    {
        double elapsed = _lastFrame == 0 ? .05 : Math.Clamp(now - _lastFrame, 0, 1); _lastFrame = now;
        double target = playing ? Math.Sqrt(Math.Clamp(peak, 0, 1)) : 0;
        double rate = target > Energy ? 6 : 2.5;
        Energy += (target - Energy) * (1 - Math.Exp(-rate * elapsed));
        if (Energy < .001) Energy = 0;
        if (playing) _phase += elapsed * (1.4 + Energy * .9);
        if (IsVisible && (playing || Energy > 0)) InvalidateVisual();
    }

    protected override void OnRender(DrawingContext dc)
    {
        base.OnRender(dc);
        for (int layer = 2; layer >= 0; layer--) {
            var geometry = new StreamGeometry();
            using (var ctx = geometry.Open()) {
                for (int i = 0; i <= 80; i++) {
                    double t = i / 80d, envelope = Math.Pow(Math.Sin(Math.PI * t), 2);
                    double wave = Math.Sin(t * Math.PI * 4 - _phase + layer * .9) * .78
                        + Math.Sin(t * Math.PI * 6 + _phase * .65 + layer * .5) * .22;
                    var point = new Point(t * ActualWidth, ActualHeight / 2 + wave * envelope * Amplitude * (1 - layer * .17));
                    if (i == 0) ctx.BeginFigure(point, false, false); else ctx.LineTo(point, true, false);
                }
            }
            geometry.Freeze();
            if (layer == 0) { dc.PushOpacity(.06 + Energy * .06); dc.DrawGeometry(null, _glow, geometry); dc.Pop(); }
            dc.PushOpacity((layer == 0 ? .8 : .28) * (.45 + Energy * .55));
            dc.DrawGeometry(null, _line, geometry); dc.Pop();
        }
    }
}

