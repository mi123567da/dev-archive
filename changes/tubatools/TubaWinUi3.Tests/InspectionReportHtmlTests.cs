using System.Text.Json;
using TubaWinUi3.Models;
using TubaWinUi3.Services;

namespace TubaWinUi3.Tests;

/// <summary>给客户看的验机报告（单次记录 / 两次对比）：离线自包含、不丢字段、差值与对比窗口同一套逻辑。</summary>
public sealed class InspectionReportHtmlTests
{
    private const string ForbiddenSentence = "仅显示改善项";

    private static PerformanceBenchmarkResult Record(string id, int minute, double score, double fps, double temp, double? power) => new()
    {
        RecordId = id, RecordDirectory = Path.Combine(Path.GetTempPath(), "report-" + id), TestTime = new DateTime(2026, 12, 3, 19, 0, 0).AddMinutes(minute),
        DeviceKey = "same-device", StorageStage = InspectionStorage.Complete, RunStatus = "Completed", CompletedStages = [0, 4], RequestedStages = [0, 4],
        TotalDuration = TimeSpan.FromMinutes(3), CpuName = "CPU-X", GpuName = "GPU-X", MotherboardName = "Vendor Model BIOS 1.0", OsName = "Windows 11", MemoryInfo = "16 GB", DiskInfo = "SSD", DisplayInfo = "1920 x 1080",
        Cpu = new CpuBenchmarkResult { SingleCoreIterations = 500 + minute, MultiCoreIterations = 3000 + minute * 10, Grade = "B+", TotalScore = 60, Rounds = [new() { Round = 1, SingleCore = 498.25, MultiCore = 2990.5 }, new() { Round = 2, SingleCore = 501.5, MultiCore = 3005.75 }, new() { Round = 3, SingleCore = 500.2, MultiCore = 3003.7 }] }, // 3 轮才满足 CanCompare
        Gpu = new GpuBenchmarkResult
        {
            GpuName = "GPU-X", AvgFps = fps, FurMarkScore = (int)score, MinFps = fps - 5, MaxFps = fps + 3, AverageTemperatureC = temp, MaximumTemperatureC = temp + 4, AveragePowerW = power,
            TemperatureSampleCount = 55, PowerSampleCount = power.HasValue ? 55 : 0, RequestedSeconds = 60, BenchmarkSeconds = 60.003, Grade = "S", TotalScore = 139,
            TelemetryWarning = power.HasValue ? "" : "功耗未获取或采样不足，未填入0。",
            Samples = [new() { Seconds = 5.027, TemperatureC = temp - 5, PowerW = power }, new() { Seconds = 6.1, TemperatureC = temp, PowerW = power }]
        }
    };

    [Fact]
    public void RecordHtml_IsSelfContained_AndContainsRawSamples()
    {
        var result = Record("r1", 0, 5470, 91, 77, null);
        string html = InspectionReportHtml.BuildRecord(result);
        Assert.StartsWith("<!doctype html>", html);
        Assert.Contains("<title>" + InspectionReportHtml.RecordTitle + "</title>", html);
        Assert.Contains("window.renderInspectionReport(", html);
        Assert.Contains(InspectionReportHtml.ReportScript, html);                       // 脚本内联
        Assert.DoesNotContain("http://", html, StringComparison.OrdinalIgnoreCase);       // 不引用外部资源
        Assert.DoesNotContain("https://", html, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("<link", html, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain(ForbiddenSentence, html);
        // 数据字段（新增 recordId / grade / samples 原样进入报告数据）
        Assert.Contains("\"recordId\":\"r1\"", html);
        Assert.Contains("\"samples\":[{\"s\":5.027,\"t\":72,\"p\":null}", html);
        Assert.Contains("\"averagePowerW\":null", html);
        Assert.Contains("\"telemetryWarning\":\"\\u529F\\u8017\\u672A\\u83B7\\u53D6", html); // 原有字段保持软件的 ASCII 转义格式
        // 旧报告展示过的字段一个不少
        foreach (string key in new[] { "testTime", "durationMode", "runStatus", "completedStages", "recordDirectory", "totalDuration", "cpuName", "gpuName", "osName", "motherboardName", "memoryInfo", "diskInfo", "displayInfo",
                 "singleCoreScore", "rounds", "singleCoreIterations", "multiCoreScore", "multiCoreIterations", "latencyScore", "latencyMatrix",
                 "gpuName", "gpuIndex", "renderScore", "renderFps", "furMarkScore", "avgFps", "minFps", "maxFps", "averageTemperatureC", "maximumTemperatureC", "averagePowerW",
                 "temperatureSampleCount", "powerSampleCount", "requestedSeconds", "benchmarkSeconds", "telemetryWarning", "gamingScore", "gamingGrade", "officeScore", "officeGrade", "winScore", "winGrade", "winBestAvgMs" })
            Assert.Contains("\"" + key + "\":", html);
    }

    [Fact]
    public void ComparisonHtml_CarriesAllMetricRowsAndPower_WithWindowComparisonLogic()
    {
        // 取自真实 HP 记录的形态：前 22 FPS / 58 ℃，后 93 FPS / 63.7 ℃ —— 分数与帧率改善、温度退步
        var before = Record("before", 0, 1343, 22, 58.0, null); var after = Record("after", 76, 5575, 93, 63.7, null);
        string html = InspectionReportHtml.BuildComparison(before, after, cleaning: true);
        Assert.Contains("\"comparison\":true", html);
        Assert.Contains("\"cleaning\":true", html);
        Assert.Contains("\"allowed\":true", html);
        Assert.Contains("\"message\":\"\"", html);
        Assert.Equal(7, System.Text.RegularExpressions.Regex.Matches(html, "\"key\":\"").Count); // 6 个指标 + 功耗参考
        foreach (string key in new[] { "cpu-single", "cpu-multi", "gpu-score", "gpu-fps", "gpu-temperature", "gpu-peak", "gpu-power" })
            Assert.Contains("\"key\":\"" + key + "\"", html);
        // 改善 / 退步标记与对比窗口共用同一套 Compare 的结果一致
        var expected = InspectionComparison.Compare(before, after, cleaning: false);
        const string call = "window.renderInspectionReport(";
        int start = html.IndexOf(call, StringComparison.Ordinal) + call.Length, end = html.LastIndexOf(");</script>", StringComparison.Ordinal);
        using var doc = JsonDocument.Parse(html[start..end]);
        var rows = doc.RootElement.GetProperty("rows").EnumerateArray().ToArray();
        Assert.Equal(expected.Rows.Count, rows.Length);
        for (int i = 0; i < rows.Length; i++)
        {
            Assert.Equal(expected.Rows[i].Key, rows[i].GetProperty("key").GetString());
            Assert.Equal(expected.Rows[i].Improved, rows[i].GetProperty("improved").ValueKind == JsonValueKind.Null ? (bool?)null : rows[i].GetProperty("improved").GetBoolean());
            Assert.Equal(expected.Rows[i].Delta!.Value, rows[i].GetProperty("delta").GetDouble(), 9);
        }
        // 温度升高 = 退步（报告里标红），分数上升 = 改善（标绿）：数据依据来自 Compare
        Assert.False(rows.First(r => r.GetProperty("key").GetString() == "gpu-temperature").GetProperty("improved").GetBoolean());
        Assert.True(rows.First(r => r.GetProperty("key").GetString() == "gpu-score").GetProperty("improved").GetBoolean());
        Assert.True(rows.First(r => r.GetProperty("key").GetString() == "gpu-fps").GetProperty("improved").GetBoolean());
        Assert.Equal(JsonValueKind.Null, doc.RootElement.GetProperty("power").GetProperty("improved").ValueKind); // 功耗不作改善判定
        Assert.Equal(JsonValueKind.Null, doc.RootElement.GetProperty("power").GetProperty("delta").ValueKind);       // 功耗未获取 → 差值也为空，不填 0
        Assert.Contains("\"before\":{", html); Assert.Contains("\"after\":{", html);
        Assert.DoesNotContain(ForbiddenSentence, html);
        Assert.DoesNotContain("http://", html, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void ComparisonHtml_WhenNotComparableInCleaningMode_KeepsFactsWithoutWindowOnlyHints()
    {
        var before = Record("a", 0, 5470, 91, 77, 150); var after = Record("b", 10, 5575, 93, 64, 150); after.DeviceKey = "other";
        string html = InspectionReportHtml.BuildComparison(before, after, cleaning: true);
        Assert.Contains("\"allowed\":false", html);
        Assert.Contains("\\u4E0D\\u80FD\\u4F5C\\u4E3A\\u6E05\\u7070\\u524D\\u540E\\u5BF9\\u6BD4", html); // 不能作为清灰前后对比
        Assert.DoesNotContain("\\u53EF\\u5207\\u6362", html);                                            // 可切换…（只对窗口有意义的操作语不进报告）
        Assert.Contains("\"comparison\":true", html);
        // 不同机型模式：allowed 且保留原有说明的前半句
        string ordinary = InspectionReportHtml.BuildComparison(before, after, cleaning: false);
        Assert.Contains("\"cleaning\":false", ordinary);
        Assert.Contains("\"allowed\":true", ordinary);
        Assert.Contains("\\u5B8C\\u6574\\u663E\\u793A\\u4E24\\u6B21\\u6570\\u636E", ordinary);
    }

    [Fact]
    public void Helpers_EscapeScriptTerminator_TrimMessage_NameFiles()
    {
        Assert.Equal("\\u003C/script>", InspectionReportHtml.SafeJson("</script>")); // 只需转义 <（> 在脚本里无害）
        Assert.Equal("a\\u2028b", InspectionReportHtml.SafeJson("a\u2028b"));
        Assert.Equal("这两次记录的电脑、测试工具版本或参数不一致，不能作为清灰前后对比。", InspectionReportHtml.ReportMessage("这两次记录的电脑、测试工具版本或参数不一致，不能作为清灰前后对比。可切换“不同机型对比”查看原始数值。"));
        Assert.Equal("", InspectionReportHtml.ReportMessage(""));
        var before = Record("a", 0, 1, 1, 1, null); var after = Record("b", 1, 2, 2, 2, null);
        Assert.Equal("清灰前后对比报告_20261203_1900_20261203_1901.html", InspectionReportHtml.ComparisonFileName(before, after, cleaning: true));
        Assert.Equal("验机对比报告_20261203_1900_20261203_1901.html", InspectionReportHtml.ComparisonFileName(before, after, cleaning: false));
    }

    [Fact]
    public void ReportScript_AndExportPage_HaveNoExternalRefs_AndNoForbiddenSentence()
    {
        string script = InspectionReportHtml.ReportScript;
        Assert.Contains("window.buildInspectionComparisonReport", script);
        Assert.Contains("window.buildInspectionReport", script);
        Assert.Contains("window.renderInspectionReport", script);
        Assert.DoesNotContain(ForbiddenSentence, script);
        Assert.DoesNotContain("</script", script, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("http://", script, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("https://", script, StringComparison.OrdinalIgnoreCase);
        string page = File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "Assets", "Benchmark", "generate-report.html"));
        Assert.Contains("document.body.classList.add('inspection')", page);
        Assert.Contains("if(d.inspection){", page);
    }
}
