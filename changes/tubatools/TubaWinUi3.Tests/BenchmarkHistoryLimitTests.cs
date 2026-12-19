using System.Text.Json;
using TubaWinUi3.Models;
using TubaWinUi3.Services;

namespace TubaWinUi3.Tests;

/// <summary>验机历史（BenchmarkHistory.json）上限从 20 放开到 200：保存只在上限以外裁剪，加载从不截断，失败写 app 日志。</summary>
public sealed class BenchmarkHistoryLimitTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "history-limit-" + Guid.NewGuid().ToString("N"));
    private readonly string? _previousOverride = ConfigManager.DataDirectoryOverride;

    public BenchmarkHistoryLimitTests()
    {
        Directory.CreateDirectory(_root);
        ConfigManager.DataDirectoryOverride = _root;
    }

    public void Dispose()
    {
        ConfigManager.DataDirectoryOverride = _previousOverride;
        if (Directory.Exists(_root)) Directory.Delete(_root, true);
    }

    private static PerformanceBenchmarkResult Record(int index) => new()
    {
        RecordId = "20261201_1200" + index.ToString("00") + "_" + Guid.NewGuid().ToString("N")[..8],
        RecordDirectory = Path.Combine(Path.GetTempPath(), "history-limit-record-" + index),
        TestTime = new DateTime(2026, 12, 1, 12, 0, 0).AddMinutes(index), DeviceKey = "same-device", StorageStage = InspectionStorage.Complete,
        Cpu = new CpuBenchmarkResult { SingleCoreIterations = 100 + index, MultiCoreIterations = 1000 + index },
        Gpu = new GpuBenchmarkResult { AvgFps = 60, FurMarkScore = 5000 + index }
    };

    [Fact]
    public void HistoryLimit_Is200_NotTheOld20()
    {
        Assert.Equal(200, PerformanceBenchmarkService.HistoryLimit);
        Assert.Equal(Path.Combine(_root, "BenchmarkHistory.json"), PerformanceBenchmarkService.HistoryPath);
    }

    [Fact]
    public void SaveHistory_Keeps200Records_InsteadOfTruncatingTo20()
    {
        var records = Enumerable.Range(0, 60).Select(Record).ToList();
        foreach (var record in records) PerformanceBenchmarkService.SaveHistory(record);
        var loaded = PerformanceBenchmarkService.LoadHistory();
        Assert.Equal(60, loaded.Count);
        Assert.Equal(records.Select(r => r.RecordId), loaded.Select(r => r.RecordId));
    }

    [Fact]
    public void SaveHistory_DoesNotTruncateAtOrBelow200_AndDropsOnlyOldestBeyond200()
    {
        var records = Enumerable.Range(0, 205).Select(Record).ToList();
        foreach (var record in records) PerformanceBenchmarkService.SaveHistory(record);
        var loaded = PerformanceBenchmarkService.LoadHistory();
        Assert.Equal(200, loaded.Count);
        Assert.Equal(records[5].RecordId, loaded[0].RecordId);      // 最早 5 条被裁掉
        Assert.Equal(records[^1].RecordId, loaded[^1].RecordId);
        Assert.Equal(records.Skip(5).Select(r => r.RecordId), loaded.Select(r => r.RecordId));
        Assert.Equal(records[^1].Cpu.SingleCoreIterations, loaded[^1].Cpu.SingleCoreIterations);
    }

    [Fact]
    public void SaveHistory_Exactly200_StaysUntouched()
    {
        var records = Enumerable.Range(0, 200).Select(Record).ToList();
        foreach (var record in records) PerformanceBenchmarkService.SaveHistory(record);
        Assert.Equal(records.Select(r => r.RecordId), PerformanceBenchmarkService.LoadHistory().Select(r => r.RecordId));
        PerformanceBenchmarkService.SaveHistory(Record(999));
        Assert.Equal(200, PerformanceBenchmarkService.LoadHistory().Count); // 第 201 条进来才裁掉最旧一条
        Assert.Equal(records[1].RecordId, PerformanceBenchmarkService.LoadHistory()[0].RecordId);
    }

    [Fact]
    public void LoadHistory_ReturnsWholeFile_NeverTruncates()
    {
        // 文件里已有 200 条时加载不截断、顺序不变（旧实现的 20 条上限只在保存处，这里加回归保护）
        var records = Enumerable.Range(0, 200).Select(Record).ToList();
        File.WriteAllText(PerformanceBenchmarkService.HistoryPath, JsonSerializer.Serialize(records));
        var loaded = PerformanceBenchmarkService.LoadHistory();
        Assert.Equal(200, loaded.Count);
        Assert.Equal(records.Select(r => r.TestTime), loaded.Select(r => r.TestTime));
        Assert.Equal(records[0].Gpu.FurMarkScore, loaded[0].Gpu.FurMarkScore);
    }

    [Fact]
    public void SaveHistory_FailureIsLoggedToAppLogAndDoesNotThrow()
    {
        // 让目标路径无法写入：在数据目录里放一个同名“目录”，File.WriteAllText 会抛异常。
        Directory.CreateDirectory(PerformanceBenchmarkService.HistoryPath);
        var record = Record(1);
        var ex = RecordExtensions.Capture(() => PerformanceBenchmarkService.SaveHistory(record));
        Assert.Null(ex);
        string log = LogService.ReadTailFor(LogService.App);
        Assert.Contains("保存验机历史记录 BenchmarkHistory.json 失败", log);
        Assert.DoesNotContain("保存验机历史记录", LogService.ReadTailFor(LogService.Crash)); // 不写进 crash 类别
        Assert.False(File.Exists(PerformanceBenchmarkService.HistoryPath));
    }

    private static class RecordExtensions
    {
        public static Exception? Capture(Action action)
        {
            try { action(); return null; }
            catch (Exception ex) { return ex; }
        }
    }
}
