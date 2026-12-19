using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;

[assembly: AssemblyTitle("验机软件")]
[assembly: AssemblyProduct("验机软件轻量版")]
[assembly: AssemblyVersion("1.1.1.0")]
[assembly: AssemblyFileVersion("1.1.1.0")]

namespace TubaWinUi3.Models
{
    public sealed class CpuBenchmarkResult
    {
        public double SingleCoreIterations { get; set; }
        public double MultiCoreIterations { get; set; }
        public int SingleCoreScore { get; set; }
        public int MultiCoreScore { get; set; }
        public string ToolVersion { get; set; } = "";
        public string RecordDirectory { get; set; } = "";
        public List<CpuInspectionRound> Rounds { get; set; } = new List<CpuInspectionRound>();
        public TimeSpan Duration { get; set; }
    }
    public sealed class GpuBenchmarkResult
    {
        public string GpuName { get; set; } = "";
        public string RecordDirectory { get; set; } = "";
        public string ToolVersion { get; set; } = "";
        public int GpuIndex { get; set; }
        public int RequestedSeconds { get; set; } = 60;
        public double BenchmarkSeconds { get; set; }
        public int Width { get; set; } = 1920;
        public int Height { get; set; } = 1080;
        public string Demo { get; set; } = "furmark-vk";
        public int FurMarkScore { get; set; }
        public int RenderScore { get; set; }
        public double AvgFps { get; set; }
        public double MinFps { get; set; }
        public double MaxFps { get; set; }
        public double? AverageTemperatureC { get; set; }
        public double? MaximumTemperatureC { get; set; }
        public double? AveragePowerW { get; set; }
        public int TemperatureSampleCount { get; set; }
        public int PowerSampleCount { get; set; }
        public string TelemetryWarning { get; set; } = "";
        public List<GpuInspectionSample> Samples { get; set; } = new List<GpuInspectionSample>();
        public TimeSpan Duration { get; set; }
    }
}
namespace TubaWinUi3.Services
{
    internal static class BenchmarkResultValidation
    {
        internal static void RequirePositive(double value, string label)
        {
            if (double.IsNaN(value) || double.IsInfinity(value) || value <= 0) throw new InvalidDataException(label + "没有有效数据。");
        }
        internal static void Gpu(TubaWinUi3.Models.GpuBenchmarkResult gpu)
        {
            RequirePositive(gpu.FurMarkScore, "FurMark 分数");
            RequirePositive(gpu.AvgFps, "FurMark 平均帧率");
        }
    }
}
