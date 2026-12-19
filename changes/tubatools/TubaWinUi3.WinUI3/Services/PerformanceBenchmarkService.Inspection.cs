using System.Diagnostics;
using System.Globalization;
using TubaWinUi3.Models;

namespace TubaWinUi3.Services;

public static partial class PerformanceBenchmarkService
{
    private static CpuBenchmarkResult RunCpuInspection(IProgress<BenchmarkProgress>? progress, CancellationToken ct, string? recordDirectory)
    {
        var clock = Stopwatch.StartNew();
        string original = CpuzInfoService.FindCpuzExe() ?? throw new InvalidOperationException("未找到 CPU-Z，请先安装必要工具。");
        string root = Path.Combine(recordDirectory ?? InspectionArchive.CreateRunDirectory(), "CPU-Z");
        var cpu = new CpuBenchmarkResult { RecordDirectory = root, ToolVersion = FileVersionInfo.GetVersionInfo(original).FileVersion ?? "" };
        var rounds = new List<CpuInspectionRound>();
        for (int round = 1; round <= InspectionMeasurements.CpuRounds; round++)
        {
            ct.ThrowIfCancellationRequested();
            string dir = Path.Combine(root, "round-" + round.ToString("00", CultureInfo.InvariantCulture));
            Directory.CreateDirectory(dir);
            // Each round owns its executable/output directory. Never delete another CPU-Z session's output or kill its process.
            string exe = Path.Combine(dir, Path.GetFileName(original));
            File.Copy(original, exe, overwrite: false);
            string ini = Path.Combine(Path.GetDirectoryName(original)!, "cpuz.ini");
            if (File.Exists(ini)) File.Copy(ini, Path.Combine(dir, "cpuz.ini"));
            string output = Path.Combine(dir, Environment.MachineName + ".txt");
            progress?.Report(new() { Phase = "CPU", SubPhase = $"CPU-Z 第 {round} / 3 轮", Detail = "记录原始单核、多核成绩，不追加CPU烤机" });
            using var process = Process.Start(new ProcessStartInfo(exe, "-bench")
            { WorkingDirectory = dir, UseShellExecute = true, Verb = "runas", WindowStyle = ProcessWindowStyle.Hidden })
                ?? throw new InvalidOperationException("CPU-Z 进程启动失败。");
            try
            {
                var timeout = Stopwatch.StartNew();
                while (!process.WaitForExit(100))
                {
                    ct.ThrowIfCancellationRequested();
                    if (timeout.Elapsed > TimeSpan.FromMinutes(5)) throw new TimeoutException("CPU-Z 本轮测试超时。");
                }
                ct.ThrowIfCancellationRequested();
                if (process.ExitCode != 0) throw new InvalidDataException("CPU-Z 异常退出，本轮无效。");
                if (!File.Exists(output)) throw new InvalidDataException("CPU-Z 没有生成本轮新成绩，未使用历史结果。");
                rounds.Add(InspectionMeasurements.ParseCpu(File.ReadAllText(output), round));
            }
            finally
            {
                try { if (!process.HasExited) { process.Kill(entireProcessTree: true); process.WaitForExit(5000); } } catch { }
            }
        }
        InspectionMeasurements.ApplyCpuRounds(cpu, rounds);
        cpu.SingleCoreScore = NormalizeCpuSingle(cpu.SingleCoreIterations);
        cpu.MultiCoreScore = NormalizeCpuMulti(cpu.MultiCoreIterations);
        cpu.TotalScore = (int)(cpu.SingleCoreScore * 0.5 + cpu.MultiCoreScore * 0.5);
        cpu.Grade = ComputeGrade(cpu.TotalScore);
        cpu.Duration = clock.Elapsed;
        return cpu;
    }

    private static GpuBenchmarkResult RunGpuInspection(int seconds, IProgress<BenchmarkProgress>? progress, CancellationToken ct,
        int gpuIndex, string? gpuName, string? recordDirectory)
    {
        if (seconds is < 5 or > 600) throw new ArgumentOutOfRangeException(nameof(seconds));
        ct.ThrowIfCancellationRequested();
        var clock = Stopwatch.StartNew();
        string root = Path.Combine(recordDirectory ?? InspectionArchive.CreateRunDirectory(), "GPU");
        Directory.CreateDirectory(root);
        string original = FindFurMarkExe() ?? throw new InvalidOperationException("未找到 FurMark，请先安装必要工具。");
        var launch = FurMarkLaunchPath.Prepare(original, Path.GetDirectoryName(original));
        string dir = launch.WorkingDirectory ?? Path.GetDirectoryName(launch.ExePath)!;
        string id = "_inspection_" + Guid.NewGuid().ToString("N");
        string log = Path.Combine(dir, "_furmark_log" + id + ".txt");
        string csv = Path.Combine(dir, id + ".csv");
        var gpu = new GpuBenchmarkResult { GpuIndex = gpuIndex, RequestedSeconds = seconds, RecordDirectory = root,
            ToolVersion = FileVersionInfo.GetVersionInfo(original).FileVersion ?? "" };
        // Relative ASCII filenames also work when the actual portable directory contains Chinese characters.
        string arguments = $"--demo furmark-vk --width 1920 --height 1080 --benchmark --duration-ms {seconds * 1000} --gpu-index {gpuIndex} --vsync 0 --hpgfx 1 --print-render-speed --no-score-box --log-gpu-data --log-gpu-data-filename {id}.csv --hw-polling-interval 1000 --logfile-suffix {id}";
        InspectionArchive.WriteText(Path.Combine(root, "command.txt"), Path.GetFileName(original) + " " + arguments);
        progress?.Report(new() { Phase = "GPU", SubPhase = $"FurMark · 正式计分 {seconds} 秒", Detail = "1920×1080 Vulkan · 每秒采集温度与功耗；另有约5秒预热" });
        using var process = Process.Start(new ProcessStartInfo(launch.ExePath, arguments)
        { WorkingDirectory = dir, UseShellExecute = false, CreateNoWindow = true })
            ?? throw new InvalidOperationException("FurMark 进程启动失败。");
        try
        {
            while (!process.WaitForExit(200))
            {
                ct.ThrowIfCancellationRequested();
                if (clock.Elapsed.TotalSeconds > seconds + 90) throw new TimeoutException("FurMark 超时，本次结果无效。");
            }
            ct.ThrowIfCancellationRequested();
            if (process.ExitCode != 0) throw new InvalidDataException("FurMark 提前关闭或异常退出，本次结果无效。");
            if (!File.Exists(log)) throw new InvalidDataException("FurMark 未生成本次独立日志，未使用旧结果。");
            string text = File.ReadAllText(log);
            InspectionMeasurements.ApplyFurMarkSummary(gpu, text, gpuName);
            InspectionMeasurements.ApplyGpuCsv(gpu, File.Exists(csv) ? File.ReadAllText(csv) : "", InspectionMeasurements.ParseBenchmarkStartFrame(text));
            gpu.RenderFps = gpu.AvgFps;
            gpu.RenderScore = NormalizeFurMarkScore(gpu.FurMarkScore);
            gpu.TotalScore = gpu.RenderScore;
            gpu.Grade = ComputeGrade(gpu.TotalScore);
            gpu.Duration = clock.Elapsed;
            return gpu;
        }
        finally
        {
            try { if (!process.HasExited) { process.Kill(entireProcessTree: true); process.WaitForExit(5000); } } catch { }
            // Keep the raw files even after cancellation or parsing failure. Exact per-run names prevent stale reuse.
            if (File.Exists(log)) File.Copy(log, Path.Combine(root, "furmark.log"), overwrite: true);
            if (File.Exists(csv)) File.Copy(csv, Path.Combine(root, "gpu.csv"), overwrite: true);
        }
    }
}
