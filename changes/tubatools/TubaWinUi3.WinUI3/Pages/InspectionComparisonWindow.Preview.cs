using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using TubaWinUi3.Models;
using TubaWinUi3.Services;
using Windows.UI;

namespace TubaWinUi3.Pages;

public sealed partial class InspectionComparisonWindow
{
    private const double PortraitWidth = 540;
    private static readonly SolidColorBrush Board = BrushFrom(13, 24, 40);
    private static readonly SolidColorBrush CardFill = BrushFrom(24, 40, 61);
    private static readonly SolidColorBrush HeroFill = BrushFrom(23, 54, 83);
    private static readonly SolidColorBrush Hairline = BrushFrom(53, 77, 102);
    private static readonly SolidColorBrush Ink = BrushFrom(245, 249, 255);
    private static readonly SolidColorBrush Muted = BrushFrom(178, 199, 222);
    private static readonly SolidColorBrush Accent = BrushFrom(139, 218, 255);
    private static readonly SolidColorBrush Improved = BrushFrom(121, 239, 184);
    private static readonly SolidColorBrush Declined = BrushFrom(255, 163, 155);

    private double _portraitHeight;
    private readonly Viewbox _portraitStage = new() { Stretch = Stretch.Uniform };

    private void RenderPortrait(PerformanceBenchmarkResult? before, PerformanceBenchmarkResult? after, InspectionComparisonResult? result, string notice)
    {
        bool tall = _portraitHeight == 960;
        const double inset = 20;
        double width = PortraitWidth - 2 * inset;
        var body = new Grid { RowSpacing = tall ? 12 : 8 };
        body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        body.Children.Add(BuildPortraitHeading(before, after, tall));

        body.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        var metrics = new Grid { RowSpacing = tall ? 9 : 6 };
        body.Children.Add(metrics);
        Grid.SetRow(metrics, 1);

        if (result is { Allowed: true })
        {
            var rows = result.Rows.OrderBy(row => row.Key == "gpu-fps" ? 0 : 1).Append(result.Power).ToArray();
            for (int i = 0; i < rows.Length; i++)
            {
                var row = rows[i];
                bool hero = row.Key == "gpu-fps";
                metrics.RowDefinitions.Add(new RowDefinition { Height = new GridLength(hero ? 1.3 : 1, GridUnitType.Star) });
                var card = BuildPortraitMetric(row, width, tall, hero);
                metrics.Children.Add(card);
                Grid.SetRow(card, i);
            }
        }
        else
        {
            var message = PortraitText(notice, 24, Ink, "Portrait_Message");
            message.Margin = new Thickness(16);
            message.VerticalAlignment = VerticalAlignment.Center;
            metrics.Children.Add(message);
        }

        var surface = new Border { Width = PortraitWidth, Height = _portraitHeight, Padding = new Thickness(inset), Background = Board, Child = body };
        AutomationProperties.SetAutomationId(surface, "InspectionComparePortraitDesign");
        _portraitStage.Child = surface;
    }

    private StackPanel BuildPortraitHeading(PerformanceBenchmarkResult? before, PerformanceBenchmarkResult? after, bool tall)
    {
        string title = _modes.SelectedIndex == 0 ? "清灰前后对比" : "不同机型对比";
        var header = new StackPanel { Spacing = tall ? 6 : 3 };
        header.Children.Add(PortraitText(title, tall ? 42 : 36, Ink, "Portrait_Title", bold: true));
        if (before == null || after == null) return header;

        string first = DescribeHardware(before);
        string second = DescribeHardware(after);
        header.Children.Add(PortraitText(first == second ? first : $"前  {first}\n后  {second}", tall ? 19 : 16, Muted, "Portrait_Hardware"));
        var columns = new Grid { ColumnSpacing = 12 };
        columns.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        columns.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var earlier = PortraitText($"前  {before.TestTime:MM-dd HH:mm}", tall ? 20 : 17, Muted, "Portrait_DateBefore", bold: true);
        var later = PortraitText($"后  {after.TestTime:MM-dd HH:mm}", tall ? 20 : 17, Accent, "Portrait_DateAfter", bold: true);
        columns.Children.Add(earlier);
        columns.Children.Add(later);
        Grid.SetColumn(later, 1);
        header.Children.Add(columns);
        return header;
    }

    private static string DescribeHardware(PerformanceBenchmarkResult record)
    {
        string cpu = System.Text.RegularExpressions.Regex.Replace(record.CpuName ?? "", @"^\d+(?:st|nd|rd|th) Gen |\(R\)|\(TM\)", "").Trim();
        string gpu = (record.GpuName ?? "").Replace("NVIDIA GeForce ", "", StringComparison.OrdinalIgnoreCase)
            .Replace(" Laptop GPU", "", StringComparison.OrdinalIgnoreCase).Trim();
        return string.Join("  /  ", new[] { cpu, gpu }.Where(name => name.Length > 0));
    }

    private static Border BuildPortraitMetric(InspectionDifference row, double width, bool tall, bool hero)
    {
        const double padding = 14;
        string id = "Portrait_" + row.Key;
        bool power = row.Unit == "W";
        var label = PortraitText(row.Label, tall ? 22 : 19, hero ? Accent : Muted, id + "_Label", bold: true);
        string trendText = row.Percent is { } pct && row.Delta != 0
            ? $"{pct:+0.00;-0.00;0.00}%"
            : row.Delta.HasValue ? FormatDelta(row) : "";
        var trend = PortraitText(trendText, tall ? 25 : 21,
            power || row.Delta == 0 ? Muted : row.Improved == true ? Improved : row.Improved == false ? Declined : Muted,
            id + "_Delta", bold: true);
        trend.TextAlignment = TextAlignment.Right;
        var head = TwoColumns(label, trend);
        head.ColumnDefinitions[0].Width = new GridLength(1.3, GridUnitType.Star);
        double fontSize = hero ? (tall ? 54 : 47) : (tall ? 39 : 34);
        var values = TwoColumns(
            PortraitText(InspectionMeasurements.Metric(row.Before, row.Unit), fontSize, Muted, id + "_Before", bold: true),
            PortraitText(InspectionMeasurements.Metric(row.After, row.Unit), fontSize, hero ? Accent : Ink, id + "_After", bold: true));
        var content = new StackPanel { Width = width - 2 * padding - 2, Spacing = 2, Children = { head, values } };
        var fit = new Viewbox { Child = content, Stretch = Stretch.Uniform, StretchDirection = StretchDirection.DownOnly, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center };
        return new Border { Child = fit, Background = hero ? HeroFill : CardFill, BorderBrush = Hairline, BorderThickness = new Thickness(1), Padding = new Thickness(padding, tall ? 5 : 3, padding, tall ? 5 : 3), CornerRadius = new CornerRadius(hero ? 15 : 10) };
    }

    private static Grid TwoColumns(FrameworkElement first, FrameworkElement second)
    {
        var grid = new Grid { ColumnSpacing = 12 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.Children.Add(first);
        grid.Children.Add(second);
        Grid.SetColumn(second, 1);
        return grid;
    }

    private static TextBlock PortraitText(string text, double size, Brush color, string id, bool bold = false)
    {
        var block = new TextBlock { Text = text, FontSize = size, FontWeight = bold ? FontWeights.Bold : FontWeights.Normal, Foreground = color, TextWrapping = TextWrapping.Wrap, Language = "zh-CN" };
        AutomationProperties.SetAutomationId(block, id);
        return block;
    }

    private static SolidColorBrush BrushFrom(byte red, byte green, byte blue) => new(Color.FromArgb(255, red, green, blue));
}
