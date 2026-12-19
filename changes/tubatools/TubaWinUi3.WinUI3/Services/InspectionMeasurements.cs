using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using TubaWinUi3.Models;

namespace TubaWinUi3.Services;

/// <summary>Pure parsing and statistics for the self-use inspection. No synthetic sensor values.</summary>
internal static class InspectionMeasurements
{
    internal const int CpuRounds = 3;
    internal const int DefaultGpuSeconds = 60;

    internal static CpuInspectionRound ParseCpu(string text, int round)
    {
        var match = Regex.Match(text.Trim(), """^"?([0-9]+(?:\.[0-9]+)?)"?\s*,\s*"?([0-9]+(?:\.[0-9]+)?)"?$""");
        if (!match.Success) throw new InvalidDataException("CPU-Z 未返回完整的单核、多核成绩。");
        double single = double.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture);
        double multi = double.Parse(match.Groups[2].Value, CultureInfo.InvariantCulture);
        BenchmarkResultValidation.RequirePositive(single, "CPU-Z 单核");
        BenchmarkResultValidation.RequirePositive(multi, "CPU-Z 多核");
        if (single > int.MaxValue || multi > int.MaxValue) throw new InvalidDataException("CPU-Z 成绩超出范围。");
        return new() { Round = round, SingleCore = single, MultiCore = multi };
    }

    internal static void ApplyCpuRounds(CpuBenchmarkResult result, IReadOnlyList<CpuInspectionRound> rounds)
    {
        if (rounds.Count != CpuRounds) throw new InvalidDataException("CPU-Z 三轮测试未完整结束，未采用平均成绩。");
        foreach (var round in rounds)
        {
            BenchmarkResultValidation.RequirePositive(round.SingleCore, "CPU-Z 单核");
            BenchmarkResultValidation.RequirePositive(round.MultiCore, "CPU-Z 多核");
        }
        result.Rounds = rounds.ToList();
        result.SingleCoreIterations = rounds.Average(r => r.SingleCore);
        result.MultiCoreIterations = rounds.Average(r => r.MultiCore);
    }

    internal static string NormalizeGpuName(string name) =>
        Regex.Replace(name.Replace("(TM)", "", StringComparison.OrdinalIgnoreCase)
            .Replace("(R)", "", StringComparison.OrdinalIgnoreCase), @"\s+", "").ToUpperInvariant();

    internal static long? ParseBenchmarkStartFrame(string log)
    {
        // FurMark prints a second time=0 when the warm-up ends. Its CSV clock does not reset.
        double previous = -1;
        long? start = null;
        foreach (Match match in Regex.Matches(log, @"frame\s+(\d+)\s*;\s*FPS:[^\r\n]*?time:\s*([\d.]+)\s*sec"))
        {
            double time = double.Parse(match.Groups[2].Value, CultureInfo.InvariantCulture);
            if (previous > 1 && time < previous - 1)
            {
                if (start.HasValue) return null; // More than one benchmark: cannot identify one measurement window.
                start = long.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture);
            }
            previous = time;
        }
        return start;
    }

    internal static void ApplyFurMarkSummary(GpuBenchmarkResult gpu, string log, string? expectedGpu)
    {
        var renderer = Regex.Match(log, @"- renderer\s*:\s*([^\r\n]+)");
        var duration = Regex.Match(log, @"- duration\s*:\s*(\d+)\s*ms");
        var score = Regex.Match(log, @"SCORE\s*:\s*(\d+)");
        var fps = Regex.Match(log, @"FPS \(min/avg/max\)\s*:\s*([\d.]+)\s*/\s*([\d.]+)\s*/\s*([\d.]+)");
        if (!renderer.Success || !duration.Success || !score.Success || !fps.Success)
            throw new InvalidDataException("FurMark 未返回完整的设备、时长、分数和帧率，未采用本次结果。");
        gpu.GpuName = renderer.Groups[1].Value.Trim();
        if (!string.IsNullOrWhiteSpace(expectedGpu) && !expectedGpu.StartsWith("GPU ", StringComparison.OrdinalIgnoreCase)
            && NormalizeGpuName(expectedGpu) != NormalizeGpuName(gpu.GpuName))
            throw new InvalidDataException("FurMark 实际使用的显卡与选择不一致，未采用本次结果。");
        gpu.BenchmarkSeconds = double.Parse(duration.Groups[1].Value, CultureInfo.InvariantCulture) / 1000;
        if (gpu.BenchmarkSeconds < gpu.RequestedSeconds || gpu.BenchmarkSeconds > gpu.RequestedSeconds + 3)
            throw new InvalidDataException("FurMark 实际计分时长与设置不一致，未采用本次结果。");
        gpu.FurMarkScore = int.Parse(score.Groups[1].Value, CultureInfo.InvariantCulture);
        gpu.MinFps = double.Parse(fps.Groups[1].Value, CultureInfo.InvariantCulture);
        gpu.AvgFps = double.Parse(fps.Groups[2].Value, CultureInfo.InvariantCulture);
        gpu.MaxFps = double.Parse(fps.Groups[3].Value, CultureInfo.InvariantCulture);
        BenchmarkResultValidation.Gpu(gpu);
    }

    internal static void ApplyGpuCsv(GpuBenchmarkResult gpu, string csv, long? startFrame)
    {
        gpu.AverageTemperatureC = gpu.MaximumTemperatureC = gpu.AveragePowerW = null;
        gpu.TemperatureSampleCount = gpu.PowerSampleCount = 0;
        gpu.Samples = [];
        gpu.TelemetryWarning = "";
        if (!startFrame.HasValue) { gpu.TelemetryWarning = "未找到正式计分起点，温度和功耗未采用。"; return; }
        using var reader = new StringReader(csv);
        string? header = reader.ReadLine();
        if (header == null) { gpu.TelemetryWarning = "未生成传感器日志。"; return; }
        var columns = CsvFields(header).Select(s => s.Trim().TrimStart('\uFEFF')).ToList();
        int nameColumn = columns.IndexOf("gpu_name"), frameColumn = columns.IndexOf("frame"), timeColumn = columns.IndexOf("time");
        int tempColumn = columns.IndexOf("gpu_temp"), powerColumn = columns.IndexOf("gpu_power");
        if (nameColumn < 0 || frameColumn < 0 || timeColumn < 0)
        { gpu.TelemetryWarning = "传感器日志格式不支持，未采用温度和功耗。"; return; }
        string selected = NormalizeGpuName(gpu.GpuName);
        var times = new HashSet<double>();
        double previousTime = -1;
        string? line;
        while ((line = reader.ReadLine()) != null)
        {
            if (string.IsNullOrWhiteSpace(line)) continue;
            var values = CsvFields(line);
            if (values.Count <= Math.Max(nameColumn, Math.Max(frameColumn, timeColumn))) continue;
            if (NormalizeGpuName(values[nameColumn]) != selected) continue;
            if (!long.TryParse(values[frameColumn], out long frame) || frame < startFrame.Value) continue;
            if (!double.TryParse(values[timeColumn], NumberStyles.Float, CultureInfo.InvariantCulture, out double time)
                || !double.IsFinite(time) || time <= 0) continue;
            if (!times.Add(time) || time < previousTime)
            { gpu.Samples.Clear(); gpu.TelemetryWarning = "传感器日志有同名多显卡或重复/倒序采样，无法可靠区分，未采用温度和功耗。"; return; }
            previousTime = time;
            gpu.Samples.Add(new() { Frame = frame, Seconds = time,
                TemperatureC = Sensor(values, tempColumn, 150), PowerW = Sensor(values, powerColumn, 1200) });
        }
        int minimum = Math.Max(2, (int)Math.Floor(gpu.RequestedSeconds * 0.8));
        if (gpu.Samples.Count < minimum || gpu.Samples[^1].Seconds - gpu.Samples[0].Seconds < gpu.RequestedSeconds * 0.75)
        { gpu.TelemetryWarning = "正式测试期间采样不足，温度和功耗未采用；原始日志已保留。"; return; }
        var temperatures = gpu.Samples.Where(s => s.TemperatureC.HasValue).Select(s => s.TemperatureC!.Value).ToArray();
        var powers = gpu.Samples.Where(s => s.PowerW.HasValue).Select(s => s.PowerW!.Value).ToArray();
        gpu.TemperatureSampleCount = temperatures.Length;
        gpu.PowerSampleCount = powers.Length;
        if (temperatures.Length >= minimum)
        { gpu.AverageTemperatureC = temperatures.Average(); gpu.MaximumTemperatureC = temperatures.Max(); }
        if (powers.Length >= minimum) gpu.AveragePowerW = powers.Average();
        var missing = new List<string>();
        if (!gpu.AverageTemperatureC.HasValue) missing.Add("温度");
        if (!gpu.AveragePowerW.HasValue) missing.Add("功耗");
        if (missing.Count > 0) gpu.TelemetryWarning = string.Join("、", missing) + "未获取或采样不足，未填入0。";
    }

    private static double? Sensor(List<string> fields, int column, double max)
        => column >= 0 && column < fields.Count
           && double.TryParse(fields[column], NumberStyles.Float, CultureInfo.InvariantCulture, out double value)
           && double.IsFinite(value) && value > 0 && value <= max ? value : null;

    internal static List<string> CsvFields(string line)
    {
        var fields = new List<string>(); var field = new StringBuilder(); bool quoted = false;
        for (int i = 0; i < line.Length; i++)
        {
            char ch = line[i];
            if (ch == '"')
            {
                if (quoted && i + 1 < line.Length && line[i + 1] == '"') { field.Append('"'); i++; }
                else quoted = !quoted;
            }
            else if (ch == ',' && !quoted) { fields.Add(field.ToString().Trim()); field.Clear(); }
            else field.Append(ch);
        }
        fields.Add(field.ToString().Trim()); return fields;
    }

    internal static bool CanCompare(PerformanceBenchmarkResult a, PerformanceBenchmarkResult b)
        => !string.IsNullOrEmpty(a.DeviceKey) && a.DeviceKey == b.DeviceKey
           && a.CpuName == b.CpuName && NormalizeGpuName(a.Gpu.GpuName) == NormalizeGpuName(b.Gpu.GpuName)
           && a.CompletedStages.Contains(0) && b.CompletedStages.Contains(0)
           && a.CompletedStages.Contains(4) && b.CompletedStages.Contains(4)
           && a.Cpu.Rounds.Count == CpuRounds && b.Cpu.Rounds.Count == CpuRounds
           && a.Cpu.ToolVersion == b.Cpu.ToolVersion && a.Gpu.ToolVersion == b.Gpu.ToolVersion
           && a.Gpu.RequestedSeconds == b.Gpu.RequestedSeconds && a.Gpu.Width == b.Gpu.Width
           && a.Gpu.Height == b.Gpu.Height && a.Gpu.Demo == b.Gpu.Demo;

    internal static string Metric(double? value, string unit) => value.HasValue ? $"{value.Value:F1} {unit}" : "未获取";
}
