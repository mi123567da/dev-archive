using System.Text.Json;
using TubaWinUi3.Models;
using TubaWinUi3.Services;

namespace TubaWinUi3.Tests;

public sealed class InspectionStorageComparisonTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "inspection-storage-" + Guid.NewGuid().ToString("N"));
    public InspectionStorageComparisonTests() => Directory.CreateDirectory(_root);
    public void Dispose() { if (Directory.Exists(_root)) Directory.Delete(_root, true); }
    private PerformanceBenchmarkResult Record(string name = "record")
    {
        string dir = Path.Combine(_root, name);
        Directory.CreateDirectory(Path.Combine(dir, "cpu")); Directory.CreateDirectory(Path.Combine(dir, "gpu"));
        File.WriteAllText(Path.Combine(dir, "cpu", "round-1.txt"), "100.25,1000.75");
        File.WriteAllText(Path.Combine(dir, "gpu", "sensors.csv"), "raw,original,bytes");
        var r = new PerformanceBenchmarkResult
        {
            RecordId = name, RecordDirectory = dir, TestTime = new DateTime(2026, 11, 2, 12, 0, 0), DeviceKey = "same-device", CpuName = "CPU", GpuName = "GPU", CompletedStages = [0, 4],
            StorageStage = InspectionStorage.PendingLocal,
            Cpu = new CpuBenchmarkResult { SingleCoreIterations = 100, MultiCoreIterations = 1000, ToolVersion = "cpu-test", Rounds = Enumerable.Range(1, 3).Select(i => new CpuInspectionRound { Round = i, SingleCore = 100, MultiCore = 1000 }).ToList(), RecordDirectory = Path.Combine(dir, "cpu") },
            Gpu = new GpuBenchmarkResult { GpuName = "GPU", AvgFps = 100, FurMarkScore = 6000, AverageTemperatureC = 80, MaximumTemperatureC = 85, AveragePowerW = 150, RequestedSeconds = 60, Width = 1920, Height = 1080, Demo = "furmark-vk", ToolVersion = "gpu-test", RecordDirectory = Path.Combine(dir, "gpu") }
        };
        File.WriteAllText(Path.Combine(dir, "result.json"), JsonSerializer.Serialize(r));
        return r;
    }

    [Fact]
    public void Cleaning_ShowsOnlyHigherScoresAndLowerTemperatures_PowerIsReference()
    {
        var a = Record(); var b = InspectionStorage.Clone(a); b.TestTime = a.TestTime.AddMinutes(10);
        b.Cpu.SingleCoreIterations = 110; b.Cpu.MultiCoreIterations = 900;
        b.Gpu.AverageTemperatureC = 60; b.Gpu.AveragePowerW = 160;
        var compared = InspectionComparison.Compare(a, b, true);
        Assert.True(compared.Allowed);
        Assert.Equal(new[] { "cpu-single", "gpu-temperature" }, compared.Rows.Select(r => r.Key));
        Assert.Equal(10, compared.Rows[0].Percent!.Value, 6);
        Assert.Equal(-20, compared.Rows[1].Delta); Assert.Null(compared.Rows[1].Percent);
        Assert.Null(compared.Power.Improved); Assert.Equal(10, compared.Power.Delta);
        Assert.Equal(string.Empty, compared.Message);
        Assert.DoesNotContain("仅显示改善项", compared.Message);
        Assert.True(string.IsNullOrWhiteSpace(compared.Message));
    }

    [Fact]
    public void OrdinaryKeepsItsExplanation_AndCleaningErrorsKeepTheirMessages()
    {
        var a = Record(); var b = InspectionStorage.Clone(a); b.TestTime = a.TestTime.AddMinutes(10);
        var ordinary = InspectionComparison.Compare(a, b, false);
        Assert.True(ordinary.Allowed);
        Assert.False(string.IsNullOrWhiteSpace(ordinary.Message));
        Assert.Contains("完整显示两次数据", ordinary.Message);
        Assert.DoesNotContain("仅显示改善项", ordinary.Message);

        b.DeviceKey = "other-device";
        var mismatch = InspectionComparison.Compare(a, b, true);
        Assert.False(mismatch.Allowed);
        Assert.Contains("不能作为清灰前后对比", mismatch.Message);

        b = InspectionStorage.Clone(a); b.TestTime = a.TestTime.AddMinutes(-1);
        var reversed = InspectionComparison.Compare(a, b, true);
        Assert.False(reversed.Allowed);
        Assert.Contains("请把较早的记录选为清灰前", reversed.Message);
    }

    [Fact]
    public void Ordinary_ShowsNegativeAndPositiveChangesAcrossDifferentPlatforms()
    {
        var a = Record(); var b = InspectionStorage.Clone(a); b.DeviceKey = "other-device"; b.CpuName = "Other CPU";
        b.Cpu.SingleCoreIterations = 90; b.Gpu.AverageTemperatureC = 90;
        Assert.False(InspectionComparison.Compare(a, b, true).Allowed);
        var compared = InspectionComparison.Compare(a, b, false);
        Assert.True(compared.Allowed); Assert.Equal(6, compared.Rows.Count);
        Assert.Equal(-10, compared.Rows[0].Delta); Assert.Equal(-10, compared.Rows[0].Percent);
        Assert.Equal(10, compared.Rows[4].Delta); Assert.False(compared.Rows[4].Improved);
    }

    [Fact]
    public void MissingOrInvalidValues_DoNotBecomeZeroOrInventAnImprovement()
    {
        var a = Record(); var b = InspectionStorage.Clone(a); b.TestTime = a.TestTime.AddMinutes(1);
        a.Cpu.SingleCoreIterations = 0; b.Gpu.AverageTemperatureC = double.NaN;
        var ordinary = InspectionComparison.Compare(a, b, false);
        Assert.Null(ordinary.Rows[0].Before); Assert.Null(ordinary.Rows[0].Percent);
        Assert.Null(ordinary.Rows[4].After); Assert.Null(ordinary.Rows[4].Delta);
        Assert.Empty(InspectionComparison.Compare(a, b, true).Rows);
    }

    [Fact]
    public void Cleaning_RejectsReversedTimeOrDifferentTestSettings()
    {
        var a = Record(); var b = InspectionStorage.Clone(a); b.TestTime = a.TestTime.AddMinutes(-1);
        Assert.False(InspectionComparison.Compare(a, b, true).Allowed);
        b.TestTime = a.TestTime.AddMinutes(1); b.Gpu.RequestedSeconds = 180;
        Assert.False(InspectionComparison.Compare(a, b, true).Allowed);
        Assert.True(InspectionComparison.Compare(a, b, false).Allowed);
    }

    [Fact]
    public void Copy_VerifiesRawData_RelocatesPaths_AndLeavesOriginalUntouched()
    {
        var original = Record(); byte[] before = File.ReadAllBytes(Path.Combine(original.RecordDirectory, "result.json"));
        var local = InspectionStorage.CopyRecord(original, Path.Combine(_root, "local"), false);
        Assert.Equal(InspectionStorage.PendingUsb, local.StorageStage);
        Assert.Equal(local.RecordDirectory, local.LocalRecordDirectory);
        Assert.Equal(Path.Combine(local.RecordDirectory, "cpu"), local.Cpu.RecordDirectory);
        Assert.Equal("100.25,1000.75", File.ReadAllText(Path.Combine(local.RecordDirectory, "cpu", "round-1.txt")));
        Assert.Equal(before, File.ReadAllBytes(Path.Combine(original.RecordDirectory, "result.json")));
        var usb = InspectionStorage.CopyRecord(local, Path.Combine(_root, "usb-data"), true);
        Assert.Equal(InspectionStorage.Complete, usb.StorageStage); Assert.Equal(usb.RecordDirectory, usb.UsbRecordDirectory);
        Assert.Equal(local.RecordDirectory, usb.LocalRecordDirectory);
        Assert.Single(InspectionStorage.ReadFolder(Path.Combine(_root, "usb-data")));
    }

    [Fact]
    public void Copy_CollisionCreatesAnotherFolder_NeverOverwritesAnExistingRecord()
    {
        var r = Record(); string target = Path.Combine(_root, "target");
        var first = InspectionStorage.CopyRecord(r, target, true);
        File.WriteAllText(Path.Combine(first.RecordDirectory, "keep.txt"), "existing data");
        var second = InspectionStorage.CopyRecord(r, target, true);
        Assert.NotEqual(first.RecordDirectory, second.RecordDirectory);
        Assert.Equal("existing data", File.ReadAllText(Path.Combine(first.RecordDirectory, "keep.txt")));
    }

    [Fact]
    public void Copy_FailureAndNestedTargetKeepSourceIntact()
    {
        var r = Record(); string blocked = Path.Combine(_root, "blocked"); File.WriteAllText(blocked, "file");
        Assert.ThrowsAny<IOException>(() => InspectionStorage.CopyRecord(r, blocked, false));
        Assert.Throws<IOException>(() => InspectionStorage.CopyRecord(r, Path.Combine(r.RecordDirectory, "nested"), false));
        Assert.True(File.Exists(Path.Combine(r.RecordDirectory, "cpu", "round-1.txt")));
    }

    [Theory]
    [InlineData("../escape")]
    [InlineData("..")]
    [InlineData("C:\\escape")]
    public void Copy_RejectsRecordIdentifiersThatCouldEscapeTheSelectedDirectory(string id)
    {
        var r = Record(); r.RecordId = id;
        Assert.Throws<IOException>(() => InspectionStorage.CopyRecord(r, Path.Combine(_root, "target"), false));
    }

    [Fact]
    public void PendingStateCanResumeLocalOrUsbChoiceAfterRestart()
    {
        var r = Record(); string pending = Path.Combine(_root, "pending.json");
        InspectionStorage.SavePending(r, pending);
        Assert.Equal(InspectionStorage.PendingLocal, InspectionStorage.LoadPending(pending)!.StorageStage);
        var local = InspectionStorage.CopyRecord(r, Path.Combine(_root, "local"), false);
        InspectionStorage.SavePending(local, pending);
        var restored = InspectionStorage.LoadPending(pending)!;
        Assert.Equal(InspectionStorage.PendingUsb, restored.StorageStage);
        Assert.Equal(local.RecordDirectory, restored.LocalRecordDirectory);
    }

    [Fact]
    public void ImportIgnoresPendingAndBrokenRecords()
    {
        var r = Record(); Assert.Empty(InspectionStorage.ReadFolder(_root));
        File.WriteAllText(Path.Combine(r.RecordDirectory, "result.json"), "{bad json");
        Assert.Empty(InspectionStorage.ReadFolder(_root));
        File.WriteAllText(Path.Combine(r.RecordDirectory, "result.json"), "{\"Cpu\":null,\"TestTime\":\"2026-11-02T12:00:00\"}");
        Assert.Empty(InspectionStorage.ReadFolder(_root));
    }
}
