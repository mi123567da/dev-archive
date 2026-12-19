using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using System.Windows.Media.Effects;
using System.Windows.Threading;

using Lyricify.Lyrics.Helpers;
using Lyricify.Lyrics.Models;
using Microsoft.Data.Sqlite;
using Microsoft.VisualBasic;
using Windows.Media.Control;
using Windows.Storage.Streams;
using Microsoft.International.Converters.TraditionalChineseToSimplifiedConverter;

[assembly: System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]

namespace MusicPortrait;

[System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]
static class Program
{
    internal static readonly string BaseDir = AppContext.BaseDirectory;
    internal static readonly string FusionDir = Path.GetFullPath(Path.Combine(BaseDir, "../LyricifyFusion/App"));
    [STAThread] static void Main(string[] args)
    {
        LyricLookup.ConfigureNetwork();
        if (args.Length == 5 && args[0] == "--cache-history") {
            try { MediaCacheImport.Run(args[1], args[2], args[3], args[4]).GetAwaiter().GetResult(); }
            catch (Exception ex) { Log("MEDIA-IMPORT FAIL: " + ex); Environment.ExitCode = 1; }
            return;
        }
        if (args.Length >= 3 && args[0] == "--prefetch") {
            try { LyricLookup.Prefetch(args[1], args[2]).GetAwaiter().GetResult(); }
            catch (Exception ex) { Log("PREFETCH FAIL: " + ex); Environment.ExitCode = 1; }
            return;
        }
        if (args.Contains("--self-test")) {
            _ = new Application(); using var signal = new EventWaitHandle(false, EventResetMode.AutoReset);
            var test = new PortraitWindow(signal); test.SelfTest(); test.Close(); return;
        }
        if (args.Length > 1 && args[0] == "--theme-check") {
            try { _ = new Application(); ThemeChecks.Run(args[1]); }
            catch (Exception ex) { Log("THEME-CHECK FAIL: " + ex); Environment.ExitCode = 1; }
            return;
        }
        if (args.Contains("--network-test")) { try { PortraitWindow.NetworkTest(args); } catch (Exception ex) { Log("NETWORK-TEST FAIL: " + ex); Environment.ExitCode = 1; } return; }
        using var mutex = new Mutex(true, @"Local\Codex.MusicPortrait", out bool owner);
        if (!owner) {
            if (args.Contains("--quit")) File.WriteAllText(Path.Combine(BaseDir, "quit-request"), "");
            else if (args.Contains("--capture")) File.WriteAllText(Path.Combine(BaseDir, "capture-request"), "");
            else if (!args.Contains("--watch")) Signal(args.Contains("--listen") ? @"Local\Codex.MusicPortrait.Listen" : @"Local\Codex.MusicPortrait.Show");
            return;
        }
        if (args.Contains("--quit")) return;
        File.Delete(Path.Combine(BaseDir, "quit-request"));
        using var showEvent = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\Codex.MusicPortrait.Show");
        using var listenEvent = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\Codex.MusicPortrait.Listen");
        SQLitePCL.Batteries_V2.Init();
        var app = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
        var win = new PortraitWindow(showEvent, args.Contains("--watch"), listenEvent, args.Contains("--listen"));
        app.SessionEnding += (_, _) => win.AllowExit();
        AppDomain.CurrentDomain.UnhandledException += (_, e) => Log("Unhandled exit: " + e.ExceptionObject);
        app.DispatcherUnhandledException += (_, e) => Log("Dispatcher exit: " + e.Exception);
        app.Exit += (_, e) => Log("Application exit: " + e.ApplicationExitCode);
        if (args.Contains("--self-test")) { win.SelfTest(); return; }
        app.Run(win);
    }
    static void Signal(string name)
    {
        for (int attempt = 0; attempt < 40; attempt++) {
            if (EventWaitHandle.TryOpenExisting(name, out var signal)) { using (signal) signal.Set(); return; }
            Thread.Sleep(50);
        }
        Log("Unable to signal running instance: " + name);
    }
    internal static string Simplify(string s)
    {
        return ChineseConverter.Convert(s, ChineseConversionDirection.TraditionalToSimplified);
    }
    internal static string TitleKey(string text)
    {
        string normalized = Simplify(text).Normalize(NormalizationForm.FormKC);
        string key = string.Concat(normalized.Where(char.IsLetterOrDigit)).ToUpperInvariant();
        return key.Length > 0 ? key : normalized.Trim();
    }
    internal static bool ArtistsMatch(string a, string b)
    {
        string left = TitleKey(a), right = TitleKey(b);
        return left.Length > 0 && right.Length > 0 && (left.Contains(right) || right.Contains(left));
    }
    static readonly Regex TrailingBracketRegex = new(@"\s*(?:\(([^()]*)\)|（([^（）]*)）|\[([^\[\]]*)\]|【([^【】]*)】)\s*$", RegexOptions.Compiled);
    static readonly Regex BracketFeaturePrefixRegex = new(@"^(?:(?:feat|ft|featuring)(?:\.\s*|\s+)|with\s+)\S", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    static readonly Regex VersionMarkerRegex = new(@"(?:\b(?:live|remix|acoustic|inst|instrumental|dj|ver|version)\b|伴奏|纯音乐)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    static readonly Regex TrailingUnbracketedFeatureRegex = new(@"\s+(?:feat|ft|featuring)(?:\.\s*\S.*|\s+\S.*)$", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    internal static string StripFeatureTag(string title)
    {
        if (string.IsNullOrWhiteSpace(title)) return title?.Trim() ?? "";
        string current = title.Trim();
        while (true)
        {
            var m = TrailingBracketRegex.Match(current);
            if (m.Success)
            {
                string inner = (m.Groups[1].Success ? m.Groups[1].Value :
                                m.Groups[2].Success ? m.Groups[2].Value :
                                m.Groups[3].Success ? m.Groups[3].Value : m.Groups[4].Value).Trim();
                if (BracketFeaturePrefixRegex.IsMatch(inner) && !VersionMarkerRegex.IsMatch(inner))
                {
                    string stripped = current[..m.Index].Trim();
                    if (!string.IsNullOrWhiteSpace(stripped)) { current = stripped; continue; }
                }
                break;
            }
            var u = TrailingUnbracketedFeatureRegex.Match(current);
            if (u.Success && !VersionMarkerRegex.IsMatch(u.Value)
                && u.Value.IndexOfAny(new[] { ')', '）', ']', '】' }) < 0)
            {
                string stripped = current[..u.Index].Trim();
                if (!string.IsNullOrWhiteSpace(stripped)) { current = stripped; continue; }
            }
            break;
        }
        return string.IsNullOrWhiteSpace(current) ? title.Trim() : current;
    }
    static readonly object LogLock = new();
    internal static void Log(string s)
    {
        try { lock (LogLock) File.AppendAllText(Path.Combine(BaseDir, "viewer.log"), $"{DateTimeOffset.Now:O} {s}\n"); }
        catch (Exception ex) { Debug.WriteLine(ex.Message); }
    }
}

[System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]
sealed class PortraitWindow : Window
{
    readonly EventWaitHandle _showEvent;
    readonly EventWaitHandle? _listenEvent;
    readonly bool _listenOnStart;
    MusicTray? _tray;
    NativeMusicBackground? _nativeBackground;
    bool _keepRunning, _allowExit, _autoShowOnPlayback, _listenRequested, _selectionShown;
    double _listenDeadline, _nextLaunchAttempt, _nextPlayAttempt, _nextProcessCheck;
    int _launchAttempts;
    int _musicProcessId;
    bool _restoreViewerOnReconnect;
    readonly ThemeBrushes _theme = new();
    readonly AlbumThemeCache _themeCache = new(Path.Combine(Program.BaseDir, "album-theme-cache-v1.json"));
    readonly LyricDiskCache _lyricCache = new(Path.Combine(Program.BaseDir, "lyrics-cache"));
    readonly MediaDiskCache _mediaCache = new(Path.Combine(Program.BaseDir, "media-cache"));
    string _songAlbum = "", _mediaCacheTrack = "", _artworkSource = "none";
    string _lyricSource = "none";
    readonly Image _cover = new() { Width = 264, Height = 264, Stretch = Stretch.UniformToFill };
    readonly Image _albumBackdrop = new() { Width = 600, Height = 960, Stretch = Stretch.Fill, Opacity = .85, IsHitTestVisible = false };
    readonly FontFamily _lyricFont = new(new Uri(Program.BaseDir), "./Fonts/#GenSenRounded2 TW M");
    readonly VinylRecord _record;
    readonly DropShadowEffect _activeLyricGlow = new() { BlurRadius = 9, ShadowDepth = 0, Opacity = .22 };
    string _artworkHash = "missing";
    double _nextArtworkCheck;
    bool _themeCacheHit;
    bool _hasArtworkTheme;
    readonly TextBlock _title = Text("打开 Apple Music", 43, FontWeights.Normal);
    readonly TextBlock _artist = Text("音乐播放后会自动同步", 19, FontWeights.Normal);
    readonly TextBlock[] _lyrics = Enumerable.Range(0, 4).Select(_ => Text("", 24, FontWeights.Normal)).ToArray();
    readonly Button[] _lyricButtons = new Button[4];
    readonly Button _returnToPlaying;
    readonly LyricBrowseState _lyricBrowse = new();
    int _displayAnchor = int.MinValue;
    bool _renderedBrowsing;
    int _lastLyricSeekIndex = -1;
    double _lastLyricSeekTime;
    readonly Border _progress = new() { Width = 372, Height = 5, CornerRadius = new CornerRadius(3) };
    readonly Border _progressFill = new() { Height = 6, Width = 0, CornerRadius = new CornerRadius(3), HorizontalAlignment = HorizontalAlignment.Left,
        Background = Brushes.White };
    readonly Border _progressThumb = new() { Width = 10, Height = 10, CornerRadius = new CornerRadius(5), HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center };
    readonly Slider _seekSlider;
    bool _updatingSeek, _isSeeking;
    double _seekPosition;
    int _seekVersion;
    string _seekTrack = "";
    readonly TextBlock _elapsed = Text("0:00", 14, FontWeights.Normal);
    readonly TextBlock _duration = Text("-0:00", 14, FontWeights.Normal);
    readonly Button _play, _previous, _next;
    readonly DispatcherTimer _timer;
    readonly PlaybackClock _clock = new();
    readonly OutputLevelMeter _outputMeter = new();
    readonly AmbientWave _ambientWave;
    double _outputPeak;
    readonly bool _watchMode;
    readonly Grid _layoutRoot;
    readonly StackPanel _lyricsPanel;
    readonly Button _lyricsToggle;
    readonly ScaleTransform _coverScale = new(1, 1);
    readonly TranslateTransform _coverOffset = new(-22, 0), _titleOffset = new(), _artistOffset = new();
    readonly TranslateTransform _progressOffset = new(), _timesOffset = new(), _controlsOffset = new(), _waveOffset = new();
    bool _lyricsVisible = true;
    static readonly DependencyProperty LyricsModeProperty = DependencyProperty.Register("LyricsMode", typeof(double), typeof(PortraitWindow),
        new PropertyMetadata(0d, (d, e) => ((PortraitWindow)d).ApplyLyricsLayout((double)e.NewValue)));
    bool? _lastPlaying;
    DateTime _lastPoll = DateTime.MinValue, _lastState = DateTime.MinValue;
    bool _pendingMinimize;
    GlobalSystemMediaTransportControlsSessionManager? _manager;
    GlobalSystemMediaTransportControlsSession? _session;
    List<(double Time, string Text)> _lines = new();
    string _track = "", _songTitle = "", _songArtist = "", _assetFingerprint = "";
    readonly LyricRetryState _lyricRetry = new();
    string _lyricsStatus = "正在匹配歌词…";
    int _lineIndex = int.MinValue;
    bool _busy, _closing;
    double _position, _length;
    DateTime _lastCache = DateTime.MinValue, _lastReconcile = DateTime.MinValue;
    nint _lastNativeFull;
    Native.Rect _monitor;
    Brush Quiet => _theme[ThemeColor.Muted];
    Brush White => _theme[ThemeColor.Text];
    Brush Accent => _theme.Lyrics;

    internal PortraitWindow(EventWaitHandle showEvent, bool watchMode = false, EventWaitHandle? listenEvent = null, bool listenOnStart = false)
    {
        _showEvent = showEvent;
        _watchMode = watchMode;
        _listenEvent = listenEvent; _listenOnStart = listenOnStart;
        _ambientWave = new AmbientWave(_theme); _record = new VinylRecord(_theme);
        _theme.Bind(_activeLyricGlow, DropShadowEffect.ColorProperty, ThemeColor.Accent);
        _timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(50) };
        Title = "竖屏音乐 · 四行歌词";
        ShowInTaskbar = false;
        Width = 600; Height = 960; WindowStyle = WindowStyle.None; ResizeMode = ResizeMode.NoResize;
        AllowsTransparency = true; UseLayoutRounding = true; SnapsToDevicePixels = true;
        SourceInitialized += (_, _) => Native.RemoveFrame(new WindowInteropHelper(this).Handle);
        Background = _theme[ThemeColor.Base];
        Foreground = White;
        var canvas = new Grid { Width = 600, Height = 960, Background = _theme.Background, ClipToBounds = true };
        _layoutRoot = canvas;
        canvas.Children.Add(_albumBackdrop);
        canvas.Children.Add(new Border { Background = new LinearGradientBrush(new GradientStopCollection {
            new GradientStop(Color.FromArgb(38, 0, 0, 0), 0), new GradientStop(Color.FromArgb(110, 0, 0, 0), .5),
            new GradientStop(Color.FromArgb(185, 0, 0, 0), 1)
        }, new Point(0, 0), new Point(0, 1)), IsHitTestVisible = false });
        canvas.Children.Add(new Border { Background = _theme.Halo, Opacity = .15, IsHitTestVisible = false });
        canvas.Children.Add(new Border { Background = _theme.SecondaryHalo, Opacity = .15, IsHitTestVisible = false });
        var artworkGroup = new Grid { Width = 440, Height = 264, HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 74, 0, 0) };
        _record.HorizontalAlignment = HorizontalAlignment.Left; _record.Margin = new Thickness(194, 9, 0, 0); artworkGroup.Children.Add(_record);
        var coverBorder = new Border { Width = 264, Height = 264, CornerRadius = new CornerRadius(13), Child = _cover,
            BorderBrush = _theme[ThemeColor.Stroke], BorderThickness = new Thickness(1),
            HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(90, 0, 0, 0),
            Effect = new DropShadowEffect { Color = Colors.Black, BlurRadius = 28, ShadowDepth = 9, Opacity = .25 } };
        _cover.Width = _cover.Height = 262;
        _cover.Clip = new RectangleGeometry(new Rect(0, 0, 262, 262), 12, 12); artworkGroup.Children.Add(coverBorder); canvas.Children.Add(artworkGroup);
        var coverTransforms = new TransformGroup(); coverTransforms.Children.Add(_coverScale); coverTransforms.Children.Add(_coverOffset);
        artworkGroup.RenderTransformOrigin = new Point(.5, .5); artworkGroup.RenderTransform = coverTransforms;
        _title.RenderTransform = _titleOffset; _artist.RenderTransform = _artistOffset;
        _title.FontFamily = _lyricFont; _title.FontWeight = FontWeights.Medium; _title.FontSize = 64.5;
        _title.TextAlignment = TextAlignment.Center; _title.Width = 530; _title.Height = 84;
        _title.Foreground = White;
        _title.HorizontalAlignment = HorizontalAlignment.Center; _title.VerticalAlignment = VerticalAlignment.Top; _title.Margin = new Thickness(0, 348, 0, 0);
        _artist.TextAlignment = TextAlignment.Center; _artist.Width = 530; _artist.Height = 44; _artist.FontSize = 28.5; _artist.FontFamily = _lyricFont; _artist.FontWeight = FontWeights.Medium;
        _artist.HorizontalAlignment = HorizontalAlignment.Center; _artist.VerticalAlignment = VerticalAlignment.Top;
        _artist.Foreground = Quiet; _artist.Margin = new Thickness(0, 438, 0, 0);
        canvas.Children.Add(_title); canvas.Children.Add(_artist);
        _progress.Background = _theme[ThemeColor.Track]; _progressFill.Background = _theme[ThemeColor.Progress];
        _progressThumb.Background = White;
        _progress.HorizontalAlignment = HorizontalAlignment.Left;
        _progress.VerticalAlignment = VerticalAlignment.Center; _progress.Child = _progressFill;
        var seekSurface = new Grid { Width = 372, Height = 26, Background = Brushes.Transparent, HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(114, 788, 0, 0), Cursor = System.Windows.Input.Cursors.Hand };
        canvas.Children.Add(seekSurface);
        seekSurface.RenderTransform = _progressOffset;
        _seekSlider = new Slider { Minimum = 0, Maximum = 1, Value = 0, IsMoveToPointEnabled = true, SmallChange = .005, LargeChange = .05 };
        _seekSlider.Resources["Theme.Accent"] = _theme[ThemeColor.Progress];
        _seekSlider.Resources["Theme.Track"] = _theme[ThemeColor.Track];
        _seekSlider.Resources["Theme.Text"] = White;
        _seekSlider.Template = SeekSliderTemplate();
        System.Windows.Automation.AutomationProperties.SetName(_seekSlider, "播放进度");
        seekSurface.Children.Add(_seekSlider);
        // Capture the entire track: clicking anywhere must start a drag, not only the tiny thumb.
        _seekSlider.PreviewMouseLeftButtonDown += (_, e) => {
            if (_length <= 0) return;
            e.Handled = true; _isSeeking = true; _seekTrack = _track;
            _seekSlider.CaptureMouse(); UpdatePointerSeek(e.GetPosition(_seekSlider).X);
            Program.Log("Pointer seek started.");
        };
        _seekSlider.PreviewMouseMove += (_, e) => {
            if (_isSeeking) { e.Handled = true; UpdatePointerSeek(e.GetPosition(_seekSlider).X); }
        };
        _seekSlider.ValueChanged += async (_, _) => {
            if (_updatingSeek) return;
            _seekPosition = _seekSlider.Value * _length;
            if (!_isSeeking) { _seekTrack = _track; await SeekTo(_seekPosition); }
            DrawPlayback();
        };
        _seekSlider.PreviewMouseLeftButtonUp += async (_, e) => {
            if (!_isSeeking) return;
            e.Handled = true; UpdatePointerSeek(e.GetPosition(_seekSlider).X);
            await FinishPointerSeek();
        };
        _seekSlider.LostMouseCapture += async (_, _) => { if (_isSeeking) await FinishPointerSeek(); };
        var times = new Grid { Width = 520, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(40, 789, 0, 0) };
        times.IsHitTestVisible = false;
        times.ColumnDefinitions.Add(new ColumnDefinition()); times.ColumnDefinitions.Add(new ColumnDefinition());
        _elapsed.Foreground = Quiet; _duration.Foreground = Quiet; _duration.HorizontalAlignment = HorizontalAlignment.Right;
        Grid.SetColumn(_duration, 1); times.Children.Add(_elapsed); times.Children.Add(_duration); canvas.Children.Add(times);
        times.RenderTransform = _timesOffset;
        var controls = new Grid { Width = 520, Height = 58, HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 845, 0, 0) };
        var transport = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center };
        _previous = TransportButton("previous", "上一首", async () => await SkipTrack(false));
        transport.Children.Add(_previous);
        _play = TransportButton("play", "播放或暂停", async () => {
            try {
                if (_session != null) await _session.TryTogglePlayPauseAsync();
                else StartListening();
            }
            catch (Exception ex) { Program.Log("Play connection lost: " + ex.Message); _session = null; _manager = null; StartListening(); }
        });
        transport.Children.Add(_play);
        _next = TransportButton("next", "下一首", async () => await SkipTrack(true));
        transport.Children.Add(_next);
        controls.Children.Add(transport); canvas.Children.Add(controls);
        controls.RenderTransform = _controlsOffset;
        var volumeButton = ActionButton("", "Apple Music 音量", () => { }, 18);
        volumeButton.Content = new TextBlock { Text = "\uE767", FontFamily = new FontFamily("Segoe MDL2 Assets"), FontSize = 19, Foreground = Quiet };
        volumeButton.HorizontalAlignment = HorizontalAlignment.Left; volumeButton.Width = 36;
        var volumeSlider = new Slider { Minimum = 0, Maximum = 100, Width = 150, TickFrequency = 1, IsMoveToPointEnabled = true };
        volumeSlider.Resources["Theme.Accent"] = _theme[ThemeColor.Accent];
        volumeSlider.Resources["Theme.Track"] = _theme[ThemeColor.Track];
        volumeSlider.Resources["Theme.Text"] = White;
        volumeSlider.Template = (ControlTemplate)System.Windows.Markup.XamlReader.Parse("""
            <ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="Slider">
              <Grid Height="24" Background="Transparent">
                <Track x:Name="PART_Track">
                  <Track.DecreaseRepeatButton><RepeatButton Command="Slider.DecreaseLarge"><RepeatButton.Template><ControlTemplate TargetType="RepeatButton"><Border Height="3" CornerRadius="2" Background="{DynamicResource Theme.Accent}"/></ControlTemplate></RepeatButton.Template></RepeatButton></Track.DecreaseRepeatButton>
                  <Track.IncreaseRepeatButton><RepeatButton Command="Slider.IncreaseLarge"><RepeatButton.Template><ControlTemplate TargetType="RepeatButton"><Border Height="3" CornerRadius="2" Background="{DynamicResource Theme.Track}"/></ControlTemplate></RepeatButton.Template></RepeatButton></Track.IncreaseRepeatButton>
                  <Track.Thumb><Thumb Width="10" Height="14"><Thumb.Template><ControlTemplate TargetType="Thumb"><Ellipse Width="10" Height="10" Fill="{DynamicResource Theme.Text}"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
                </Track>
              </Grid>
            </ControlTemplate>
            """);
        System.Windows.Automation.AutomationProperties.SetName(volumeSlider, "Apple Music 音量百分比");
        var volumeLabel = Text("", 13, FontWeights.Normal); volumeLabel.Margin = new Thickness(0, 0, 0, 10);
        var volumePanel = new StackPanel(); volumePanel.Children.Add(volumeLabel); volumePanel.Children.Add(volumeSlider);
        var volumePopup = new System.Windows.Controls.Primitives.Popup { PlacementTarget = volumeButton,
            Placement = System.Windows.Controls.Primitives.PlacementMode.Top, StaysOpen = false, AllowsTransparency = true,
            Child = new Border { Background = _theme[ThemeColor.Popup], BorderBrush = _theme[ThemeColor.Track], BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(10), Padding = new Thickness(16), Child = volumePanel } };
        bool initializingVolume = false;
        volumeButton.Click += (_, _) => {
            try {
                initializingVolume = true; var value = MusicVolume.Read();
                volumeSlider.IsEnabled = value.HasValue; volumeSlider.Value = (value ?? 0) * 100;
                volumeLabel.Text = value.HasValue ? $"音量 {volumeSlider.Value:0}%" : "播放音乐后可调节音量";
                volumePopup.IsOpen = !volumePopup.IsOpen;
            }
            catch (Exception ex) { Program.Log("Volume: " + ex.Message); }
            finally { initializingVolume = false; }
        };
        volumeSlider.ValueChanged += (_, _) => {
            if (initializingVolume) return;
            try { MusicVolume.Set(volumeSlider.Value / 100); volumeLabel.Text = $"音量 {volumeSlider.Value:0}%"; }
            catch (Exception ex) { Program.Log("Volume: " + ex.Message); }
        };
        controls.Children.Add(volumeButton);
        var queueButton = ActionButton("", "播放列表", async () => {
            OpenAppleMusic();
            for (int attempt = 0; attempt < 8; attempt++) {
                if (await Task.Run(NativeMusicSeek.OpenQueue)) { Program.Log("Native playback queue opened."); return; }
                await Task.Delay(250);
            }
            Program.Log("Queue panel unavailable; native Apple Music left open for selection.");
        }, 18);
        queueButton.Content = new TextBlock { Text = "\uE142", FontFamily = new FontFamily("Segoe MDL2 Assets"), FontSize = 19, Foreground = Quiet };
        queueButton.HorizontalAlignment = HorizontalAlignment.Right; queueButton.Width = 36;
        queueButton.Margin = new Thickness(0, 0, 55, 0); controls.Children.Add(queueButton);
        var lyricPanel = new StackPanel { Width = 460, HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(70, 500, 0, 0) };
        _lyricsPanel = lyricPanel;
        System.Windows.Automation.AutomationProperties.SetAutomationId(lyricPanel, "LyricsBrowser");
        lyricPanel.Background = Brushes.Transparent;
        lyricPanel.PreviewMouseWheel += (_, e) => {
            if (_lines.Count == 0) return;
            e.Handled = true;
            _lyricBrowse.Scroll(e.Delta, _lineIndex, _lines.Count, MonotonicSeconds);
            Program.Log($"Lyric browse: wheel={e.Delta}."); UpdateLines();
        };
        var lyricTemplate = (ControlTemplate)System.Windows.Markup.XamlReader.Parse("""
            <ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="Button">
              <Border Background="{TemplateBinding Background}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
            </ControlTemplate>
            """);
        for (int i = 0; i < _lyrics.Length; i++) {
            var line = _lyrics[i]; line.Height = double.NaN; line.FontFamily = _lyricFont;
            line.Margin = new Thickness(0);
            line.TextAlignment = TextAlignment.Center; line.Foreground = Quiet;
            var button = new Button { Content = line, Height = double.NaN, Width = 460, Padding = new Thickness(0),
                Background = Brushes.Transparent, BorderThickness = new Thickness(0), Template = lyricTemplate,
                Cursor = System.Windows.Input.Cursors.Hand, IsEnabled = false };
            int row = i;
            System.Windows.Automation.AutomationProperties.SetAutomationId(button, $"LyricLine{row}");
            button.Click += async (_, _) => { if (button.Tag is int at) await SeekLyric(at); };
            _lyricButtons[i] = button; lyricPanel.Children.Add(button);
        }
        _returnToPlaying = ActionButton("返回当前播放", "返回当前播放的歌词", () => {
            _lyricBrowse.Reset(); _displayAnchor = int.MinValue; UpdateLines();
        }, 13);
        _returnToPlaying.Width = 140; _returnToPlaying.Height = 30;
        _returnToPlaying.HorizontalAlignment = HorizontalAlignment.Left;
        _returnToPlaying.Visibility = Visibility.Hidden;
        System.Windows.Automation.AutomationProperties.SetAutomationId(_returnToPlaying, "ReturnToPlayingLyrics");
        lyricPanel.Children.Add(_returnToPlaying);
        canvas.Children.Add(lyricPanel);
        var lyricToggle = TransportButton("lyrics", "显示或隐藏歌词", () => SetLyricsVisible(!_lyricsVisible));
        _lyricsToggle = lyricToggle;
        lyricToggle.HorizontalAlignment = HorizontalAlignment.Right; lyricToggle.Margin = new Thickness(0); lyricToggle.Width = 42;
        lyricToggle.Background = _theme[ThemeColor.Glass]; controls.Children.Add(lyricToggle);
        _ambientWave.HorizontalAlignment = HorizontalAlignment.Center;
        _ambientWave.VerticalAlignment = VerticalAlignment.Top; _ambientWave.Margin = new Thickness(0, 698, 0, 0);
        _ambientWave.RenderTransform = _waveOffset;
        canvas.Children.Add(_ambientWave);
        var header = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 20, 25, 0) };
        header.Children.Add(ActionButton("♫", "打开 Apple Music", OpenAppleMusic, 18));
        header.Children.Add(ActionButton("—", "最小化歌词；再次点击启动入口恢复", () => { Hide(); }, 17));
        header.Children.Add(ActionButton("×", "收起播放器；后台继续待命", Hide, 22));
        header.Opacity = 0; header.MouseEnter += (_, _) => header.Opacity = 1; header.MouseLeave += (_, _) => header.Opacity = 0; canvas.Children.Add(header);
        Content = new Viewbox { Stretch = Stretch.Uniform, Child = canvas };
        if (_watchMode) { Opacity = 0; ShowActivated = false; }
        Loaded += async (_, _) => {
            if (_keepRunning) return;
            _monitor = Native.LeftMonitor();
            _keepRunning = true;
            _nativeBackground = new NativeMusicBackground(Dispatcher);
            _tray = new MusicTray(Dispatcher, StartListening, ShowViewer, OpenAppleMusic, _nativeBackground.ParkAll, _nativeBackground.QuitMusic, () => { AllowExit(); Close(); });
            if (_watchMode) { Hide(); Opacity = 1; }
            else if (_listenOnStart) StartListening();
            else { PlaceOnLeft(); EnsureApps(); _pendingMinimize = true; }
            await Poll(); _timer.Start();
            if (!_watchMode && !_listenOnStart) _nativeBackground.ParkAll();
            Program.Log($"Started portrait display; watch={_watchMode}, listen={_listenOnStart}.");
        };
        Closing += (_, e) => {
            if (_keepRunning && !_allowExit) { e.Cancel = true; Hide(); Program.Log("Window closed to background."); return; }
            _closing = true; _timer.Stop(); _nativeBackground?.Dispose(); _outputMeter.Dispose(); _tray?.Dispose(); Program.Log("Viewer shutting down.");
        };
        KeyDown += (_, e) => { if (e.Key == System.Windows.Input.Key.Escape) Hide(); };
        _timer.Tick += (_, _) => {
            if (File.Exists(Path.Combine(Program.BaseDir, "quit-request"))) { File.Delete(Path.Combine(Program.BaseDir, "quit-request")); AllowExit(); Close(); return; }
            if (_showEvent.WaitOne(0)) { ShowViewer(); EnsureApps(); _pendingMinimize = true; }
            if (_listenEvent?.WaitOne(0) == true) StartListening();
            if (MonotonicSeconds >= _nextProcessCheck) { _nextProcessCheck = MonotonicSeconds + 1; MonitorMusicProcess(); }
            DrawPlayback();
            if (File.Exists(Path.Combine(Program.BaseDir, "capture-request"))) { File.Delete(Path.Combine(Program.BaseDir, "capture-request")); SavePreview(); }
            if (DateTime.Now - _lastPoll > TimeSpan.FromMilliseconds(300)) { _lastPoll = DateTime.Now; _ = Poll(); }
        };
    }

    static TextBlock Text(string value, double size, FontWeight weight) => new()
    {
        Text = value, FontFamily = new FontFamily("HarmonyOS Sans SC, Noto Sans SC, Microsoft YaHei UI"), FontSize = size,
        FontWeight = weight, TextTrimming = TextTrimming.CharacterEllipsis, TextWrapping = TextWrapping.NoWrap,
        Foreground = Brushes.White, VerticalAlignment = VerticalAlignment.Center
    };
    Button ActionButton(string label, string name, Action action, double size)
    {
        var b = new Button { Content = label, ToolTip = name, Width = 55, Height = 44, FontSize = size, Foreground = White,
            Background = Brushes.Transparent, BorderThickness = new Thickness(0), Cursor = System.Windows.Input.Cursors.Hand, Focusable = false };
        System.Windows.Automation.AutomationProperties.SetName(b, name);
        b.Click += (_, _) => action(); return b;
    }
    static UIElement TransportIcon(string kind, Brush brush, double size = 25)
    {
        if (kind == "lyrics") {
            var icon = new Canvas { Width = 28, Height = 28 };
            icon.Children.Add(new System.Windows.Shapes.Path {
                Data = Geometry.Parse("M6,3 H22 Q25,3 25,6 V19 Q25,22 22,22 H14 L8,27 V22 H6 Q3,22 3,19 V6 Q3,3 6,3 Z"),
                Stroke = brush, StrokeThickness = 2, StrokeLineJoin = PenLineJoin.Round });
            icon.Children.Add(new System.Windows.Shapes.Path {
                Data = Geometry.Parse("M7,8 H11 V12 C11,15 9,16 7,16 V14 C8.5,14 9,13 9,12 H7 Z M15,8 H19 V12 C19,15 17,16 15,16 V14 C16.5,14 17,13 17,12 H15 Z"), Fill = brush });
            return new Viewbox { Width = size, Height = size, Child = icon };
        }
        var geometry = kind switch {
            "previous" => "M14,5 L1,14 L14,23 Z M27,5 L14,14 L27,23 Z",
            "next" => "M1,5 L14,14 L1,23 Z M14,5 L27,14 L14,23 Z",
            "pause" => "M7,5 H12 V23 H7 Z M17,5 H22 V23 H17 Z",
            _ => "M8,4 L25,14 L8,24 Z"
        };
        return new Viewbox { Width = size, Height = size, Child = new System.Windows.Shapes.Path { Data = Geometry.Parse(geometry), Fill = brush, Stretch = Stretch.Uniform } };
    }
    Button TransportButton(string kind, string name, Action action)
    {
        bool main = kind == "play";
        var b = ActionButton("", name, action, 20);
        b.Width = 48; b.Height = 44; b.Margin = new Thickness(5, 0, 5, 0);
        b.VerticalAlignment = VerticalAlignment.Center;
        b.Background = Brushes.Transparent;
        var border = new FrameworkElementFactory(typeof(Border)); border.SetValue(Border.CornerRadiusProperty, new CornerRadius(6));
        border.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BackgroundProperty));
        var content = new FrameworkElementFactory(typeof(ContentPresenter)); content.SetValue(HorizontalAlignmentProperty, HorizontalAlignment.Center); content.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        border.AppendChild(content); b.Template = new ControlTemplate(typeof(Button)) { VisualTree = border };
        b.Content = TransportIcon(kind, White, main ? 22 : 26);
        b.MouseEnter += (_, _) => b.Opacity = .78;
        b.MouseLeave += (_, _) => b.Opacity = 1;
        return b;
    }
    static ControlTemplate SeekSliderTemplate() => (ControlTemplate)System.Windows.Markup.XamlReader.Parse("""
        <ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="Slider">
          <Grid Height="26" Background="Transparent">
            <Track x:Name="PART_Track" Minimum="{TemplateBinding Minimum}" Maximum="{TemplateBinding Maximum}" Value="{TemplateBinding Value}">
              <Track.DecreaseRepeatButton><RepeatButton Command="Slider.DecreaseLarge"><RepeatButton.Template><ControlTemplate TargetType="RepeatButton"><Border Height="5" CornerRadius="3" Background="{DynamicResource Theme.Accent}"/></ControlTemplate></RepeatButton.Template></RepeatButton></Track.DecreaseRepeatButton>
              <Track.IncreaseRepeatButton><RepeatButton Command="Slider.IncreaseLarge"><RepeatButton.Template><ControlTemplate TargetType="RepeatButton"><Border Height="5" CornerRadius="3" Background="{DynamicResource Theme.Track}"/></ControlTemplate></RepeatButton.Template></RepeatButton></Track.IncreaseRepeatButton>
              <Track.Thumb><Thumb Width="16" Height="26"><Thumb.Template><ControlTemplate TargetType="Thumb"><Grid Background="Transparent"><Ellipse Width="10" Height="10" Fill="{DynamicResource Theme.Text}"/></Grid></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
            </Track>
          </Grid>
        </ControlTemplate>
        """);
    void SetLyricsVisible(bool visible, bool animate = true)
    {
        _lyricsVisible = visible;
        _lyricsToggle.Background = visible ? _theme[ThemeColor.Glass] : Brushes.Transparent;
        _lyricsPanel.IsHitTestVisible = visible;
        double target = visible ? 0 : 1;
        if (!animate || !SystemParameters.ClientAreaAnimation) {
            BeginAnimation(LyricsModeProperty, null); SetValue(LyricsModeProperty, target);
        }
        else BeginAnimation(LyricsModeProperty, new DoubleAnimation((double)GetValue(LyricsModeProperty), target, TimeSpan.FromMilliseconds(260)) {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseInOut }
        }, HandoffBehavior.SnapshotAndReplace);
    }
    void ApplyLyricsLayout(double mode)
    {
        _coverScale.ScaleX = _coverScale.ScaleY = 1 + .5 * mode;
        _record.SetCompactness(mode);
        _coverOffset.X = -22 * (1 - mode);
        _coverOffset.Y = 98 * mode;
        _titleOffset.Y = 178 * mode; _artistOffset.Y = 182 * mode;
        _progressOffset.Y = _timesOffset.Y = -52 * mode;
        _controlsOffset.Y = -53.5 * mode; _waveOffset.Y = -40 * mode;
        _lyricsPanel.Opacity = 1 - mode;
        _lyricsPanel.Visibility = mode >= .999 ? Visibility.Hidden : Visibility.Visible;
    }
    static double MonotonicSeconds => Stopwatch.GetTimestamp() / (double)Stopwatch.Frequency;
    void UpdatePointerSeek(double x)
    {
        _seekSlider.Value = Math.Clamp((x - 8) / Math.Max(1, _seekSlider.ActualWidth - 16), 0, 1);
        _seekPosition = _seekSlider.Value * _length;
        DrawPlayback();
    }
    async Task FinishPointerSeek()
    {
        double requested = _seekPosition;
        _isSeeking = false; _seekSlider.ReleaseMouseCapture();
        Program.Log($"Pointer drag completed: {requested:0.0}s.");
        await SeekTo(requested);
    }
    async Task SkipTrack(bool next)
    {
        if (_session == null) return;
        try {
            bool native = await Task.Run(() => NativeMusicSeek.Skip(next));
            bool accepted = native || (next ? await _session.TrySkipNextAsync() : await _session.TrySkipPreviousAsync());
            Program.Log($"{(next ? "Next" : "Previous")} requested: accepted={accepted}, native={native}, title={_songTitle}.");
        }
        catch (Exception ex) { Program.Log("Skip: " + ex.Message); }
    }
    async Task SeekTo(double position)
    {
        if (_session == null || _length <= 0 || _seekTrack != _track) return;
        int version = ++_seekVersion;
        try {
            double requested = Math.Clamp(position, 0, _length);
            var session = _session; string track = _track;
            bool accepted = await session.TryChangePlaybackPositionAsync((long)(requested * TimeSpan.TicksPerSecond));
            await Task.Delay(450);
            if (track != _track || version != _seekVersion) return;
            double reported = session.GetTimelineProperties().Position.TotalSeconds;
            // Apple Music can acknowledge SMTC without moving its native scrubber.
            if (Math.Abs(reported - requested) > 3) {
                bool fallback = await Task.Run(() => NativeMusicSeek.SetPosition(requested));
                Program.Log($"Seek native fallback: {fallback}; SMTC accepted={accepted}.");
                await Task.Delay(250);
            }
            if (track != _track || version != _seekVersion) return;
            var timeline = session.GetTimelineProperties();
            for (int attempt = 0; attempt < 12 && Math.Abs(timeline.Position.TotalSeconds - requested) > 4; attempt++) {
                await Task.Delay(200);
                if (track != _track || version != _seekVersion) return;
                timeline = session.GetTimelineProperties();
            }
            _clock.Observe(timeline.Position.TotalSeconds, timeline.LastUpdatedTime, _lastPlaying == true, _length, DateTimeOffset.UtcNow, MonotonicSeconds);
            Program.Log($"Seek confirmation: requested={requested:0.0}s, reported={timeline.Position.TotalSeconds:0.0}s, confirmed={Math.Abs(timeline.Position.TotalSeconds - requested) <= 4}.");
        }
        catch (Exception ex) { Program.Log("Seek: " + ex.Message); }
    }
    async Task SeekLyric(int at)
    {
        if (at < 0 || at >= _lines.Count || _session == null || _length <= 0) return;
        _lastLyricSeekIndex = at; _lastLyricSeekTime = _lines[at].Time;
        _seekTrack = _track; _lyricBrowse.Reset(); _displayAnchor = int.MinValue;
        Program.Log($"Lyric click: index={at}, requested={_lastLyricSeekTime:0.000}s.");
        await SeekTo(_lastLyricSeekTime); DrawPlayback();
    }
    void DrawPlayback()
    {
        _position = _isSeeking ? _seekPosition : _clock.Position(MonotonicSeconds);
        _progressFill.Width = 372 * Math.Clamp(_position / Math.Max(1, _length), 0, 1);
        _progressThumb.Margin = new Thickness(Math.Clamp(_progressFill.Width - 5, 0, 362), 0, 0, 0);
        if (!_isSeeking) { _updatingSeek = true; _seekSlider.Value = Math.Clamp(_position / Math.Max(1, _length), 0, 1); _updatingSeek = false; }
        _elapsed.Text = FormatTime(_position); _duration.Text = "-" + FormatTime(_length - _position); UpdateLines();
        UpdateAmbience();
        _record.SetPlaying(_lastPlaying == true && IsVisible && WindowState != WindowState.Minimized);
        if (DateTime.Now - _lastState > TimeSpan.FromSeconds(1))
        {
            _lastState = DateTime.Now;
            File.WriteAllText(Path.Combine(Program.BaseDir, "viewer-state.json"), JsonSerializer.Serialize(new {
                captured = DateTimeOffset.Now, title = _songTitle, artist = _songArtist, position = _position,
                duration = _length, playing = _lastPlaying, activeLine = _lineIndex,
                totalLines = _lines.Count, visible = IsVisible, lyrics = _lyrics.Select(l => l.Text).ToArray(),
                lyricBrowsing = _lyricBrowse.Browsing, lyricBrowseAnchor = _displayAnchor,
                lyricRows = _lyricButtons.Select(b => b.Tag is int at ? new { index = at, time = _lines[at].Time } : null).ToArray(),
                lastLyricSeekIndex = _lastLyricSeekIndex, lastLyricSeekTime = _lastLyricSeekTime,
                outputPeak = _outputPeak, ambientEnergy = _ambientWave.Energy, ambientAmplitude = _ambientWave.Amplitude,
                lyricsVisible = _lyricsVisible, layoutMode = (double)GetValue(LyricsModeProperty), coverScale = _coverScale.ScaleX,
                controlsOffset = _controlsOffset.Y,
                lyricAttempts = _lyricRetry.Attempts, lyricLookupInProgress = _lyricRetry.InProgress
                , artworkHash = _artworkHash, themeCacheHit = _themeCacheHit, themeNeutral = _theme.Theme.Seed.Neutral,
                artworkSource = _artworkSource, mediaCacheDirectory = _mediaCache.DirectoryPath,
                themePrimary = $"#{_theme.Theme.Seed.Primary:X6}", themeAccent = _theme[ThemeColor.Accent].Color.ToString(),
                themeBase = _theme[ThemeColor.Base].Color.ToString()
                , recordSpinning = _record.IsSpinning, recordAngle = _record.RotationAngle
                , listenRequested = _listenRequested, launchAttempts = _launchAttempts, backgroundResident = _keepRunning
                , nativeCloseToTray = _nativeBackground?.HandlersReady ?? false, nativeTrayWindows = _nativeBackground?.ParkedCount ?? 0
                , lyricFont = _lyricFont.Source, artworkBackdrop = _albumBackdrop.Source != null,
                lyricGradient = _lyrics.Any(l => ReferenceEquals(l.Foreground, _theme.Lyrics)), lyricSource = _lyricSource,
                titleFontSize = _title.FontSize, artistFontSize = _artist.FontSize
            }, new JsonSerializerOptions { WriteIndented = true }));
        }
    }
    void UpdateAmbience()
    {
        _outputPeak = IsVisible && _lastPlaying == true ? _outputMeter.ReadPeak(MonotonicSeconds) : 0;
        _ambientWave.Update(_outputPeak, _lastPlaying == true, MonotonicSeconds);
        if (IsVisible) _theme.UpdateLyricsFlow(MonotonicSeconds);
    }
    void SavePreview(string? path = null)
    {
        var visual = new DrawingVisual();
        using (var dc = visual.RenderOpen()) dc.DrawRectangle(new VisualBrush(_layoutRoot) { Stretch = Stretch.Fill }, null, new Rect(0, 0, 600, 960));
        var image = new RenderTargetBitmap(1200, 1920, 192, 192, PixelFormats.Pbgra32); image.Render(visual);
        var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(image));
        using var file = File.Create(path ?? Path.Combine(Program.BaseDir, "布局预览.png")); encoder.Save(file);
    }
    ImageSource PlaceholderArtwork()
    {
        var drawing = new DrawingGroup();
        drawing.Children.Add(new GeometryDrawing(_theme[ThemeColor.Popup], null, new RectangleGeometry(new Rect(0, 0, 262, 262), 12, 12)));
        drawing.Children.Add(new GeometryDrawing(_theme[ThemeColor.Muted], null, Geometry.Parse("M152,64 V161 C152,182 113,190 110,170 C108,151 133,144 142,149 V83 L184,74 V141 C184,162 148,168 145,150 C143,134 165,125 174,130 V64 Z")));
        return new DrawingImage(drawing);
    }
    void ApplyArtwork(AlbumArtwork artwork, bool animate)
    {
        _theme.Apply(artwork.Theme, animate && SystemParameters.ClientAreaAnimation);
        _artworkHash = artwork.Hash; _themeCacheHit = artwork.CacheHit;
        _cover.Source = artwork.Image ?? PlaceholderArtwork();
        _albumBackdrop.Source = artwork.Image == null ? null : CreateArtworkBackdrop(artwork.Image);
        if (animate && SystemParameters.ClientAreaAnimation) _cover.BeginAnimation(OpacityProperty, new DoubleAnimation(.75, 1, TimeSpan.FromMilliseconds(350)));
        Program.Log($"Album theme: {artwork.Hash[..Math.Min(12, artwork.Hash.Length)]}, cache={artwork.CacheHit}, neutral={artwork.Theme.Seed.Neutral}, primary=#{artwork.Theme.Seed.Primary:X6}.");
    }
    static BitmapSource CreateArtworkBackdrop(BitmapSource image)
    {
        // Render the Gaussian blur once per album, rather than blurring every animation frame.
        var surface = new Grid { Width = 360, Height = 576, ClipToBounds = true };
        surface.Children.Add(new Image { Source = image, Width = 432, Height = 648, Stretch = Stretch.UniformToFill,
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
            Effect = new BlurEffect { Radius = 28, RenderingBias = RenderingBias.Quality } });
        surface.Measure(new Size(360, 576)); surface.Arrange(new Rect(0, 0, 360, 576)); surface.UpdateLayout();
        var bitmap = new RenderTargetBitmap(360, 576, 96, 96, PixelFormats.Pbgra32); bitmap.Render(surface); bitmap.Freeze();
        return bitmap;
    }
    internal void RenderThemePreview(AlbumArtwork artwork, string label, string path)
    {
        ApplyArtwork(artwork, false);
        _title.Text = label; _artist.Text = "动态专辑主题 · 测试封面";
        _lines = new() { (0, "让每张专辑拥有自己的颜色"), (10, "让音乐自然改变氛围"), (20, "文字与控件保持清晰"), (30, "四行歌词 · 统一布局") };
        _lineIndex = int.MinValue; _position = 15; _length = 240; UpdateLines();
        _progressFill.Width = 186; _progressThumb.Margin = new Thickness(181, 0, 0, 0);
        _updatingSeek = true; _seekSlider.Value = .5; _updatingSeek = false;
        _elapsed.Text = "2:00"; _duration.Text = "-2:00";
        _ambientWave.Update(.7, true, 1); _ambientWave.Update(.7, true, 1.1);
        _layoutRoot.Measure(new Size(600, 960)); _layoutRoot.Arrange(new Rect(0, 0, 600, 960)); _layoutRoot.UpdateLayout();
        SavePreview(path);
    }
    void PlaceOnLeft()
    {
        _monitor = Native.LeftMonitor(); var h = new WindowInteropHelper(this).Handle;
        // Win11/DWM can leave a transparent physical-pixel hairline even on a
        // borderless window. Bleed only above the display; the 5:8 canvas stays intact.
        const int topBleed = 3;
        Native.SetWindowPos(h, 0, _monitor.Left, _monitor.Top - topBleed, _monitor.Right - _monitor.Left, _monitor.Bottom - _monitor.Top + topBleed, 0x0040);
    }
    void OpenAppleMusic()
    {
        var windows = Native.MusicWindows(includeHidden: true);
        if (windows.Count == 0) Process.Start(new ProcessStartInfo("explorer.exe", @"shell:AppsFolder\AppleInc.AppleMusicWin_nzyj5cx40ttqa!App") { UseShellExecute = true });
        else if (_nativeBackground != null) _nativeBackground.Restore(windows.Last());
        else { Native.ShowWindow(windows.Last(), 9); Native.SetForegroundWindow(windows.Last()); }
    }
    internal void AllowExit() => _allowExit = true;
    void ShowViewer() { Show(); PlaceOnLeft(); Activate(); }
    void StartListening()
    {
        _listenRequested = true; _selectionShown = false; _listenDeadline = MonotonicSeconds + 45;
        _launchAttempts = 0; _nextLaunchAttempt = 0; _nextPlayAttempt = 0; _pendingMinimize = false;
        ShowViewer(); TryLaunchMusic();
        Program.Log("One-click listen requested.");
    }
    void TryLaunchMusic()
    {
        if (Process.GetProcessesByName("AppleMusic").Any() || MonotonicSeconds < _nextLaunchAttempt || _launchAttempts >= 3) return;
        _nextLaunchAttempt = MonotonicSeconds + 6; _launchAttempts++;
        try { OpenAppleMusic(); Program.Log($"Apple Music launch attempt {_launchAttempts}."); }
        catch (Exception ex) { Program.Log("Apple Music launch: " + ex.Message); }
    }
    void MonitorMusicProcess()
    {
        _nativeBackground?.RefreshParked();
        var processes = Process.GetProcessesByName("AppleMusic");
        int processId = processes.FirstOrDefault()?.Id ?? 0;
        foreach (var process in processes) process.Dispose();
        bool running = processId != 0;
        if (processId != _musicProcessId) {
            _manager = null; _session = null; _clock.Reset(); _length = _position = 0;
            _seekVersion++; _isSeeking = false; _track = ""; _lastPlaying = false;
            _play.Content = TransportIcon("play", White, 22);
            _previous.IsEnabled = _next.IsEnabled = false; _record.SetPlaying(false);
            if (!running) {
                _restoreViewerOnReconnect = IsVisible;
                _title.Text = "等待 Apple Music 重新连接"; _artist.Text = "点击播放可重新启动音乐";
                if (!_listenRequested) Hide();
            }
            else {
                _autoShowOnPlayback = true;
                if (_restoreViewerOnReconnect) { _restoreViewerOnReconnect = false; ShowViewer(); }
                Program.Log($"Apple Music process changed: {_musicProcessId} -> {processId}; media connection reset.");
            }
            _musicProcessId = processId;
        }
        if (!_listenRequested) return;
        if (MonotonicSeconds >= _listenDeadline) {
            _listenRequested = false;
            if (!running) { _title.Text = "Apple Music 暂未启动"; _artist.Text = "双击托盘图标可重试"; }
            Program.Log("One-click listen waiting ended; application running=" + running);
            return;
        }
        if (!running) TryLaunchMusic();
    }
    void EnsureApps()
    {
        // Reuse the installed parsers/cache, without launching another GUI or registering its hotkeys.
        if (!Process.GetProcessesByName("AppleMusic").Any()) OpenAppleMusic();
    }
    double TitleFontSize(string title)
    {
        int count = new System.Globalization.StringInfo(title).LengthInTextElements;
        if (count <= 7) return 64.5;
        var measured = new FormattedText(title, System.Globalization.CultureInfo.CurrentUICulture, FlowDirection.LeftToRight,
            new Typeface(_title.FontFamily, _title.FontStyle, _title.FontWeight, _title.FontStretch), 64.5, White, VisualTreeHelper.GetDpi(this).PixelsPerDip);
        double byCount = 64.5 * 7 / count;
        double byWidth = 64.5 * 526 / Math.Max(1, measured.WidthIncludingTrailingWhitespace);
        return Math.Clamp(Math.Min(byCount, byWidth), 18, 64.5);
    }
    async Task Poll()
    {
        if (_busy || _closing) return; _busy = true;
        try
        {
            HandleNativeLyrics();
            _manager ??= await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
            _session = _manager.GetSessions().FirstOrDefault(s => s.SourceAppUserModelId.Contains("AppleMusic", StringComparison.OrdinalIgnoreCase));
            if (_session == null) {
                _title.Text = "正在连接 Apple Music"; _artist.Text = "打开音乐后会自动同步";
                if (_listenRequested && MonotonicSeconds >= _nextPlayAttempt) {
                    _nextPlayAttempt = MonotonicSeconds + 2;
                    if (!await Task.Run(NativeMusicSeek.Play) && !_selectionShown) { _selectionShown = true; OpenAppleMusic(); }
                }
                return;
            }
            var properties = await _session.TryGetMediaPropertiesAsync();
            if (string.IsNullOrWhiteSpace(properties.Title)) {
                _title.Text = "在 Apple Music 中选择歌曲"; _artist.Text = "选好后自动显示在副屏"; _lyricsStatus = "选择歌曲后显示歌词";
                if (_listenRequested && MonotonicSeconds >= _nextPlayAttempt) {
                    _nextPlayAttempt = MonotonicSeconds + 2;
                    if (!await Task.Run(NativeMusicSeek.Play) && !_selectionShown) { _selectionShown = true; OpenAppleMusic(); }
                }
                return;
            }
            var artist = properties.Artist;
            string album = properties.AlbumTitle;
            int albumSeparator = artist.IndexOf('—');
            if (albumSeparator >= 0) {
                if (string.IsNullOrWhiteSpace(album)) album = artist[(albumSeparator + 1)..].Trim();
                artist = artist[..albumSeparator].Trim();
            }
            var timeline = _session.GetTimelineProperties();
            double trackDuration = timeline.EndTime.TotalSeconds;
            var key = properties.Title + "|" + artist + "|" + properties.AlbumTitle;
            bool trackChanged = key != _track;
            if (trackChanged)
            {
                _track = key; _songTitle = Program.Simplify(properties.Title); _songArtist = Program.Simplify(artist);
                _songAlbum = Program.Simplify(album);
                _title.Text = _songTitle;
                _title.FontSize = TitleFontSize(_songTitle);
                _artist.Text = _songArtist; _assetFingerprint = ""; _lines.Clear(); _lineIndex = int.MinValue; _lastCache = DateTime.MinValue;
                _clock.Reset(); _lyricRetry.Reset(); _isSeeking = false;
                _lyricBrowse.Reset(); _displayAnchor = int.MinValue; _lastLyricSeekIndex = -1; _lastLyricSeekTime = 0;
                _lyricsStatus = "正在匹配歌词…"; _lyricSource = "none";
                Program.Log("Track changed; awaiting cached synchronized lyrics.");
            }
            string cacheTrack = key + "|" + Math.Round(trackDuration);
            if (cacheTrack != _mediaCacheTrack && _mediaCache.Record(_songTitle, _songArtist, _songAlbum, trackDuration, "playback"))
                _mediaCacheTrack = cacheTrack;
            // Apple Music can publish the actual artwork after its song metadata.
            if (trackChanged || MonotonicSeconds >= _nextArtworkCheck)
            {
                _nextArtworkCheck = MonotonicSeconds + 2;
                byte[]? coverBytes = null;
                try { if (properties.Thumbnail != null) {
                    using var stream = await properties.Thumbnail.OpenReadAsync();
                    if (stream.Size > 10 * 1024 * 1024) throw new InvalidDataException("Artwork exceeds decode budget");
                    using var reader = new DataReader(stream.GetInputStreamAt(0));
                    var count = await reader.LoadAsync((uint)stream.Size);
                    coverBytes = new byte[count]; reader.ReadBytes(coverBytes);
                } } catch (Exception ex) { Program.Log("Artwork fallback: " + ex.Message); }
                string hash = coverBytes is { Length: > 0 } ? Convert.ToHexString(SHA256.HashData(coverBytes)) : "missing";
                if (MediaDiskCache.IsPlaceholder(hash)) { coverBytes = null; hash = "missing"; }
                if (trackChanged || hash != _artworkHash) {
                    var artwork = await Task.Run(() => _themeCache.Load(coverBytes));
                    string source = "system";
                    if (artwork.Image == null) {
                        var cached = _mediaCache.ReadArtwork(_songTitle, _songArtist, _songAlbum, trackDuration);
                        artwork = await Task.Run(() => _themeCache.Load(cached)); source = cached == null ? "none" : "local cache";
                    }
                    if ((trackChanged || artwork.Image != null) && (trackChanged || artwork.Hash != _artworkHash)) {
                        ApplyArtwork(artwork, _hasArtworkTheme); _hasArtworkTheme = true;
                        _artworkSource = source;
                    }
                }
                if (coverBytes != null) _mediaCache.SaveArtwork(_songTitle, _songArtist, _songAlbum, trackDuration, coverBytes, "Windows media session");
            }
            var playback = _session.GetPlaybackInfo();
            _previous.IsEnabled = playback.Controls.IsPreviousEnabled;
            _previous.Opacity = _previous.IsEnabled ? 1 : .35;
            _previous.ToolTip = _previous.IsEnabled ? "上一首" : "Apple Music 当前队列没有可返回的上一首";
            _next.IsEnabled = playback.Controls.IsNextEnabled;
            bool playing = playback.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
            if (_listenRequested && playing) { _listenRequested = false; _autoShowOnPlayback = false; ShowViewer(); _pendingMinimize = true; Program.Log("One-click playback ready."); }
            else if (_listenRequested && MonotonicSeconds >= _nextPlayAttempt) {
                _nextPlayAttempt = MonotonicSeconds + 2;
                bool accepted = await _session.TryPlayAsync(); Program.Log("Resume playback accepted=" + accepted);
                if (!accepted && !_selectionShown) { _selectionShown = true; OpenAppleMusic(); }
            }
            if (_autoShowOnPlayback && playing) { _autoShowOnPlayback = false; if (!IsVisible) { ShowViewer(); _pendingMinimize = true; Program.Log("Playback automatically opened portrait view."); } }
            _length = timeline.EndTime.TotalSeconds;
            _clock.Observe(timeline.Position.TotalSeconds, timeline.LastUpdatedTime, playing, _length, DateTimeOffset.UtcNow, MonotonicSeconds);
            if (_lastPlaying != playing) { _play.Content = TransportIcon(playing ? "pause" : "play", White, 22); _lastPlaying = playing; }
            if (DateTime.Now - _lastCache > TimeSpan.FromSeconds(2)) { _lastCache = DateTime.Now; LoadLyrics(); }
            if (_lines.Count == 0 && _lyricRetry.TryBegin(MonotonicSeconds, _length)) {
                _lyricsStatus = "正在匹配歌词…";
                _ = FetchFallback(_track, _songTitle, _songArtist, _songAlbum, _length, _lyricRetry.Generation);
            }
            DrawPlayback();
            if (_pendingMinimize && Native.MusicWindows(includeHidden: true).Count > 0) { _nativeBackground?.ParkAll(); _pendingMinimize = false; }
        }
        catch (Exception ex) { Program.Log(ex.GetType().Name + ": " + ex.Message); _manager = null; }
        finally { _busy = false; }
    }
    void LoadLyrics()
    {
        // Do not swap a working lyric version mid-song when a delayed cache result arrives.
        if (_lines.Count > 0 || _length <= 0 || string.IsNullOrWhiteSpace(_songTitle)) return;
        var cached = _lyricCache.Read(_songTitle, _songArtist, _length);
        if (cached.Count >= 3) { _lines = cached; _lineIndex = int.MinValue; _lyricSource = "local cache";
            _mediaCache.SaveLyrics(_songTitle, _songArtist, _songAlbum, _length, cached, _lyricSource);
            Program.Log($"Local lyric cache hit: {_songTitle}, {cached.Count} lines."); return; }
        string db = Path.Combine(Program.FusionDir, "Data", "LyricsCatalog.db");
        if (!File.Exists(db)) return;
        using var conn = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = db, Mode = SqliteOpenMode.ReadOnly, DefaultTimeout = 1 }.ToString()); conn.Open();
        using var cmd = conn.CreateCommand();
        cmd.CommandText = "SELECT t.title,t.artist,a.payload_json,t.duration_ms FROM catalog_tracks t JOIN lyrics_assets a ON a.track_id=t.id ORDER BY CASE WHEN a.id=t.selected_asset_id THEN 0 ELSE 1 END,a.is_verified DESC,a.id DESC";
        using var rows = cmd.ExecuteReader();
        while (rows.Read())
        {
            if (Program.TitleKey(rows.GetString(0)) != Program.TitleKey(_songTitle)) continue;
            string artist = Program.Simplify(rows.GetString(1));
            if (!Program.ArtistsMatch(_songArtist, artist)) continue;
            if (!rows.IsDBNull(3) && _length > 0 && Math.Abs(rows.GetDouble(3) / 1000 - _length) > 8) continue;
            string payload = rows.GetString(2); if (payload == _assetFingerprint) return;
            using var json = JsonDocument.Parse(payload); var raw = json.RootElement.GetProperty("lyrics");
            string text = raw.GetProperty("text").GetString() ?? "";
            if (!Enum.TryParse<LyricsRawTypes>(raw.GetProperty("format").GetString(), true, out var type)) continue;
            var parsed = ParseHelper.ParseLyrics(text, type);
            if (parsed?.Lines == null) continue;
            var lines = parsed.Lines.Where(l => l.StartTime != null && !string.IsNullOrWhiteSpace(l.Text)).Select(l => ((double)l.StartTime!.Value / 1000, Program.Simplify(l.Text.Trim()))).OrderBy(l => l.Item1).ToList();
            if (lines.Count == 0) continue;
            _lines = lines; _assetFingerprint = payload; _lineIndex = int.MinValue;
            _lyricCache.Save(_songTitle, _songArtist, _length, lines, "Lyricify catalog"); _lyricSource = "Lyricify catalog";
            _mediaCache.SaveLyrics(_songTitle, _songArtist, _songAlbum, _length, lines, _lyricSource);
            Program.Log($"Loaded {_lines.Count} synchronized lyric lines."); return;
        }
    }
    void UpdateLines()
    {
        if (_lines.Count == 0) {
            _lyricBrowse.Reset(); _returnToPlaying.Visibility = Visibility.Hidden;
            foreach (var button in _lyricButtons) { button.Tag = null; button.IsEnabled = false; }
            _lyrics[0].Text = ""; _lyrics[1].Text = _lyricsStatus; _lyrics[2].Text = ""; _lyrics[3].Text = ""; return;
        }
        int current = _lines.FindLastIndex(x => x.Time <= _position);
        int anchor = _lyricBrowse.Anchor(current, _lines.Count, MonotonicSeconds);
        bool browsing = _lyricBrowse.Browsing;
        if (current == _lineIndex && anchor == _displayAnchor && browsing == _renderedBrowsing) return;
        _lineIndex = current; _displayAnchor = anchor; _renderedBrowsing = browsing;
        _returnToPlaying.Visibility = browsing ? Visibility.Visible : Visibility.Hidden;
        for (int i = 0; i < 4; i++)
        {
            int at = anchor - 1 + i; if (anchor < 0) at = i;
            bool valid = at >= 0 && at < _lines.Count;
            bool active = valid && at == current;
            // Natural text height plus the same gap for every row, including the current lyric.
            _lyricButtons[i].Height = double.NaN;
            _lyricButtons[i].Margin = new Thickness(0, 0, 0, i < 3 ? 18 : 0);
            _lyrics[i].Text = valid ? _lines[at].Text : "";
            _lyricButtons[i].Tag = valid ? at : null; _lyricButtons[i].IsEnabled = valid;
            _lyricButtons[i].ToolTip = valid ? $"{FormatTime(_lines[at].Time)} · 点击播放这一句" : null;
            System.Windows.Automation.AutomationProperties.SetName(_lyricButtons[i], valid ? $"{_lines[at].Text}，跳转到 {FormatTime(_lines[at].Time)}" : "");
            _lyrics[i].Foreground = active ? Accent : Quiet; _lyrics[i].FontWeight = FontWeights.Medium;
            _lyrics[i].FontSize = active ? 34 : 22;
            if (active && _lyrics[i].Text.Length > 0) {
                var measured = new FormattedText(_lyrics[i].Text, System.Globalization.CultureInfo.CurrentUICulture, FlowDirection.LeftToRight,
                    new Typeface(_lyrics[i].FontFamily, _lyrics[i].FontStyle, _lyrics[i].FontWeight, _lyrics[i].FontStretch), 34, White, VisualTreeHelper.GetDpi(this).PixelsPerDip);
                _lyrics[i].FontSize = Math.Clamp(34 * (_lyricsPanel.Width - 2) / Math.Max(1, measured.WidthIncludingTrailingWhitespace), 22, 34);
            }
            _lyrics[i].Effect = active ? _activeLyricGlow : null;
            _lyrics[i].ToolTip = _lyrics[i].Text;
            _lyrics[i].BeginAnimation(OpacityProperty, new DoubleAnimation(.65, 1, TimeSpan.FromMilliseconds(200)));
            var movement = new TranslateTransform(0, 9); _lyrics[i].RenderTransform = movement;
            movement.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(9, 0, TimeSpan.FromMilliseconds(200)) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });
        }
    }
    async Task FetchFallback(string key, string title, string artist, string album, double duration, int generation)
    {
        try
        {
            Program.Log($"Lyric lookup attempt {_lyricRetry.Attempts}: {title} / {artist}, {duration:0}s.");
            var found = await LyricLookup.Find(title, artist, duration);
            if (found.Lines.Count >= 3) {
                _lyricCache.Save(title, artist, duration, found.Lines, found.Source);
                _mediaCache.SaveLyrics(title, artist, album, duration, found.Lines, found.Source);
            }
            if (key != _track || generation != _lyricRetry.Generation || _closing || _lines.Count > 0) return;
            if (found.Lines.Count >= 3) { _lines = found.Lines; _lineIndex = int.MinValue; _lyricSource = found.Source;
                Program.Log($"{found.Source} matched and cached; loaded {_lines.Count} lines."); UpdateLines(); return; }
            if (key == _track && generation == _lyricRetry.Generation && _lines.Count == 0) { _lyricsStatus = "暂未匹配到歌词，稍后自动重试"; Program.Log("No confident lyric match; retry scheduled."); }
        }
        catch (Exception ex) {
            Program.Log("Fallback: " + ex.Message);
            if (generation == _lyricRetry.Generation && _lines.Count == 0) _lyricsStatus = "歌词源暂时未响应，稍后自动重试";
        }
        finally { _lyricRetry.Complete(generation, MonotonicSeconds, _lines.Count > 0); }
    }
    static List<string> BuildSearchQueries(string title, string artist, bool includeTitleKey)
    {
        var queries = new List<string>();
        if (!string.IsNullOrWhiteSpace(artist)) queries.Add(title + " " + artist);
        queries.Add(title);
        string cleanTitle = Program.StripFeatureTag(title);
        if (Program.TitleKey(cleanTitle) != Program.TitleKey(title) && !string.IsNullOrWhiteSpace(cleanTitle))
        {
            if (!string.IsNullOrWhiteSpace(artist)) queries.Add(cleanTitle + " " + artist);
            queries.Add(cleanTitle);
        }
        if (includeTitleKey) queries.Add(Program.TitleKey(title));
        return queries.Where(q => !string.IsNullOrWhiteSpace(q)).Distinct().ToList();
    }
    static bool IsLooseTitleMatch(string candidateTitle, string exactKey, string cleanKey)
    {
        string rExactKey = Program.TitleKey(candidateTitle);
        if (rExactKey == exactKey) return false;
        string rCleanKey = Program.TitleKey(Program.StripFeatureTag(candidateTitle));
        return rCleanKey == cleanKey && (exactKey != cleanKey || rExactKey != rCleanKey);
    }
    static List<(double Time, string Text)> ExtractLyricLines(string? raw, LyricsRawTypes type)
    {
        if (string.IsNullOrWhiteSpace(raw)) return new();
        try
        {
            var parsed = ParseHelper.ParseLyrics(raw, type);
            if (parsed?.Lines == null) return new();
            return parsed.Lines
                .Where(l => l.StartTime != null && !string.IsNullOrWhiteSpace(l.Text))
                .Select(l => ((double)l.StartTime!.Value / 1000, Program.Simplify(l.Text.Trim())))
                .OrderBy(l => l.Item1)
                .ToList();
        }
        catch (Exception ex)
        {
            Program.Log($"Lyric parse ({type}): {ex.Message}");
            return new();
        }
    }
    internal static async Task<List<(double Time, string Text)>> QueryNetease(string title, string artist, double duration)
        => (await QueryNeteaseResult(title, artist, duration)).Lines;
    internal static async Task<LyricLookup.Result> QueryNeteaseResult(string title, string artist, double duration)
    {
        var deadline = DateTimeOffset.UtcNow + TimeSpan.FromSeconds(10);
        TimeSpan Remaining() => deadline - DateTimeOffset.UtcNow;
        string exactKey = Program.TitleKey(title);
        string cleanKey = Program.TitleKey(Program.StripFeatureTag(title));
        var triedIds = new HashSet<string>();
        var looseCandidates = new Dictionary<string, (Lyricify.Lyrics.Searchers.ISearchResult Result, double Diff)>();

        foreach (var query in BuildSearchQueries(title, artist, includeTitleKey: false))
        {
            var budget = Remaining();
            if (budget <= TimeSpan.FromMilliseconds(200)) break;

            List<Lyricify.Lyrics.Searchers.ISearchResult>? results = null;
            try
            {
                results = await new Lyricify.Lyrics.Searchers.NeteaseSearcher().SearchForResults(query).WaitAsync(budget);
            }
            catch (Exception ex)
            {
                Program.Log($"Netease search '{query}': {ex.Message}");
                continue;
            }

            var valid = (results ?? new())
                .Where(r => r is Lyricify.Lyrics.Searchers.NeteaseSearchResult
                    && r.DurationMs != null
                    && Math.Abs(r.DurationMs.Value / 1000d - duration) < 8
                    && Program.ArtistsMatch(r.Artist, artist))
                .DistinctBy(r => ((Lyricify.Lyrics.Searchers.NeteaseSearchResult)r).Id)
                .OrderBy(r => Math.Abs(r.DurationMs!.Value / 1000d - duration))
                .ToList();

            foreach (var r in valid.Where(r => Program.TitleKey(r.Title) == exactKey
                && !triedIds.Contains(((Lyricify.Lyrics.Searchers.NeteaseSearchResult)r).Id.ToString() ?? "")).Take(2))
            {
                var nr = (Lyricify.Lyrics.Searchers.NeteaseSearchResult)r;
                string idKey = nr.Id.ToString() ?? "";
                if (string.IsNullOrEmpty(idKey) || !triedIds.Add(idKey)) continue;
                budget = Remaining();
                if (budget <= TimeSpan.FromMilliseconds(200)) break;
                try
                {
                    var found = await ProviderHelper.NeteaseApi.GetLyricNew(nr.Id).WaitAsync(budget);
                    var lines = ExtractLyricLines(found?.Yrc?.Lyric, LyricsRawTypes.Yrc);
                    if (lines.Count < 3) lines = ExtractLyricLines(found?.Lrc?.Lyric, LyricsRawTypes.Lrc);
                    if (lines.Count >= 3) return new(lines, "Netease", ExactMatch: true);
                }
                catch (Exception ex)
                {
                    Program.Log($"Netease lyric '{idKey}': {ex.Message}");
                }
            }

            foreach (var r in valid.Where(r => IsLooseTitleMatch(r.Title, exactKey, cleanKey)))
            {
                var nr = (Lyricify.Lyrics.Searchers.NeteaseSearchResult)r;
                string idKey = nr.Id.ToString() ?? "";
                if (string.IsNullOrEmpty(idKey)) continue;
                double diff = Math.Abs(r.DurationMs!.Value / 1000d - duration);
                if (!looseCandidates.TryGetValue(idKey, out var existing) || diff < existing.Diff)
                    looseCandidates[idKey] = (r, diff);
            }
        }

        foreach (var item in looseCandidates.Values.OrderBy(x => x.Diff).Take(3))
        {
            var nr = (Lyricify.Lyrics.Searchers.NeteaseSearchResult)item.Result;
            string idKey = nr.Id.ToString() ?? "";
            if (string.IsNullOrEmpty(idKey) || !triedIds.Add(idKey)) continue;
            var budget = Remaining();
            if (budget <= TimeSpan.FromMilliseconds(200)) break;
            try
            {
                var found = await ProviderHelper.NeteaseApi.GetLyricNew(nr.Id).WaitAsync(budget);
                var lines = ExtractLyricLines(found?.Yrc?.Lyric, LyricsRawTypes.Yrc);
                if (lines.Count < 3) lines = ExtractLyricLines(found?.Lrc?.Lyric, LyricsRawTypes.Lrc);
                if (lines.Count >= 3) return new(lines, "Netease", ExactMatch: false);
            }
            catch (Exception ex)
            {
                Program.Log($"Netease loose lyric '{idKey}': {ex.Message}");
            }
        }

        return new(new(), "Netease", ExactMatch: true);
    }
    internal static async Task<List<(double Time, string Text)>> QueryQq(string title, string artist, double duration)
        => (await QueryQqResult(title, artist, duration)).Lines;
    internal static async Task<LyricLookup.Result> QueryQqResult(string title, string artist, double duration)
    {
        var deadline = DateTimeOffset.UtcNow + TimeSpan.FromSeconds(12);
        TimeSpan Remaining() => deadline - DateTimeOffset.UtcNow;
        string exactKey = Program.TitleKey(title);
        string cleanKey = Program.TitleKey(Program.StripFeatureTag(title));
        var triedMids = new HashSet<string>();
        var looseCandidates = new Dictionary<string, (Lyricify.Lyrics.Searchers.ISearchResult Result, double Diff)>();

        foreach (var query in BuildSearchQueries(title, artist, includeTitleKey: true))
        {
            var budget = Remaining();
            if (budget <= TimeSpan.FromMilliseconds(200)) break;

            List<Lyricify.Lyrics.Searchers.ISearchResult>? results = null;
            try
            {
                results = await new Lyricify.Lyrics.Searchers.QQMusicSearcher().SearchForResults(query).WaitAsync(budget);
            }
            catch (Exception ex)
            {
                Program.Log($"QQ search '{query}': {ex.Message}");
                continue;
            }
            Program.Log($"QQ search '{query}': {results?.Count ?? 0} results, expected {duration:0}s.");

            var valid = (results ?? new())
                .Where(r => r is Lyricify.Lyrics.Searchers.QQMusicSearchResult q
                    && !string.IsNullOrEmpty(q.Mid)
                    && r.DurationMs != null
                    && Math.Abs(r.DurationMs.Value / 1000d - duration) < 8
                    && Program.ArtistsMatch(r.Artist, artist))
                .DistinctBy(r => ((Lyricify.Lyrics.Searchers.QQMusicSearchResult)r).Mid!)
                .OrderBy(r => Math.Abs(r.DurationMs!.Value / 1000d - duration))
                .ToList();

            foreach (var r in valid.Where(r => Program.TitleKey(r.Title) == exactKey
                && !triedMids.Contains(((Lyricify.Lyrics.Searchers.QQMusicSearchResult)r).Mid!)).Take(3))
            {
                string midKey = ((Lyricify.Lyrics.Searchers.QQMusicSearchResult)r).Mid!;
                if (!triedMids.Add(midKey)) continue;
                budget = Remaining();
                if (budget <= TimeSpan.FromMilliseconds(200)) break;
                try
                {
                    var found = await ProviderHelper.QQMusicApi.GetLyric(midKey).WaitAsync(budget);
                    var lines = ExtractLyricLines(found?.Lyric, LyricsRawTypes.Lrc);
                    if (lines.Count >= 3) return new(lines, "QQ", ExactMatch: true);
                }
                catch (Exception ex)
                {
                    Program.Log($"QQ lyric '{midKey}': {ex.Message}");
                }
            }

            foreach (var r in valid.Where(r => IsLooseTitleMatch(r.Title, exactKey, cleanKey)))
            {
                string midKey = ((Lyricify.Lyrics.Searchers.QQMusicSearchResult)r).Mid!;
                double diff = Math.Abs(r.DurationMs!.Value / 1000d - duration);
                if (!looseCandidates.TryGetValue(midKey, out var existing) || diff < existing.Diff)
                    looseCandidates[midKey] = (r, diff);
            }
        }

        foreach (var item in looseCandidates.Values.OrderBy(x => x.Diff).Take(3))
        {
            string midKey = ((Lyricify.Lyrics.Searchers.QQMusicSearchResult)item.Result).Mid!;
            if (!triedMids.Add(midKey)) continue;
            var budget = Remaining();
            if (budget <= TimeSpan.FromMilliseconds(200)) break;
            try
            {
                var found = await ProviderHelper.QQMusicApi.GetLyric(midKey).WaitAsync(budget);
                var lines = ExtractLyricLines(found?.Lyric, LyricsRawTypes.Lrc);
                if (lines.Count >= 3) return new(lines, "QQ", ExactMatch: false);
            }
            catch (Exception ex)
            {
                Program.Log($"QQ loose lyric '{midKey}': {ex.Message}");
            }
        }

        return new(new(), "QQ", ExactMatch: true);
    }
    internal static void NetworkTest(string[] args)
    {
        var positional = args.Where(a => !a.StartsWith("--", StringComparison.Ordinal)).ToArray();
        var title = positional.Length >= 3 ? positional[0] : "雨爱";
        var artist = positional.Length >= 3 ? positional[1] : "杨丞琳";
        var duration = positional.Length >= 3 ? double.Parse(positional[2]) : 261;
        if (args.Contains("--inspect")) {
            var sample = Task.Run(() => new Lyricify.Lyrics.Searchers.QQMusicSearcher().SearchForResults(title)).GetAwaiter().GetResult();
            foreach (var item in (sample ?? new()).Take(12)) Program.Log($"QQ candidate: {item.Title} / {item.Artist}, {item.DurationMs}ms");
        }
        if (args.Contains("--all")) {
            var swQq = Stopwatch.StartNew();
            var qq = Task.Run(() => QueryQqResult(title, artist, duration)).GetAwaiter().GetResult();
            swQq.Stop();
            Program.Log($"NETWORK-TEST QQ: {title} / {artist}, lines={qq.Lines.Count}, exact={qq.ExactMatch}, elapsed={swQq.ElapsedMilliseconds}ms.");

            var swNe = Stopwatch.StartNew();
            var ne = Task.Run(() => QueryNeteaseResult(title, artist, duration)).GetAwaiter().GetResult();
            swNe.Stop();
            Program.Log($"NETWORK-TEST Netease: {title} / {artist}, lines={ne.Lines.Count}, exact={ne.ExactMatch}, elapsed={swNe.ElapsedMilliseconds}ms.");

            var swFind = Stopwatch.StartNew();
            var find = Task.Run(() => LyricLookup.Find(title, artist, duration)).GetAwaiter().GetResult();
            swFind.Stop();
            Program.Log($"NETWORK-TEST FIND: {title} / {artist}, source={find.Source}, lines={find.Lines.Count}, exact={find.ExactMatch}, elapsed={swFind.ElapsedMilliseconds}ms.");
            if (find.Lines.Count < 3) throw new Exception("Combined lyric lookup failed");
            Program.Log($"NETWORK-TEST PASS: {title} / {artist}: {find.Source} lookup retrieved {find.Lines.Count} synchronized lines (exact={find.ExactMatch}, {swFind.ElapsedMilliseconds}ms).");
            return;
        }
        if (args.Contains("--netease")) {
            var sw = Stopwatch.StartNew();
            var ne = Task.Run(() => QueryNeteaseResult(title, artist, duration)).GetAwaiter().GetResult();
            sw.Stop();
            if (ne.Lines.Count < 3) throw new Exception("Direct Netease lyric lookup failed");
            Program.Log($"NETWORK-TEST PASS: {title} / {artist}: direct Netease lookup retrieved {ne.Lines.Count} synchronized lines (exact={ne.ExactMatch}, {sw.ElapsedMilliseconds}ms).");
            return;
        }
        var swDefault = Stopwatch.StartNew();
        var qqDefault = Task.Run(() => QueryQqResult(title, artist, duration)).GetAwaiter().GetResult();
        swDefault.Stop();
        if (qqDefault.Lines.Count < 3) throw new Exception("Direct lyric lookup failed");
        Program.Log($"NETWORK-TEST PASS: {title} / {artist}: direct QQ lookup retrieved {qqDefault.Lines.Count} synchronized lines (exact={qqDefault.ExactMatch}, {swDefault.ElapsedMilliseconds}ms).");
    }
    void HandleNativeLyrics()
    {
        bool found = false;
        foreach (var hwnd in Native.MusicWindows())
        {
            Native.GetWindowRect(hwnd, out var rect);
            if (!Native.IsFullscreen(rect) || Native.IsIconic(hwnd)) continue;
            found = true;
            if (hwnd == _lastNativeFull) continue;
            _lastNativeFull = hwnd; _nativeBackground?.ParkAll(); EnsureApps(); Show(); PlaceOnLeft(); Activate();
            Program.Log("Native full-screen player redirected to portrait view.");
        }
        if (!found) _lastNativeFull = 0;
    }
    static string FormatTime(double seconds) => $"{Math.Max(0, (int)seconds) / 60}:{Math.Max(0, (int)seconds) % 60:00}";
    internal void SelfTest()
    {
        LyricDiskCache.Verify(Path.Combine(Program.BaseDir, "cache-test"));
        MediaDiskCache.Verify(Path.Combine(Program.BaseDir, "media-cache-test"));
        PlaybackClock.Verify();
        LyricRetryState.Verify();
        LyricBrowseState.Verify();
        if (Program.TitleKey("愛，很簡單") != Program.TitleKey("爱, 很简单") || Program.TitleKey("枫 (Live)") == Program.TitleKey("枫")) throw new Exception("Lyric title normalization failed");
        if (Program.StripFeatureTag("素颜 (with 何曼婷)") != "素颜"
            || Program.StripFeatureTag("素颜（with 何曼婷）") != "素颜"
            || Program.StripFeatureTag("Stay (feat. Justin Bieber)") != "Stay"
            || Program.StripFeatureTag("Song [ft. Artist]") != "Song"
            || Program.StripFeatureTag("Song【ft. 某人】") != "Song"
            || Program.StripFeatureTag("Song feat. Artist") != "Song"
            || Program.StripFeatureTag("Song (feat. A) [with B]") != "Song"
            || Program.StripFeatureTag("枫 (Live)") != "枫 (Live)"
            || Program.StripFeatureTag("Song (Remix)") != "Song (Remix)"
            || Program.StripFeatureTag("Lost (without you)") != "Lost (without you)"
            || Program.StripFeatureTag("Track (features)") != "Track (features)"
            || Program.StripFeatureTag("Dance with Me") != "Dance with Me"
            || Program.StripFeatureTag("歌名 (Live feat. 某人)") != "歌名 (Live feat. 某人)"
            || Program.StripFeatureTag("Song (feat. Artist Live)") != "Song (feat. Artist Live)")
            throw new Exception("Feature tag stripping boundary test failed");
        if (!Program.ArtistsMatch("陈奕迅 & eason and the duo band", "陈奕迅, eason and the duo band") || Program.ArtistsMatch("陶喆", "周杰伦")) throw new Exception("Artist separator normalization failed");
        SetLyricsVisible(false, false);
        if (_coverScale.ScaleX != 1.5 || _lyricsPanel.Visibility != Visibility.Hidden || _controlsOffset.Y >= 0) throw new Exception("No-lyrics layout failed");
        SetLyricsVisible(true, false);
        if (_coverScale.ScaleX != 1 || _lyricsPanel.Visibility != Visibility.Visible || _controlsOffset.Y != 0) throw new Exception("Lyrics layout restore failed");
        _songTitle = "纵横四海"; _songArtist = "李荣浩";
        LoadLyrics();
        if (Program.Simplify("愛與時光") != "爱与时光") throw new Exception("Chinese conversion failed");
        _lines = new() { (0, "一"), (10, "二"), (20, "三"), (30, "四"), (40, "五") }; _position = 25; UpdateLines();
        if (_lyrics.Length != 4 || _lyrics[1].Text != "三" || _lyrics.Any(t => t.TextWrapping != TextWrapping.NoWrap)) throw new Exception("Four-line view failed");
        _position = 4; UpdateLines();
        if (_lyrics[1].Text != "一") throw new Exception("Backward lyric seek failed");
        if (_lyricButtons.Any(b => !double.IsNaN(b.Height)) || _lyrics.Any(l => !double.IsNaN(l.Height))
            || _lyricButtons.Take(3).Any(b => b.Margin != new Thickness(0, 0, 0, 18)))
            throw new Exception("Every lyric row must use natural height and the same gap");
        if (!new Typeface(_lyricFont, FontStyles.Normal, FontWeights.Medium, FontStretches.Normal).TryGetGlyphTypeface(out var lyricTypeface)
            || !lyricTypeface.FontUri.ToString().Contains("GenSenRounded2TW-M", StringComparison.OrdinalIgnoreCase))
            throw new Exception("Selected GenSen rounded Medium font did not load");
        _lyricBrowse.Scroll(-240, _lineIndex, _lines.Count, MonotonicSeconds); UpdateLines();
        if (_lyrics[1].Text != "三" || _lyricButtons[1].Tag is not 2 || _returnToPlaying.Visibility != Visibility.Visible) throw new Exception("Lyric browsing must expose the selected row and timestamp");
        _lyricBrowse.Reset(); UpdateLines();
        if (_lyrics[1].Text != "一" || _returnToPlaying.Visibility != Visibility.Hidden) throw new Exception("Return to playback must restore the active lyric");
        _lines = new() { (0, "真希望雨能下不停"), (10, "让想念继续 让爱变透明"), (20, "我爱上给我勇气的 Rainie love"), (30, "窗外的雨滴 一滴滴累积") };
        _position = 15; _lineIndex = int.MinValue; UpdateLines();
        _title.Text = "Melody"; _artist.Text = "陶喆";
        _layoutRoot.Measure(new Size(600, 960)); _layoutRoot.Arrange(new Rect(0, 0, 600, 960)); _layoutRoot.UpdateLayout();
        for (int row = 0; row < 3; row++) {
            double bottom = _lyrics[row].TranslatePoint(new Point(0, _lyrics[row].ActualHeight), _lyricsPanel).Y;
            double nextTop = _lyrics[row + 1].TranslatePoint(new Point(), _lyricsPanel).Y;
            if (Math.Abs(nextTop - bottom - 18) > .1) throw new Exception("Rendered lyric gaps must remain equal");
        }
        if (_lyricsPanel.ActualHeight > 224) throw new Exception("Lyrics overlap the ambience area");
        if (TitleFontSize("小孩") != 64.5 || TitleFontSize("一二三四五六七") != 64.5
            || TitleFontSize("一二三四五六七八") >= 64.5
            || TitleFontSize("一二三四五六七八九十十一十二") >= TitleFontSize("一二三四五六七八"))
            throw new Exception("Title must keep its size through seven characters and shrink for longer names");
        if (_title.FontSize != 64.5 || _artist.FontSize != 28.5
            || _title.Margin.Top + _title.Height > _artist.Margin.Top
            || _artist.Margin.Top + _artist.Height > _lyricsPanel.Margin.Top)
            throw new Exception("Enlarged title and artist overlap adjacent content");
        if (!ReferenceEquals(_lyrics[1].Foreground, _theme.Lyrics)) throw new Exception("Current lyric gradient missing");
        SavePreview(Path.Combine(Program.BaseDir, "行距验证.png"));
        _title.Text = "原来你也一直在这里等着我"; _title.FontSize = TitleFontSize(_title.Text);
        _layoutRoot.UpdateLayout();
        var longTitle = new FormattedText(_title.Text, System.Globalization.CultureInfo.CurrentUICulture, FlowDirection.LeftToRight,
            new Typeface(_title.FontFamily, _title.FontStyle, _title.FontWeight, _title.FontStretch), _title.FontSize, White, VisualTreeHelper.GetDpi(this).PixelsPerDip);
        if (longTitle.WidthIncludingTrailingWhitespace > 526) throw new Exception("Long title exceeds its available width");
        SavePreview(Path.Combine(Program.BaseDir, "长标题验证.png"));
        _title.Text = "Melody"; _title.FontSize = TitleFontSize(_title.Text); _layoutRoot.UpdateLayout();
        SetLyricsVisible(false, false); _layoutRoot.UpdateLayout();
        double coverBottom = _cover.TranslatePoint(new Point(0, _cover.ActualHeight), _layoutRoot).Y;
        double titleTop = _title.TranslatePoint(new Point(), _layoutRoot).Y;
        if (titleTop - coverBottom < 20 || _artist.Margin.Top + _artistOffset.Y < titleTop + _title.Height + 8
            || _progressOffset.Y != -52 || _controlsOffset.Y != -53.5 || _waveOffset.Y != -40)
            throw new Exception("No-lyrics layout must separate artwork/title and halve the upward movement");
        SavePreview(Path.Combine(Program.BaseDir, "无歌词布局验证.png"));
        SetLyricsVisible(true, false);
        Program.Log("SELF-TEST PASS: timeline >5 seconds, repeated timestamps, pause/resume, backward seek, four rows, Chinese conversion.");
    }
}

static class Native
{
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(nint handle, int attribute, ref uint value, int size);
    [System.Runtime.Versioning.SupportedOSPlatform("windows10.0.17763.0")]
    internal static void RemoveFrame(nint handle)
    {
        uint border = 0xfffffffe, corner = 1; // DWMWA_COLOR_NONE; DWMWCP_DONOTROUND.
        int borderResult = DwmSetWindowAttribute(handle, 34, ref border, 4);
        int cornerResult = DwmSetWindowAttribute(handle, 33, ref corner, 4);
        Program.Log($"Portrait frame: border={borderResult}, corner={cornerResult}.");
    }
    [StructLayout(LayoutKind.Sequential)] internal struct Rect { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct MonitorInfo { public int Size; public Rect Monitor, Work; public uint Flags; }
    delegate bool EnumMonitorProc(nint monitor, nint hdc, ref Rect rect, nint data);
    delegate bool EnumWindowProc(nint hwnd, nint data);
    [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(nint dc, nint clip, EnumMonitorProc proc, nint data);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumWindowProc proc, nint data);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(nint hwnd, out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(nint hwnd);
    [DllImport("user32.dll")] internal static extern bool IsIconic(nint hwnd);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(nint hwnd, StringBuilder text, int count);
    [DllImport("user32.dll")] internal static extern bool GetWindowRect(nint hwnd, out Rect rect);
    [DllImport("user32.dll")] internal static extern bool SetWindowPos(nint hwnd, nint after, int x, int y, int width, int height, uint flags);
    [DllImport("user32.dll")] internal static extern bool ShowWindow(nint hwnd, int command);
    [DllImport("user32.dll")] internal static extern bool SetForegroundWindow(nint hwnd);
    internal static Rect LeftMonitor()
    {
        var rects = new List<Rect>(); EnumDisplayMonitors(0, 0, (nint m, nint dc, ref Rect r, nint d) => { rects.Add(r); return true; }, 0);
        return rects.OrderBy(r => r.Left).FirstOrDefault(new Rect { Left = 0, Top = 0, Right = 1200, Bottom = 1920 });
    }
    internal static bool IsFullscreen(Rect rect)
    {
        bool found = false;
        EnumDisplayMonitors(0, 0, (nint m, nint dc, ref Rect r, nint d) => {
            if (Math.Abs(rect.Left-r.Left)<5 && Math.Abs(rect.Top-r.Top)<5 && Math.Abs(rect.Right-r.Right)<5 && Math.Abs(rect.Bottom-r.Bottom)<5) found = true;
            return true;
        }, 0); return found;
    }
    internal static List<nint> MusicWindows(bool includeHidden = false)
    {
        var pids = Process.GetProcessesByName("AppleMusic").Select(p => p.Id).ToHashSet(); var result = new List<nint>();
        EnumWindows((h, _) => { GetWindowThreadProcessId(h, out uint pid); if (!pids.Contains((int)pid) || (!includeHidden && !IsWindowVisible(h))) return true; var s = new StringBuilder(256); GetWindowText(h, s, 256); if (s.ToString() == "Apple Music") result.Add(h); return true; }, 0); return result;
    }
    internal static void MinimizeMusic() { foreach (var h in MusicWindows()) ShowWindow(h, 6); }
}

