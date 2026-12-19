using System.Text.Json;
using System.Text.Json.Nodes;
using TubaWinUi3.Models;

namespace TubaWinUi3.Services;

/// <summary>
/// 给客户看的验机报告：把 <c>Assets\Benchmark\inspection-report.js</c> 与数据内联成一个离线 HTML
/// （无外部 CDN、无新依赖，客户机断网也能打开）。所有数值都来自真实记录，差值与改善 / 退步判定
/// 与验机数据对比窗口共用同一套 <see cref="InspectionComparison.Compare"/> 逻辑。
/// </summary>
internal static class InspectionReportHtml
{
    internal const string RecordTitle = "CPU与GPU验机报告", ComparisonTitle = "验机对比报告";

    internal static string ReportScript => File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "Assets", "Benchmark", "inspection-report.js"));

    /// <summary>单次记录的 report.html（每条记录目录一份）。<paramref name="script"/> 仅供外部核验脚本注入同一份 inspection-report.js，运行时不传。</summary>
    internal static string BuildRecord(PerformanceBenchmarkResult result, string? script = null) =>
        Document(RecordTitle, "window.renderInspectionReport(" + SafeJson(PerformanceBenchmarkService.BuildReportJson(result)) + ");", script);

    /// <summary>
    /// 两次记录的对比报告。<paramref name="cleaning"/> 为 true 时按清灰前后对比校验（与窗口一致）；
    /// rows 始终是全部指标（含改善 / 退步标记），报告里改善项绿色、退步项红色，功耗单独分区。
    /// </summary>
    internal static string BuildComparison(PerformanceBenchmarkResult before, PerformanceBenchmarkResult after, bool cleaning, string? script = null)
    {
        var full = InspectionComparison.Compare(before, after, cleaning: false);
        var check = InspectionComparison.Compare(before, after, cleaning);
        // 清灰模式通过时不带提示（与窗口一致）；其它情况把软件的说明带给报告（只去掉「可切换…」这类窗口操作语）。
        string message = cleaning && check.Allowed ? "" : ReportMessage(check.Message);
        var json = JsonSerializer.Serialize(new
        {
            comparison = true, cleaning, mode = cleaning ? "cleaning" : "ordinary",
            before = JsonNode.Parse(PerformanceBenchmarkService.BuildReportJson(before)),
            after = JsonNode.Parse(PerformanceBenchmarkService.BuildReportJson(after)),
            allowed = check.Allowed, message,
            rows = full.Rows.Select(Row).ToArray(),
            power = Row(full.Power)
        });
        return Document(ComparisonTitle, "window.renderInspectionReport(" + SafeJson(json) + ");", script);

        static object Row(InspectionDifference r) => new { key = r.Key, label = r.Label, unit = r.Unit, before = r.Before, after = r.After, improved = r.Improved, delta = r.Delta, percent = r.Percent };
    }

    /// <summary>对比窗口里的提示带有「可切换…」这类只对窗口有意义的操作语，报告里只保留第一句事实说明。</summary>
    internal static string ReportMessage(string? message)
    {
        string first = (message ?? "").Split('。')[0].Trim();
        return first.Length == 0 ? (message ?? "") : first + "。";
    }

    /// <summary>导出文件名：验机对比报告_前次时间_后次时间.html。</summary>
    internal static string ComparisonFileName(PerformanceBenchmarkResult before, PerformanceBenchmarkResult after, bool cleaning) =>
        (cleaning ? "清灰前后对比报告_" : "验机对比报告_") + before.TestTime.ToString("yyyyMMdd_HHmm") + "_" + after.TestTime.ToString("yyyyMMdd_HHmm") + ".html";

    private static string Document(string title, string call, string? script) =>
        "<!doctype html><html lang=\"zh-CN\"><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>" + title + "</title><div id=\"report\"></div><script>" + (script ?? ReportScript) + "\n" + call + "</script></html>";

    /// <summary>JSON 放进 &lt;script&gt; 里要防止 &lt;/script&gt; 提前结束脚本（硬件名等字符串内容不可控）。</summary>
    internal static string SafeJson(string json) => json.Replace("<", "\\u003C").Replace("\u2028", "\\u2028").Replace("\u2029", "\\u2029");
}
