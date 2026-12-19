using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;
using System.Web.Script.Serialization;
using TubaWinUi3.Services;

namespace InspectionLite;

internal static class RecordStore
{
    internal static LiteRecord ReadOne(string file)
    {
        if (new FileInfo(file).Length > 8000000) throw new InvalidDataException("记录文件过大，无法读取。");
        var json = new JavaScriptSerializer { MaxJsonLength = 8000000 };
        var data = json.Deserialize<Dictionary<string, object>>(File.ReadAllText(file));
        foreach (string key in new[] { "RecordId", "DeviceKey", "RunStatus", "StorageStage", "TestTime", "Cpu", "Gpu", "CpuName", "GpuName", "CompletedStages" })
            if (data == null || !data.ContainsKey(key) || data[key] == null) throw new InvalidDataException("记录缺少必要字段：" + key);
        string time = Convert.ToString(data["TestTime"], CultureInfo.InvariantCulture);
        if (!DateTime.TryParse(time, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out var testTime)) throw new InvalidDataException("测试时间无效。");
        data.Remove("TestTime");
        TimeSpan duration = TimeSpan.Zero;
        if (data.ContainsKey("TotalDuration")) TimeSpan.TryParse(Convert.ToString(data["TotalDuration"]), CultureInfo.InvariantCulture, out duration);
        data.Remove("TotalDuration");
        foreach (string key in new[] { "Cpu", "Gpu" })
        {
            if (!(data[key] is Dictionary<string, object> part)) throw new InvalidDataException("记录中的测试结果无效。");
            string[] fields = key == "Cpu" ? new[] { "SingleCoreIterations", "MultiCoreIterations", "ToolVersion", "Rounds" }
                : new[] { "GpuName", "ToolVersion", "RequestedSeconds", "BenchmarkSeconds", "Width", "Height", "Demo", "AvgFps" };
            foreach (string field in fields) if (!part.ContainsKey(field) || part[field] == null) throw new InvalidDataException("记录缺少测试参数：" + key + "." + field);
            part.Remove("Duration");
        }
        var record = json.ConvertToType<LiteRecord>(data);
        record.TestTime = testTime; record.TotalDuration = duration;
        record.RecordDirectory = Path.GetDirectoryName(Path.GetFullPath(file));
        record.Cpu.RecordDirectory = Path.Combine(record.RecordDirectory, "CPU-Z");
        record.Gpu.RecordDirectory = Path.Combine(record.RecordDirectory, "GPU");
        string reason = Comparison.Validate(record);
        if (reason != null) throw new InvalidDataException(reason);
        return record;
    }
    internal static List<LiteRecord> ReadFolder(string folder, List<string> warnings)
    {
        var records = new List<LiteRecord>();
        if (!Directory.Exists(folder)) return records;
        var candidates = new List<string> { Path.Combine(folder, "result.json") };
        foreach (string dir in Directory.EnumerateDirectories(folder).Take(1001))
        {
            if (Path.GetFileName(dir).StartsWith(".") || (File.GetAttributes(dir) & FileAttributes.ReparsePoint) != 0) continue;
            if (candidates.Count >= 1001) { warnings.Add("记录超过1000份，请选择具体记录文件夹。"); break; }
            candidates.Add(Path.Combine(dir, "result.json"));
        }
        foreach (string file in candidates.Where(File.Exists))
        {
            try { records.Add(ReadOne(file)); }
            catch (Exception ex) when (ex is InvalidDataException || ex is IOException || ex is UnauthorizedAccessException || ex is ArgumentException || ex is InvalidOperationException || ex is FormatException || ex is OverflowException)
            { warnings.Add(Path.GetFileName(Path.GetDirectoryName(file)) + "：" + ex.Message); }
        }
        return records;
    }
    internal static List<LiteRecord> Available(LiteRecord current, List<string> warnings)
    {
        var records = new List<LiteRecord>();
        foreach (string folder in new[] { Path.Combine(Engine.BaseDir, "数据"), Path.Combine(Path.GetPathRoot(Engine.BaseDir), "数据"), Engine.DefaultDestination() }.Distinct(StringComparer.OrdinalIgnoreCase))
        {
            try { records.AddRange(ReadFolder(folder, warnings)); }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException) { warnings.Add(ex.Message); }
        }
        if (current != null) records.Add(current);
        return Distinct(records);
    }
    internal static List<LiteRecord> Distinct(IEnumerable<LiteRecord> records)
        => records.GroupBy(r => r.RecordId, StringComparer.Ordinal).Select(g => g.Last()).OrderBy(r => r.TestTime).ToList();
}

internal sealed class Difference
{
    internal string Key, Label, Unit;
    internal double? Before, After, Delta, Percent;
    internal bool? Improved;
    internal string Change => !Delta.HasValue ? "未获取完整数据"
        : Unit == "℃" ? Delta < 0 ? "降低 " + Math.Abs(Delta.Value).ToString("F1") + " ℃" : Delta > 0 ? "升高 " + Delta.Value.ToString("F1") + " ℃" : "无变化"
        : Delta.Value.ToString("+0.0;-0.0;0.0", CultureInfo.CurrentCulture) + " " + Unit
          + (Percent.HasValue ? "（" + Percent.Value.ToString("+0.00;-0.00;0.00", CultureInfo.CurrentCulture) + "%）" : "");
}
internal sealed class ComparisonResult
{
    internal bool Allowed;
    internal string Message = "";
    internal List<Difference> Rows = new List<Difference>();
    internal Difference Power;
}
internal static class Comparison
{
    internal static bool Finite(double value) => !double.IsNaN(value) && !double.IsInfinity(value);
    private static double? Positive(double? value) => value.HasValue && Finite(value.Value) && value > 0 ? value : null;
    internal static string Validate(LiteRecord r)
    {
        if (r == null || r.Cpu == null || r.Gpu == null || string.IsNullOrWhiteSpace(r.RecordId) || r.TestTime == default) return "记录缺少设备或测试信息。";
        if (r.RunStatus != "Completed" || r.StorageStage != "Complete" || r.CompletedStages == null || !r.CompletedStages.Contains(0) || !r.CompletedStages.Contains(4)
            || r.FailedStages == null || r.FailedStages.Count != 0) return "这份记录未完整完成 CPU 和 GPU 验机。";
        if (r.Cpu.Rounds == null || r.Cpu.Rounds.Count != InspectionMeasurements.CpuRounds
            || r.Cpu.Rounds.Any(x => x == null || !Positive(x.SingleCore).HasValue || !Positive(x.MultiCore).HasValue)
            || r.Cpu.Rounds.Select(x => x.Round).OrderBy(x => x).Where((x, i) => x != i + 1).Any()) return "CPU-Z 记录缺少完整的三轮成绩。";
        if (!Positive(r.Cpu.SingleCoreIterations).HasValue || !Positive(r.Cpu.MultiCoreIterations).HasValue || !Positive(r.Gpu.AvgFps).HasValue) return "记录没有有效的 CPU / GPU 成绩。";
        if (Math.Abs(r.Cpu.Rounds.Average(x => x.SingleCore) - r.Cpu.SingleCoreIterations) > 0.00001
            || Math.Abs(r.Cpu.Rounds.Average(x => x.MultiCore) - r.Cpu.MultiCoreIterations) > 0.00001) return "CPU-Z 均分与三轮记录不一致。";
        if (string.IsNullOrWhiteSpace(r.CpuName) || string.IsNullOrWhiteSpace(r.Gpu.GpuName)
            || string.IsNullOrWhiteSpace(r.GpuName) || InspectionMeasurements.NormalizeGpuName(r.GpuName) != InspectionMeasurements.NormalizeGpuName(r.Gpu.GpuName)) return "记录中的显卡身份信息不一致。";
        if (string.IsNullOrWhiteSpace(r.Cpu.ToolVersion) || string.IsNullOrWhiteSpace(r.Gpu.ToolVersion) || string.IsNullOrWhiteSpace(r.Gpu.Demo)
            || r.Gpu.Width <= 0 || r.Gpu.Height <= 0 || r.Gpu.RequestedSeconds <= 0 || !Finite(r.Gpu.BenchmarkSeconds)
            || Math.Abs(r.Gpu.BenchmarkSeconds - r.Gpu.RequestedSeconds) > Math.Max(2, r.Gpu.RequestedSeconds * 0.05)) return "记录缺少有效的工具版本、测试参数或完整测试时长。";
        return null;
    }
    internal static bool CanCompare(LiteRecord a, LiteRecord b)
        => !string.IsNullOrWhiteSpace(a.DeviceKey) && a.DeviceKey == b.DeviceKey && a.CpuName == b.CpuName
           && InspectionMeasurements.NormalizeGpuName(a.Gpu.GpuName) == InspectionMeasurements.NormalizeGpuName(b.Gpu.GpuName)
           && a.Cpu.ToolVersion == b.Cpu.ToolVersion && a.Gpu.ToolVersion == b.Gpu.ToolVersion
           && a.Gpu.RequestedSeconds == b.Gpu.RequestedSeconds && a.Gpu.Width == b.Gpu.Width
           && a.Gpu.Height == b.Gpu.Height && a.Gpu.Demo == b.Gpu.Demo;
    private static Difference Row(string key, string label, string unit, double? a, double? b, bool? higher)
    {
        a = Positive(a); b = Positive(b);
        double? delta = a.HasValue && b.HasValue ? b - a : null;
        return new Difference { Key = key, Label = label, Unit = unit, Before = a, After = b, Delta = delta,
            Percent = delta.HasValue && higher == true ? delta / a * 100 : null,
            Improved = delta.HasValue && higher.HasValue ? (bool?)(higher.Value ? delta > 0 : delta < 0) : null };
    }
    internal static ComparisonResult Compare(LiteRecord before, LiteRecord after, bool cleaning)
    {
        var result = new ComparisonResult();
        string invalid = Validate(before) ?? Validate(after);
        if (invalid != null) { result.Message = invalid; return result; }
        if (before.RecordId == after.RecordId) { result.Message = "请选择两次不同的验机记录。"; return result; }
        if (cleaning && !CanCompare(before, after)) { result.Message = "电脑、测试工具版本或参数不一致，不能作为清灰前后对比。可用“不同机型对比”查看数值。"; return result; }
        if (cleaning && after.TestTime <= before.TestTime) { result.Message = "请把较早的记录选为清灰前，较晚的记录选为清灰后。"; return result; }
        var rows = new List<Difference> {
            Row("cpu-single", "CPU-Z 单核均分", "分", before.Cpu.SingleCoreIterations, after.Cpu.SingleCoreIterations, true),
            Row("cpu-multi", "CPU-Z 多核均分", "分", before.Cpu.MultiCoreIterations, after.Cpu.MultiCoreIterations, true),
            Row("gpu-fps", "GPU 平均帧率", "FPS", before.Gpu.AvgFps, after.Gpu.AvgFps, true),
            Row("gpu-temperature", "GPU 平均温度", "℃", before.Gpu.AverageTemperatureC, after.Gpu.AverageTemperatureC, false)
        };
        result.Power = Row("gpu-power", "GPU 平均功耗（参考）", "W", before.Gpu.AveragePowerW, after.Gpu.AveragePowerW, null);
        result.Rows = cleaning ? rows.Where(r => r.Improved == true && (r.Key != "cpu-single" || r.Delta > r.Before * 0.03 + 0.000000001)).ToList() : rows;
        result.Allowed = true;
        result.Message = cleaning ? "请确认两次验机的电源、性能模式及环境一致。功耗仅供参考。" : "不同硬件、测试参数及环境都会影响结果，请结合设备信息查看。";
        return result;
    }
    internal static string Html(LiteRecord before, LiteRecord after, bool cleaning)
    {
        var result = Compare(before, after, cleaning);
        if (!result.Allowed) throw new InvalidDataException(result.Message);
        string H(string value) => WebUtility.HtmlEncode(value ?? "");
        string Info(LiteRecord r) => H(r.CpuName) + "<br>" + H(r.GpuName) + "<br>" + r.TestTime.ToString("yyyy-MM-dd HH:mm:ss")
            + "<br>CPU-Z " + H(r.Cpu.ToolVersion) + " · FurMark " + H(r.Gpu.ToolVersion) + "<br>"
            + H(r.Gpu.Demo) + " · " + r.Gpu.Width + " × " + r.Gpu.Height + " · " + r.Gpu.RequestedSeconds + " 秒";
        var rows = new StringBuilder();
        void Add(Difference r)
        {
            string changeStyle = r.Improved == true ? "up" : r.Improved == false && r.Delta != 0 ? "down" : "neutral";
            rows.Append("<tr><th scope='row'>").Append(H(r.Label)).Append("</th><td>").Append(H(InspectionMeasurements.Metric(r.Before, r.Unit)))
                .Append("</td><td>").Append(H(InspectionMeasurements.Metric(r.After, r.Unit))).Append("</td><td class='")
                .Append(changeStyle).Append("'>").Append(H(r.Change)).Append("</td></tr>");
        }
        foreach (var r in result.Rows) Add(r);
        if (result.Rows.Count == 0) rows.Append("<tr><td colspan='4'>这两次记录暂无可列出的变化。</td></tr>");
        Add(result.Power);
        string title = cleaning ? "清灰前后对比" : "不同机型对比";
        return "<!doctype html><html lang='zh-CN'><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'><title>" + title
            + "</title><style>body{font:15px/1.6 system-ui,'Microsoft YaHei',sans-serif;color:#142b3e;background:#edf3f8;margin:0;padding:24px}main{max-width:960px;margin:auto}header{background:#1d3650;color:#fff;border-radius:14px;padding:20px 24px}h1{font-size:29px;margin:0}section{background:white;border:1px solid #d3e0e9;border-radius:10px;padding:16px;margin:12px 0;overflow-wrap:anywhere}.devices{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}.devices section{border-top:3px solid #2367c5}.devices section+section{border-top-color:#097d76}.table{overflow:auto;border:1px solid #d3e0e9;border-radius:10px}table{width:100%;border-collapse:collapse;background:white;font-variant-numeric:tabular-nums}th,td{padding:12px 10px;text-align:left;border-bottom:1px solid #dae5ee}thead{background:#1d3650;color:white}tbody tr:nth-child(even){background:#f3f8fc}td{font-size:17px;font-weight:700}.up{color:#0d7444}.down{color:#a23633}.neutral,small{color:#48617d}button{font:inherit;background:#2367c5;color:white;border:0;border-radius:8px;padding:8px 14px}@media(max-width:620px){body{padding:12px}.devices{grid-template-columns:1fr;gap:0}th,td{padding:10px 5px;font-size:13px}}@media print{body,header,thead{background:white;color:black}button{display:none}tr,section{break-inside:avoid}}</style></head><body><main><header><h1>" + title + "</h1></header><div class='devices'><section><b>"
            + (cleaning ? "清灰前" : "记录 A") + "</b><br>" + Info(before) + "</section><section><b>" + (cleaning ? "清灰后" : "记录 B") + "</b><br>" + Info(after)
            + "</section></div><div class='table'><table><thead><tr><th>项目</th><th>" + (cleaning ? "清灰前" : "记录 A") + "</th><th>" + (cleaning ? "清灰后" : "记录 B") + "</th><th>实测变化</th></tr></thead><tbody>" + rows
            + "</tbody></table></div><section><small>" + H(result.Message) + "<br>CPU-Z 单核 / 多核均为三轮平均；GPU 为正式测试时段的平均值。原始记录另行保留。</small></section><button onclick='window.print()'>打印 / 保存 PDF</button></main></body></html>";
    }
    internal static void Export(string file, LiteRecord before, LiteRecord after, bool cleaning)
    {
        string html = Html(before, after, cleaning);
        File.WriteAllText(ReportPath(file, before, after), html, new UTF8Encoding(false));
    }
    internal static string ReportPath(string file, LiteRecord before, LiteRecord after)
    {
        // A selected output must never overwrite a raw archive, even through a manual filename.
        string full = Path.GetFullPath(file);
        foreach (var r in new[] { before, after })
        {
            string dir = Path.GetFullPath(r.RecordDirectory).TrimEnd('\\') + "\\";
            if (full.StartsWith(dir, StringComparison.OrdinalIgnoreCase)) throw new IOException("请将对比报告保存在原始验机记录文件夹以外。");
        }
        return full;
    }
}
