using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace MusicPortrait;

sealed class VinylRecord : FrameworkElement
{
    readonly ThemeBrushes _theme;
    readonly AnimationClock _rotation;
    readonly ScaleTransform _scale = new(1, 1);
    readonly RotateTransform _rotate = new();
    bool _playing;
    internal bool IsSpinning => _playing;
    internal double RotationAngle => _rotate.Angle;
    internal VinylRecord(ThemeBrushes theme)
    {
        _theme = theme; Width = Height = 246; IsHitTestVisible = false;
        CacheMode = new BitmapCache { RenderAtScale = 2 };
        RenderTransformOrigin = new Point(.5, .5);
        var transforms = new TransformGroup(); transforms.Children.Add(_rotate); transforms.Children.Add(_scale); RenderTransform = transforms;
        _rotation = (AnimationClock)new DoubleAnimation(0, 360, TimeSpan.FromSeconds(48)) { RepeatBehavior = RepeatBehavior.Forever }.CreateClock(true);
        _rotate.ApplyAnimationClock(RotateTransform.AngleProperty, _rotation); _rotation.Controller!.Pause();
    }
    internal void SetCompactness(double mode) => _scale.ScaleX = _scale.ScaleY = 1 - .2 * mode;
    internal void SetPlaying(bool playing)
    {
        playing &= IsVisible && SystemParameters.ClientAreaAnimation;
        if (_playing == playing) return; _playing = playing;
        if (playing) _rotation.Controller!.Resume(); else _rotation.Controller!.Pause();
    }
    protected override void OnRender(DrawingContext dc)
    {
        var center = new Point(123, 123);
        dc.DrawEllipse(_theme[ThemeColor.Base], new Pen(_theme[ThemeColor.Stroke], 1), center, 121, 121);
        dc.PushOpacity(.16);
        var groove = new Pen(_theme[ThemeColor.Muted], .45);
        for (int r = 44; r < 118; r += 3) dc.DrawEllipse(null, groove, center, r, r);
        dc.Pop();
        dc.PushOpacity(.10);
        dc.DrawGeometry(_theme[ThemeColor.Accent], null, Geometry.Parse("M123,123 L30,48 A120,120 0 0 1 95,7 Z M123,123 L217,198 A120,120 0 0 1 152,239 Z"));
        dc.Pop();
        // A broken, off-center sheen gives the grooves a directional glint as the record turns.
        dc.PushOpacity(.28);
        dc.DrawGeometry(_theme[ThemeColor.Text], null, Geometry.Parse("M112,43 C80,46 54,67 43,101 C61,88 78,79 99,74 C104,63 109,51 112,43 Z"));
        dc.Pop();
        dc.PushOpacity(.34);
        var sheen = new Pen(_theme[ThemeColor.Text], .9);
        dc.DrawGeometry(null, sheen, Geometry.Parse("M46,103 C58,90 72,81 88,75 M52,111 C63,101 74,94 86,90 M159,48 C177,57 190,72 197,91"));
        dc.Pop();
        dc.DrawEllipse(_theme[ThemeColor.Glass], new Pen(_theme[ThemeColor.Track], 1), center, 37, 37);
        dc.DrawEllipse(_theme[ThemeColor.Accent], null, center, 7, 7);
        dc.DrawEllipse(_theme[ThemeColor.Base], null, center, 3, 3);
    }
}
