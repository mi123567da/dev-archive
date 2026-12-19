using System.Text.Json;
using System.Globalization;
using TubaWinUi3.Models;
using TubaWinUi3.Services;

namespace TubaWinUi3.Tests;

public class InspectionMeasurementsTests
{
    private const string Header = "gpu_name, frame, time, dt, fps, gpu_temp, gpu_hotspot, vram_temp, gpu_usage, vram_usage, gpu_core_clock, vram_clock, gpu_power\n";
    private static string Csv(int count = 60, double temperature = 70, double power = 120, bool otherGpu = false)
        => Header + string.Concat(Enumerable.Range(1, count).Select(i =>
            $"Test GPU, {1000 + i}, {i}.000, 0.01, 100, {temperature.ToString(CultureInfo.InvariantCulture)}, -1, -1, 99, 1, 2000, 10000, {power.ToString(CultureInfo.InvariantCulture)}\n"
            + (otherGpu ? $"Other GPU, {1000 + i}, {i}.000, 0.01, 100, 99, -1, -1, 0, 0, 500, 0, 25\n" : "")));

    [Fact]
    public void CpuThreeRounds_PreserveDecimalsAndAverageOnlyRealScores()
    {
        var rounds = Enumerable.Range(1, 3).Select(i => InspectionMeasurements.ParseCpu($"1000.{i},20000.{i}", i)).ToArray();
        var result = new CpuBenchmarkResult();
        InspectionMeasurements.ApplyCpuRounds(result, rounds);
        Assert.Equal(1000.2, result.SingleCoreIterations, 6);
        Assert.Equal(20000.2, result.MultiCoreIterations, 6);
        Assert.Equal(1000.1, result.Rounds[0].SingleCore);
        Assert.Throws<System.IO.InvalidDataException>(() => InspectionMeasurements.ApplyCpuRounds(result, rounds[..2]));
    }

    [Theory]
    [InlineData("error 123,456")]
    [InlineData("0,5000")]
    [InlineData("NaN,5000")]
    [InlineData("1000")]
    public void CpuMalformedOutput_IsRejected(string csv)
        => Assert.Throws<System.IO.InvalidDataException>(() => InspectionMeasurements.ParseCpu(csv, 1));

    [Fact]
    public void GpuTelemetry_UsesSelectedGpuAndExcludesWarmupByFrame()
    {
        var gpu = new GpuBenchmarkResult { GpuName = "Test GPU" };
        string warmup = "Test GPU, 100, 0.0, 0, 0, 20, -1, -1, 0, 0, 0, 0, 5\n";
        InspectionMeasurements.ApplyGpuCsv(gpu, Header + warmup + Csv(otherGpu: true)[Header.Length..], 1000);
        Assert.Equal(70, gpu.AverageTemperatureC);
        Assert.Equal(120, gpu.AveragePowerW);
        Assert.Equal(60, gpu.Samples.Count);
        Assert.Equal(60, gpu.TemperatureSampleCount);
        Assert.Equal("", gpu.TelemetryWarning);
    }

    [Fact]
    public void GpuMissingSensors_RemainNullAndNeverBecomeZero()
    {
        var gpu = new GpuBenchmarkResult { GpuName = "Test GPU" };
        InspectionMeasurements.ApplyGpuCsv(gpu, Csv(temperature: -1, power: -1), 1000);
        Assert.Null(gpu.AverageTemperatureC);
        Assert.Null(gpu.MaximumTemperatureC);
        Assert.Null(gpu.AveragePowerW);
        Assert.Contains("未获取", gpu.TelemetryWarning);
    }

    [Fact]
    public void GpuPartialCapture_IsNotPresentedAsAFullRun()
    {
        var gpu = new GpuBenchmarkResult { GpuName = "Test GPU" };
        InspectionMeasurements.ApplyGpuCsv(gpu, Csv(10), 1000);
        Assert.Null(gpu.AverageTemperatureC);
        Assert.Null(gpu.AveragePowerW);
        Assert.Contains("不足", gpu.TelemetryWarning);
    }

    [Fact]
    public void GpuDuplicateNames_CannotMixTwoPhysicalCards()
    {
        var gpu = new GpuBenchmarkResult { GpuName = "Test GPU" };
        InspectionMeasurements.ApplyGpuCsv(gpu, Csv(otherGpu: true).Replace("Other GPU", "Test GPU"), 1000);
        Assert.Null(gpu.AverageTemperatureC);
        Assert.Contains("同名", gpu.TelemetryWarning);
    }

    [Fact]
    public void GpuWithoutFormalStart_DoesNotAverageWarmup()
    {
        var gpu = new GpuBenchmarkResult { GpuName = "Test GPU" };
        InspectionMeasurements.ApplyGpuCsv(gpu, Csv(), null);
        Assert.Null(gpu.AverageTemperatureC);
        Assert.Contains("起点", gpu.TelemetryWarning);
    }

    [Fact]
    public void FurMarkClockReset_IdentifiesFormalStart()
    {
        string log = "frame 1 ; FPS: 0 ; dt: 0.1 ms ; time: 0.0 sec\nframe 678 ; FPS: 168 ; dt: 6.1 ms ; time: 4.0 sec\nframe 845 ; FPS: 167 ; dt: 6.4 ms ; time: 0.0 sec\nframe 1014 ; FPS: 169 ; dt: 6.0 ms ; time: 1.0 sec";
        Assert.Equal(845, InspectionMeasurements.ParseBenchmarkStartFrame(log));
        Assert.Null(InspectionMeasurements.ParseBenchmarkStartFrame(""));
    }

    [Fact]
    public void FurMarkSummary_RequiresActualDeviceAndCompletedDuration()
    {
        string log = "- renderer : Test GPU\n- SCORE : 6000\n- duration : 60005 ms\n- FPS (min/avg/max) : 90 / 100 / 110";
        var gpu = new GpuBenchmarkResult();
        InspectionMeasurements.ApplyFurMarkSummary(gpu, log, "Test GPU");
        Assert.Equal(100, gpu.AvgFps);
        Assert.Equal("Test GPU", gpu.GpuName);
        Assert.Throws<System.IO.InvalidDataException>(() => InspectionMeasurements.ApplyFurMarkSummary(new(), log, "Other GPU"));
        Assert.Throws<System.IO.InvalidDataException>(() => InspectionMeasurements.ApplyFurMarkSummary(new(), log.Replace("60005", "10000"), "Test GPU"));
    }

    [Fact]
    public void Comparison_RejectsDifferentDevicesAndSettings()
    {
        static PerformanceBenchmarkResult Run(string device, int seconds) => new()
        {
            DeviceKey = device, CpuName = "CPU", CompletedStages = [0, 4],
            Cpu = new() { Rounds = [new(), new(), new()], ToolVersion = "1" },
            Gpu = new() { GpuName = "GPU", RequestedSeconds = seconds, ToolVersion = "2" }
        };
        Assert.True(InspectionMeasurements.CanCompare(Run("A", 60), Run("A", 60)));
        Assert.False(InspectionMeasurements.CanCompare(Run("A", 60), Run("B", 60)));
        Assert.False(InspectionMeasurements.CanCompare(Run("A", 60), Run("A", 300)));
        Assert.False(InspectionMeasurements.CanCompare(Run("", 60), Run("", 60)));
    }

    [Fact]
    public void GpuResult_HasNullableTemperatureAndPower()
    {
        Assert.Equal(typeof(double?), typeof(GpuBenchmarkResult).GetProperty("AverageTemperatureC")?.PropertyType);
        Assert.Equal(typeof(double?), typeof(GpuBenchmarkResult).GetProperty("AveragePowerW")?.PropertyType);
    }

    [Fact]
    public void Export_PreservesMissingSensorValuesInsteadOfInventingZero()
    {
        using var json = JsonDocument.Parse(PerformanceBenchmarkService.BuildReportJson(new PerformanceBenchmarkResult()));
        var gpu = json.RootElement.GetProperty("gpu");
        Assert.True(gpu.TryGetProperty("averageTemperatureC", out var temperature));
        Assert.Equal(JsonValueKind.Null, temperature.ValueKind);
        Assert.True(gpu.TryGetProperty("averagePowerW", out var power));
        Assert.Equal(JsonValueKind.Null, power.ValueKind);
    }
}
