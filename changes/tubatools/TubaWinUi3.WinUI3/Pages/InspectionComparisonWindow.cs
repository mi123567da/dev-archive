using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using TubaWinUi3.Controls;
using TubaWinUi3.Models;
using TubaWinUi3.Services;
using Windows.Graphics;

namespace TubaWinUi3.Pages;

public sealed partial class InspectionComparisonWindow : Window
{
    private List<PerformanceBenchmarkResult> _records;
    private readonly Action<PerformanceBenchmarkResult> _load;
    private readonly ComboBox _before = new() { HorizontalAlignment = HorizontalAlignment.Stretch };
    private readonly ComboBox _after = new() { HorizontalAlignment = HorizontalAlignment.Stretch };
    private readonly TabView _modes = new() { IsAddTabButtonVisible = false, Height = 48 };
    private readonly StackPanel _rows = new() { Spacing = 12 };
    private readonly TextBlock _notice = new() { TextWrapping = TextWrapping.Wrap, FontSize = 13 };
    private readonly TextBlock _hardware = new() { TextWrapping = TextWrapping.Wrap, FontSize = 14 };
    // 视图切换：表格（默认）/ 竖版预览 9:16 / 竖版预览 3:4。索引顺序与 PortraitKinds 一致。
    private readonly ComboBox _viewMode = new() { MinWidth = 200, HorizontalAlignment = HorizontalAlignment.Right };
    private readonly StackPanel _officeButtons = new() { Orientation = Orientation.Horizontal, Spacing = 10 };
    private readonly StackPanel _information = new() { Spacing = 10 };
    private readonly Grid _selectors = new() { ColumnSpacing = 16, ColumnDefinitions = { new() { Width = new GridLength(1, GridUnitType.Star) }, new() { Width = new GridLength(1, GridUnitType.Star) } } };
    private readonly ScrollViewer _table = new() { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollMode = ScrollMode.Disabled };
    private readonly Grid _root = new()
    {
        Padding = new Thickness(24), RowSpacing = 14,
        RowDefinitions = { new() { Height = GridLength.Auto }, new() { Height = GridLength.Auto }, new() { Height = GridLength.Auto }, new() { Height = GridLength.Auto }, new() { Height = new GridLength(1, GridUnitType.Star) } }
    };
    private bool _ready;

    public InspectionComparisonWindow(List<PerformanceBenchmarkResult> records, Action<PerformanceBenchmarkResult> load, Func<bool>? canLoad = null)
    {
        _records = records; _load = load;
        Title = "验机数据对比"; AppWindow.Title = Title;
        try { AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory, "Assets", "AppIcon.ico")); } catch { }
        // 大字号表格需要更宽的窗口：1280×920 保证“+4127.0 分（+307.30%）”这类长文本单行展示。
        AppWindow.Resize(new SizeInt32(1280, 920));
        var heading = new TextBlock { Text = "验机数据对比", FontSize = 24, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
        var import = new Button { Content = "导入数据文件夹…" };
        AutomationProperties.SetAutomationId(import, "InspectionCompareImport");
        import.Click += OnImport;
        // 导出给客户看的对比报告（离线 HTML，深色专业样式；差值与本窗口同一套逻辑）。
        var export = new Button { Content = "导出对比报告…" };
        AutomationProperties.SetAutomationId(export, "InspectionCompareExport");
        export.Click += OnExport;
        _officeButtons.Children.Add(import); _officeButtons.Children.Add(export);
        // 视图切换（UIA: InspectionCompareViewMode，SelectedIndex 0=表格 1=9:16 2=3:4）。
        AutomationProperties.SetAutomationId(_viewMode, "InspectionCompareViewMode");
        AutomationProperties.SetHelpText(_viewMode, "0 表格视图（默认）；1 竖版预览 9:16；2 竖版预览 3:4");
        foreach (string label in new[] { "表格视图（默认）", "竖版预览 9:16", "竖版预览 3:4" }) _viewMode.Items.Add(label);
        _viewMode.SelectedIndex = 0;
        _viewMode.SelectionChanged += (_, _) => ApplyViewMode();
        AutomationProperties.SetName(_viewMode, "对比显示方式");
        var top = new Grid
        {
            ColumnSpacing = 16,
            ColumnDefinitions = { new() { Width = new GridLength(1, GridUnitType.Star) }, new() { Width = GridLength.Auto }, new() { Width = GridLength.Auto } },
            Children = { heading, _officeButtons, _viewMode }
        };
        Grid.SetColumn(_officeButtons, 1); Grid.SetColumn(_viewMode, 2); _root.Children.Add(top);

        _modes.TabItems.Add(new TabViewItem { Header = "清灰前后对比", IsClosable = false });
        _modes.TabItems.Add(new TabViewItem { Header = "不同机型对比", IsClosable = false });
        AutomationProperties.SetAutomationId(_modes, "InspectionCompareMode");
        _modes.SelectionChanged += (_, _) => Render();
        _root.Children.Add(_modes); Grid.SetRow(_modes, 1);

        AutomationProperties.SetAutomationId(_before, "InspectionCompareBefore");
        AutomationProperties.SetAutomationId(_after, "InspectionCompareAfter");
        _selectors.Children.Add(new StackPanel { Spacing = 6, Children = { Text("前 / 基准记录", 13), _before } });
        var afterPanel = new StackPanel { Spacing = 6, Children = { Text("后 / 比较记录", 13), _after } };
        _selectors.Children.Add(afterPanel); Grid.SetColumn(afterPanel, 1);
        _root.Children.Add(_selectors); Grid.SetRow(_selectors, 2);
        _before.SelectionChanged += (_, _) => Render(); _after.SelectionChanged += (_, _) => Render();

        var loadButton = new Button { Content = "查看后次完整记录", HorizontalAlignment = HorizontalAlignment.Left };
        AutomationProperties.SetAutomationId(loadButton, "InspectionCompareLoadAfter");
        loadButton.Click += (_, _) =>
        {
            if (Selected(_after) is not { } record) return;
            if (canLoad?.Invoke() == false)
            {
                SetNotice("请返回验机页面，等本次测试和保存完成后再载入历史记录。");
                return;
            }
            _load(record);
            Close();
        };
        AutomationProperties.SetAutomationId(_notice, "InspectionComparisonNotice");
        _information.Children.Add(_hardware); _information.Children.Add(_notice); _information.Children.Add(loadButton);
        _root.Children.Add(_information); Grid.SetRow(_information, 3);
        // 第 5 行：表格与竖版预览舞台叠放，按视图模式二选一显示。
        _table.Content = _rows;
        _root.Children.Add(_table); Grid.SetRow(_table, 4);
        _root.Children.Add(_portraitStage); Grid.SetRow(_portraitStage, 4);
        _portraitStage.Visibility = Visibility.Collapsed;
        _root.RequestedTheme = ThemeService.CurrentElementTheme;
        Content = _root;
        _ready = true; RebuildChoices();
    }

    private static TextBlock Text(string text, double size = 14) => new() { Text = text, FontSize = size, TextWrapping = TextWrapping.Wrap };
    private static PerformanceBenchmarkResult? Selected(ComboBox combo) => (combo.SelectedItem as ComboBoxItem)?.Tag as PerformanceBenchmarkResult;

    /// <summary>统一写入提示文字：空文字时整块折叠，避免清灰模式下留出一条空白缝隙。</summary>
    private void SetNotice(string text)
    {
        _notice.Text = text ?? string.Empty;
        _notice.Visibility = string.IsNullOrWhiteSpace(_notice.Text) ? Visibility.Collapsed : Visibility.Visible;
    }

    private void RebuildChoices()
    {
        _ready = false; _before.Items.Clear(); _after.Items.Clear();
        foreach (var record in _records)
        {
            string label = $"{record.TestTime:yyyy-MM-dd HH:mm:ss} · {record.CpuName} · {record.GpuName}";
            foreach (var combo in new[] { _before, _after }) combo.Items.Add(new ComboBoxItem { Content = label, Tag = record });
        }
        if (_records.Count > 0) { _before.SelectedIndex = Math.Max(0, _records.Count - 2); _after.SelectedIndex = _records.Count - 1; }
        _ready = true; Render();
    }

    /// <summary>按当前选择求值：表格与竖版预览共用同一份 InspectionComparison 结果与提示原文。</summary>
    private (PerformanceBenchmarkResult? Before, PerformanceBenchmarkResult? After, InspectionComparisonResult? Result, string Notice) Evaluate()
    {
        var before = Selected(_before); var after = Selected(_after);
        _hardware.Text = before == null || after == null ? "" : $"前：{before.CpuName} / {before.GpuName}\n后：{after.CpuName} / {after.GpuName}";
        if (before == null || after == null) return (before, after, null, "请先完成两次验机，或导入本地 / U 盘“数据”文件夹中的记录。");
        if (ReferenceEquals(before, after)) return (before, after, null, "请选择前、后两次不同的记录。当前仍可查看这份记录的完整数据。");
        var result = InspectionComparison.Compare(before, after, cleaning: _modes.SelectedIndex == 0);
        return (before, after, result, result.Message);
    }

    /// <summary>视图切换：竖版预览时隐藏导入/导出、硬件说明、提示与“查看后次完整记录”等办公控件，让竖版画面占满剩余空间。</summary>
    private void ApplyViewMode()
    {
        _portraitHeight = _viewMode.SelectedIndex switch { 1 => 960, 2 => 720, _ => 0 };
        bool preview = _portraitHeight > 0;
        var tableVisibility = preview ? Visibility.Collapsed : Visibility.Visible;
        _officeButtons.Visibility = _information.Visibility = _modes.Visibility = _selectors.Visibility = _table.Visibility = tableVisibility;
        _portraitStage.Visibility = preview ? Visibility.Visible : Visibility.Collapsed;
        _root.Padding = preview ? new Thickness(12, 6, 12, 8) : new Thickness(24);
        _root.RowSpacing = preview ? 2 : 14;
        Render();
    }

    private void Render()
    {
        if (!_ready) return;
        var (before, after, result, notice) = Evaluate();
        SetNotice(notice);
        if (_portraitHeight > 0) { RenderPortrait(before, after, result, notice); return; }
        _rows.Children.Clear();
        if (result == null || !result.Allowed) return;
        var headings = RowGrid();
        int index = 0;
        foreach (string heading in new[] { "指标", "前", "后", "后比前的变化" })
        {
            var text = Text(heading, 18);
            text.FontWeight = FontWeights.Bold; text.VerticalAlignment = VerticalAlignment.Center;
            headings.Children.Add(text); Grid.SetColumn(text, index++);
        }
        // 表头左右内边距与下方行卡片对齐：卡片 = 1px 边框 + 18px 内边距 = 19px。
        _rows.Children.Add(new Border { Child = headings, Padding = new Thickness(19, 4, 19, 4) });
        if (result.Rows.Count == 0) _rows.Children.Add(Text("这两次记录暂无可列出的改善项。", 20));
        foreach (var row in result.Rows) AddMetric(row);
        var powerHeading = Text("功耗参考 · 不计入改善项", 16);
        powerHeading.FontWeight = FontWeights.SemiBold; powerHeading.Margin = new Thickness(0, 8, 0, 0);
        _rows.Children.Add(powerHeading);
        AddMetric(result.Power);
    }

    /// <summary>列宽比例：指标 1.35 / 前 1 / 后 1 / 变化 1.75，长变化文本在 1280 宽下仍单行。</summary>
    private static Grid RowGrid() => new()
    {
        ColumnSpacing = 10,
        ColumnDefinitions = { new() { Width = new GridLength(1.35, GridUnitType.Star) }, new() { Width = new GridLength(1, GridUnitType.Star) }, new() { Width = new GridLength(1, GridUnitType.Star) }, new() { Width = new GridLength(1.75, GridUnitType.Star) } }
    };

    /// <summary>变化文本：表格与竖版预览共用。缺失数据保持“未获取完整数据”，不填 0。</summary>
    internal static string FormatDelta(InspectionDifference row) => !row.Delta.HasValue ? "未获取完整数据"
        : row.Unit == "℃" ? row.Delta < 0 ? $"降低 {Math.Abs(row.Delta.Value):F1} ℃" : row.Delta > 0 ? $"升高 {row.Delta:F1} ℃" : "无变化"
        : $"{row.Delta:+0.0;-0.0;0.0} {row.Unit}" + (row.Percent.HasValue ? $"（{row.Percent:+0.00;-0.00;0.00}%）" : "");

    private void AddMetric(InspectionDifference row)
    {
        var grid = RowGrid();
        string[] values = [row.Label, InspectionMeasurements.Metric(row.Before, row.Unit), InspectionMeasurements.Metric(row.After, row.Unit), FormatDelta(row)];
        string[] fields = ["Label", "Before", "After", "Delta"];
        // 字号层次：指标名 20 / 前后值 24 / 变化 25，变化列最大最醒目。
        double[] sizes = [20, 24, 24, 25];
        for (int i = 0; i < values.Length; i++)
        {
            var text = Text(values[i], sizes[i]);
            text.FontWeight = i == 0 ? FontWeights.SemiBold : FontWeights.Bold;
            text.VerticalAlignment = VerticalAlignment.Center;
            AutomationProperties.SetAutomationId(text, "Compare_" + row.Key + "_" + fields[i]);
            if (i == 3 && row.Improved.HasValue && row.Delta != 0)
                text.Foreground = new SolidColorBrush(row.Improved.Value ? ThemeColors.AccentGreen : ThemeColors.AccentRed);
            grid.Children.Add(text); Grid.SetColumn(text, i);
        }
        var border = new Border
        {
            Child = grid, Padding = new Thickness(18, 16, 18, 16), CornerRadius = new CornerRadius(10), BorderThickness = new Thickness(1),
            Background = (Brush)Application.Current.Resources["CardBackgroundFillColorDefaultBrush"], BorderBrush = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"]
        };
        _rows.Children.Add(border);
    }

    /// <summary>把当前选中的前、后两条记录按当前页签模式导出为离线 HTML 报告。</summary>
    private void OnExport(object sender, RoutedEventArgs e)
    {
        var before = Selected(_before); var after = Selected(_after);
        if (before == null || after == null) { SetNotice("请先选择前、后两次记录，再导出对比报告。"); return; }
        if (ReferenceEquals(before, after)) { SetNotice("请选择前、后两次不同的记录，再导出对比报告。"); return; }
        bool cleaning = _modes.SelectedIndex == 0;
        try
        {
            string folder = InspectionStorage.EnsurePortableDataFolder();
            string filename = InspectionReportHtml.ComparisonFileName(before, after, cleaning);
            string? path = Win32Dialogs.PickSave("HTML 报告\0*.html\0\0", "html", Path.Combine(folder, filename), folder);
            if (string.IsNullOrWhiteSpace(path)) return;
            InspectionArchive.WriteText(path, InspectionReportHtml.BuildComparison(before, after, cleaning));
            SetNotice("对比报告已导出：" + path);
        }
        catch (Exception ex) { SetNotice("导入失败：" + ex.Message); }
    }

    private async void OnImport(object sender, RoutedEventArgs e)
    {
        var input = new TextBox { PlaceholderText = "选择“数据”文件夹，或某一次记录的文件夹", MinWidth = 350 };
        AutomationProperties.SetAutomationId(input, "InspectionImportPath");
        var browse = new Button { Content = "选择文件夹…" };
        browse.Click += async (_, _) => { string? p = await Win32Dialogs.PickFolderAsync(); if (p != null) input.Text = p; };
        var dialog = new FluentContentDialog
        {
            Title = "导入验机记录", Content = new StackPanel { Spacing = 12, Children = { input, browse } },
            PrimaryButtonText = "导入", CloseButtonText = "取消", XamlRoot = ((FrameworkElement)Content).XamlRoot, RequestedTheme = ((FrameworkElement)Content).ActualTheme
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        try
        {
            var imported = await Task.Run(() => InspectionStorage.ReadFolder(input.Text.Trim()));
            if (imported.Count == 0) { SetNotice("没有找到可读取的完整验机记录。请选择包含 result.json 的记录目录或“数据”目录。"); return; }
            _records = _records.Concat(imported).GroupBy(r => string.IsNullOrWhiteSpace(r.RecordId) ? Path.GetFileName(r.RecordDirectory) : r.RecordId).Select(g => g.Last()).OrderBy(r => r.TestTime).ToList();
            RebuildChoices();
        }
        catch (Exception ex) { SetNotice("导出失败：" + ex.Message); }
    }
}
