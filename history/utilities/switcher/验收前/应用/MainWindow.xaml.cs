using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using FilePath = System.IO.Path;

namespace NetSwitch;

public sealed record Subscription(string id, string name, string quota, string[] nodes, string selected)
{
    public override string ToString() => name;
}
public sealed record Network(string desktop, string ai, string chain, bool healthy, bool tun,
    string label, string aiLabel, Subscription[] plans, string plan, string fl, string xx,
    string mode, bool xxRunning, bool flRunning, bool magpie, bool aiReady);
public sealed record Reply(bool ok, string message, Network? data, double elapsed);
public sealed record Route(string Key, string Label)
{
    public override string ToString() => Label;
}

public partial class MainWindow : Window
{
    private static readonly string Home = Directory.GetParent(AppContext.BaseDirectory.TrimEnd('\\'))!.FullName;
    private readonly Dictionary<string, (Button Button, TextBlock Detail, TextBlock Check)> cards = new();
    private static readonly Route[] Routes = [
        new("Yin", "YinNet  ·  无前置"), new("YinX", "XxYun  →  YinNet"),
        new("YinF", "FlClash  →  YinNet"), new("Xx", "XxYun"), new("Fl", "FlClash")];
    private bool busy;

    private static Brush Paint(string color) => (Brush)new BrushConverter().ConvertFromString(color)!;

    [STAThread]
    public static void Main(string[] args)
    {
        using var guard = new Mutex(true, @"Local\NetSwitchDeskWindow", out var created);
        if (!created)
        {
            using var self = Process.GetCurrentProcess();
            var other = Process.GetProcessesByName(self.ProcessName).FirstOrDefault(proc => proc.Id != self.Id);
            if (other != null && other.MainWindowHandle != IntPtr.Zero)
            {
                ShowWindow(other.MainWindowHandle, 9);
                SetForegroundWindow(other.MainWindowHandle);
            }
            return;
        }
        var app = new Application();
        var window = new MainWindow();
        if (args.Contains("--icon"))
        {
            window.SaveIcon();
            return;
        }
        app.Run(window);
    }

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr window, int command);
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr window);

    public MainWindow()
    {
        InitializeComponent();
        MaxHeight = SystemParameters.WorkArea.Height;
        MaxWidth = Math.Max(MinWidth, SystemParameters.WorkArea.Width);
        AddCard("Yin", "YinNet", "美国固定出口", "#00796B",
            "M12,1 L22,5 V11 C22,17 17,21 12,23 C7,21 2,17 2,11 V5 Z M7,11 L11,15 17,8");
        AddCard("Xx", "XxYun", "客户端节点", "#316BCE",
            "M5,19 C-1,19 -1,9 5,9 C6,0 18,0 19,10 C26,10 26,19 20,19 Z");
        AddCard("Fl", "FlClash", "本地订阅", "#8351BA",
            "M1,6 L12,1 23,6 12,11 Z M1,12 L12,17 23,12 M1,18 L12,23 23,18");
        AddCard("DIRECT", "关闭直连", "关闭系统代理与 TUN", "#53687D",
            "M12,1 V12 M6,4 A10,10 0 1 0 18,4");
        Chain.DisplayMemberPath = AiRoute.DisplayMemberPath = "Label";
        Chain.ItemsSource = Routes.Take(3).ToArray();
        AiRoute.ItemsSource = Routes;
        XxMode.ItemsSource = new[] { "按客户端规则分流", "使用客户端全局节点" };
        Loaded += async (_, _) => await Execute("status");
        Closing += (_, args) => { if (busy) args.Cancel = true; };
    }

    private void SaveIcon()
    {
        Logo.Measure(new Size(46, 46));
        Logo.Arrange(new Rect(0, 0, 46, 46));
        Logo.UpdateLayout();
        var image = new RenderTargetBitmap(256, 256, 96, 96, PixelFormats.Pbgra32);
        var visual = new DrawingVisual();
        using (var context = visual.RenderOpen())
            context.DrawRectangle(new VisualBrush(Logo), null, new Rect(0, 0, 256, 256));
        image.Render(visual);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(image));
        using var bytes = new MemoryStream();
        encoder.Save(bytes);
        using var output = new BinaryWriter(File.Create(FilePath.Combine(Home, "应用", "NetSwitch.ico")));
        output.Write(new byte[] { 0, 0, 1, 0, 1, 0, 0, 0, 0, 0, 1, 0, 32, 0 });
        output.Write((int)bytes.Length);
        output.Write(22);
        output.Write(bytes.ToArray());
    }

    private void AddCard(string key, string title, string hint, string color, string geometry)
    {
        var card = new Button { Margin = new Thickness(5, 0, 5, 0), Padding = new Thickness(15, 12, 15, 13),
            HorizontalContentAlignment = HorizontalAlignment.Stretch, BorderThickness = new Thickness(1.5) };
        AutomationProperties.SetName(card, title);
        AutomationProperties.SetAutomationId(card, "Switch" + key);
        var stack = new StackPanel();
        var header = new DockPanel();
        var tick = new TextBlock { FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = Paint("#006D60"),
            VerticalAlignment = VerticalAlignment.Center };
        DockPanel.SetDock(tick, Dock.Right);
        header.Children.Add(tick);
        header.Children.Add(new System.Windows.Shapes.Path { Width = 22, Height = 22, HorizontalAlignment = HorizontalAlignment.Left,
            Stroke = Paint(color), StrokeThickness = 2, Data = Geometry.Parse(geometry), Stretch = Stretch.Uniform,
            StrokeLineJoin = PenLineJoin.Round, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round });
        stack.Children.Add(header);
        stack.Children.Add(new TextBlock { Text = title, FontWeight = FontWeights.SemiBold, FontSize = 18, Margin = new Thickness(0, 7, 0, 0) });
        var detail = new TextBlock { Text = hint, Style = (Style)Resources["Sub"] };
        stack.Children.Add(detail);
        card.Content = stack;
        Modes.Children.Add(card);
        cards[key] = (card, detail, tick);
        card.Click += async (_, _) => await Execute("desktop",
            key == "Yin" ? (Chain.SelectedItem as Route)?.Key ?? "Yin" : key);
    }

    private void Present(Network state)
    {
        var selected = state.desktop.StartsWith("Yin") ? "Yin" : state.desktop;
        foreach (var (key, item) in cards)
        {
            var active = state.healthy && key == selected;
            item.Button.Background = Paint(active ? "#E2F5EF" : "#FFFFFF");
            item.Button.BorderBrush = Paint(active ? "#008370" : "#DCE4EB");
            item.Check.Text = active ? "✓  使用中" : "";
        }
        cards["Yin"].Detail.Text = state.chain switch { "YinX" => "XxYun 前置", "YinF" => "FlClash 前置", _ => "美国固定出口" };
        cards["Fl"].Detail.Text = state.fl + (state.flRunning ? " · 就绪" : "");
        cards["Xx"].Detail.Text = state.xx.Split("  ·")[0];
        Summary.Text = !state.healthy ? "系统代理与面板不一致，请修复入口" :
            state.desktop == "DIRECT" ? "桌面已直连 · 系统代理与 TUN 已关闭" :
            $"当前使用 {state.label}    /    系统代理已开{(state.tun ? "  +  TUN" : " · TUN 未开")}";
        Summary.Foreground = Paint(state.healthy ? "#426276" : "#A34A08");
        Ports.Text = state.healthy && state.desktop == "DIRECT" ? "桌面直连    /    AI  7892" : "桌面  17890    /    AI  7892";
        XxInfo.Text = state.xx;
        XxInfo.ToolTip = state.xx;
        AiStatus.Text = $"{(state.magpie ? "Magpie 3425" : "Magpie 离线")}   ·   {(state.aiReady ? state.aiLabel : "入口未启动")}";
        Chain.SelectedItem = Routes.FirstOrDefault(route => route.Key == state.chain);
        AiRoute.SelectedItem = Routes.FirstOrDefault(route => route.Key == state.ai);
        XxMode.SelectedIndex = state.mode == "global" ? 1 : 0;
        Plans.ItemsSource = state.plans;
        Plans.SelectedItem = state.plans.FirstOrDefault(plan => plan.id == state.plan) ?? state.plans.FirstOrDefault();
    }

    private async Task<Reply> InvokeTool(params string[] args)
    {
        var start = new ProcessStartInfo(System.IO.Path.Combine(System.Environment.GetFolderPath(System.Environment.SpecialFolder.ProgramFiles), @"Python312\python.exe")) {
            WorkingDirectory = Home, UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardOutput = true, RedirectStandardError = true };
        start.ArgumentList.Add("-B");
        start.ArgumentList.Add(FilePath.Combine(Home, "switcher.py"));
        foreach (var argument in args) start.ArgumentList.Add(argument);
        using var child = Process.Start(start)!;
        var output = child.StandardOutput.ReadToEndAsync();
        var errors = child.StandardError.ReadToEndAsync();
        await child.WaitForExitAsync();
        await errors;
        return JsonSerializer.Deserialize<Reply>(await output) ?? throw new InvalidDataException();
    }

    private async Task Execute(params string[] args)
    {
        if (busy) return;
        busy = true;
        Panel.IsEnabled = false;
        Progress.Visibility = Visibility.Visible;
        Clock.Text = "";
        Info.Foreground = Paint("#295B7E");
        Info.Text = args[0] switch {
            "status" => "正在读取本机状态…", "check" => "正在分别检测桌面和 AI 出口…",
            "open" or "agy" => "正在打开客户端…", "client" => "正在应用节点并验证连接…",
            "repair" => "正在恢复本地入口…", _ => "正在验证目标线路并切换…" };
        try
        {
            var result = await InvokeTool(args);
            var state = result.data ?? (await InvokeTool("status")).data;
            if (state != null) Present(state);
            Info.Text = string.IsNullOrEmpty(result.message) ? "选上方卡片即可切换。关闭本窗口不影响当前网络。" : result.message;
            Info.Foreground = Paint(result.ok ? "#1D5455" : "#A53B21");
            Clock.Text = DateTime.Now.ToString("HH:mm:ss") + (result.elapsed > .1 ? $"  ·  {result.elapsed:0.0} 秒" : "");
        }
        catch (Exception)
        {
            Info.Text = "无法读取本机控制程序，请检查 Python 和运行目录。";
            Info.Foreground = Paint("#A53B21");
        }
        finally
        {
            Progress.Visibility = Visibility.Collapsed;
            Panel.IsEnabled = true;
            busy = false;
        }
    }

    private void PlanChanged(object sender, SelectionChangedEventArgs args)
    {
        if (Plans.SelectedItem is not Subscription plan) return;
        Nodes.ItemsSource = plan.nodes;
        Nodes.SelectedItem = plan.selected;
        Quota.Text = plan.quota + (plan.name.Contains("魔戒") ? " · 按量" : "");
    }

    private async void Detect(object sender, RoutedEventArgs args) => await Execute("check");
    private async void RefreshState(object sender, RoutedEventArgs args) => await Execute("status");
    private async void ConnectYin(object sender, RoutedEventArgs args) => await Execute("desktop", (Chain.SelectedItem as Route)?.Key ?? "Yin");
    private async void OpenXx(object sender, RoutedEventArgs args) => await Execute("open", "Xx");
    private async void OpenFl(object sender, RoutedEventArgs args) => await Execute("open", "Fl");
    private async void OpenAgy(object sender, RoutedEventArgs args) => await Execute("agy");
    private async void ApplyXx(object sender, RoutedEventArgs args) => await Execute("client", "Xx", XxMode.SelectedIndex == 0 ? "rule" : "global");
    private async void ApplyAi(object sender, RoutedEventArgs args) => await Execute("ai", (AiRoute.SelectedItem as Route)?.Key ?? "Yin");
    private async void ApplyFl(object sender, RoutedEventArgs args)
    {
        if (Plans.SelectedItem is Subscription plan && Nodes.SelectedItem is string node)
            await Execute("client", "Fl", plan.id, node);
    }
    private async void Repair(object sender, RoutedEventArgs args) => await Execute("repair");
    private void OpenSystem(object sender, RoutedEventArgs args) => Process.Start(new ProcessStartInfo("ms-settings:network-proxy") { UseShellExecute = true });
    private void OpenLog(object sender, RoutedEventArgs args) => Process.Start(new ProcessStartInfo("notepad.exe") { ArgumentList = { FilePath.Combine(Home, "检测记录.log") } });
}
