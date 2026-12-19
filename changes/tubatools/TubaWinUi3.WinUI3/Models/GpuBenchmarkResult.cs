using System;

namespace TubaWinUi3.Models;

public sealed class GpuBenchmarkResult
{
    public double? AverageTemperatureC { get; set; }
    public double? MaximumTemperatureC { get; set; }
    public double? AveragePowerW { get; set; }
    public int TemperatureSampleCount { get; set; }
    public int PowerSampleCount { get; set; }
    public int RequestedSeconds { get; set; } = 60;
    public double BenchmarkSeconds { get; set; }
    public int Width { get; set; } = 1920;
    public int Height { get; set; } = 1080;
    public string Demo { get; set; } = "furmark-vk";
    public string ToolVersion { get; set; } = "";
    public string TelemetryWarning { get; set; } = "未采集温度、功耗";
    public string RecordDirectory { get; set; } = "";
    public List<GpuInspectionSample> Samples { get; set; } = [];

    public string GpuName { get; set; } = "";

    public int GpuIndex { get; set; }

    public int FurMarkScore { get; set; }

    public double AvgFps { get; set; }

    public double MinFps { get; set; }

    public double MaxFps { get; set; }

    public double RenderFps { get; set; }

    public int RenderScore { get; set; }

    public int TotalScore { get; set; }

    public string Grade { get; set; } = "";

    public TimeSpan Duration { get; set; }
}
