using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management;
using System.Net;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using Microsoft.Win32;
using TubaWinUi3.Models;
using TubaWinUi3.Services;

namespace InspectionLite;

internal sealed class GpuChoice
{
    internal int Index;
    internal string Name = "";
    public override string ToString() => Name + "  ·  GPU " + Index;
}
internal sealed class LiteRecord
{
    public string RecordId { get; set; } = "";
    public string RecordDirectory { get; set; } = "";
    public string DeviceKey { get; set; } = "";
    public string RunStatus { get; set; } = "Completed";
    public string StorageStage { get; set; } = "Complete";
    public string DurationMode { get; set; } = "验机软件轻量版";
    public string SourceEdition { get; set; } = "InspectionLite 1.1.1";
    public List<int> RequestedStages { get; set; } = new List<int> { 0, 4 };
    public List<int> CompletedStages { get; set; } = new List<int> { 0, 4 };
    public List<int> FailedStages { get; set; } = new List<int>();
    public DateTime TestTime { get; set; }
    public TimeSpan TotalDuration { get; set; }
    public CpuBenchmarkResult Cpu { get; set; } = new CpuBenchmarkResult();
    public GpuBenchmarkResult Gpu { get; set; } = new GpuBenchmarkResult();
    public string CpuName { get; set; } = "";
    public string GpuName { get; set; } = "";
    public string OsName { get; set; } = Environment.OSVersion.VersionString;
}

internal static class Engine
{
    internal static readonly string BaseDir = AppDomain.CurrentDomain.BaseDirectory;
    internal static readonly string CpuExe = Path.Combine(BaseDir, "tools", "CPUZ", "cpuz_x64.exe");
    internal static readonly string GpuDir = Path.Combine(BaseDir, "tools", "FurMark");
    internal static string GpuWorkDir => ToolPath.Prepare(GpuDir);

    internal static List<GpuChoice> DetectGpus()
    {
        string dir = GpuWorkDir, suffix = "_lite_info_" + Guid.NewGuid().ToString("N");
        string text = RunTool(Path.Combine(dir, "furmark.exe"), "--vkinfo --logfile-suffix " + suffix, dir, 20000, CancellationToken.None, true);
        string log = Path.Combine(dir, "_furmark_log" + suffix + ".txt");
        if (File.Exists(log)) text += "\n" + File.ReadAllText(log);
        var result = new List<GpuChoice>();
        int index = -1;
        foreach (string line in text.Split('\n'))
        {
            var device = Regex.Match(line.Trim(), @"^-?\s*\[device\s+(\d+)\]\s*$");
            if (device.Success) { index = int.Parse(device.Groups[1].Value, CultureInfo.InvariantCulture); continue; }
            var name = Regex.Match(line.Trim(), @"^-?\s*name\s*:\s*(.+)$");
            if (index >= 0 && name.Success)
            {
                if (!result.Any(g => g.Index == index)) result.Add(new GpuChoice { Index = index, Name = name.Groups[1].Value.Trim() });
                index = -1;
            }
        }
        if (result.Count == 0) throw new IOException("没有识别到支持 Vulkan 的显卡，请检查显卡驱动。");
        return result;
    }

    private static string RunTool(string exe, string args, string dir, int timeoutMs, CancellationToken ct, bool capture = false)
    {
        using var process = Process.Start(new ProcessStartInfo(exe, args)
        {
            WorkingDirectory = dir, UseShellExecute = false, CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden, RedirectStandardOutput = capture, RedirectStandardError = capture
        });
        if (process == null) throw new IOException("检测工具启动失败。");
        var clock = Stopwatch.StartNew();
        try
        {
            while (!process.WaitForExit(100))
            {
                ct.ThrowIfCancellationRequested();
                if (clock.ElapsedMilliseconds > timeoutMs) throw new TimeoutException("检测超时，未采用本次数据。");
            }
            ct.ThrowIfCancellationRequested();
            string output = capture ? process.StandardOutput.ReadToEnd() + process.StandardError.ReadToEnd() : "";
            // FurMark info commands can return a nonzero code after a complete, normal device listing.
            // DetectGpus still requires a valid parsed device list; real benchmarks must exit successfully.
            if (!capture && process.ExitCode != 0) throw new IOException(Path.GetFileName(exe) + "异常退出，未采用本次数据。");
            return output;
        }
        finally
        {
            // Only the process started by this call can be stopped; never terminate another CPU-Z/FurMark.
            try { if (!process.HasExited) { process.Kill(); process.WaitForExit(5000); } } catch { }
        }
    }

    internal static LiteRecord Run(GpuChoice selected, IProgress<string> progress, CancellationToken ct)
    {
        foreach (string name in new[] { "cpuz_x64", "cpuz_x32", "cpuz_arm64", "furmark" })
            if (Process.GetProcessesByName(name).Length != 0) throw new IOException("已有 CPU-Z / FurMark 在运行，请结束后再验机。");
        var clock = Stopwatch.StartNew();
        string id = DateTime.Now.ToString("yyyyMMdd_HHmmss", CultureInfo.InvariantCulture) + "_" + Guid.NewGuid().ToString("N").Substring(0, 8);
        string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "InspectionLite", "Records", id);
        Directory.CreateDirectory(root);
        var record = new LiteRecord { RecordId = id, RecordDirectory = root, TestTime = DateTime.Now, DeviceKey = DeviceKey(), CpuName = CpuName() };
        string cpuDir = Path.Combine(root, "CPU-Z"); Directory.CreateDirectory(cpuDir);
        string exe = Path.Combine(cpuDir, "cpuz_x64.exe"), ini = Path.Combine(cpuDir, "cpuz.ini");
        File.Copy(CpuExe, exe);
        string originalIni = Path.Combine(Path.GetDirectoryName(CpuExe), "cpuz.ini");
        if (File.Exists(originalIni)) File.Copy(originalIni, ini);
        record.Cpu.RecordDirectory = cpuDir;
        record.Cpu.ToolVersion = FileVersionInfo.GetVersionInfo(CpuExe).FileVersion ?? "";
        var rounds = new List<CpuInspectionRound>();
        var cpuClock = Stopwatch.StartNew();
        try
        {
            for (int round = 1; round <= 3; round++)
            {
                ct.ThrowIfCancellationRequested();
                string output = Path.Combine(cpuDir, Environment.MachineName + ".txt");
                if (File.Exists(output)) throw new IOException("本次 CPU-Z 输出目录已被占用。");
                progress.Report("CPU-Z 第 " + round + " / 3 轮");
                RunTool(exe, "-bench", cpuDir, 300000, ct);
                if (!File.Exists(output)) throw new IOException("CPU-Z 没有生成本轮新成绩。");
                string raw = File.ReadAllText(output);
                rounds.Add(InspectionMeasurements.ParseCpu(raw, round));
                File.Move(output, Path.Combine(cpuDir, "round-" + round.ToString("00") + ".txt"));
            }
            InspectionMeasurements.ApplyCpuRounds(record.Cpu, rounds);
            record.Cpu.SingleCoreScore = Math.Max(0, (int)(record.Cpu.SingleCoreIterations / 728.0 * 100));
            record.Cpu.MultiCoreScore = Math.Max(0, (int)(record.Cpu.MultiCoreIterations / 8351.0 * 100));
            record.Cpu.Duration = cpuClock.Elapsed;
        }
        finally
        {
            // The raw texts remain; a report does not need three copies of CPU-Z itself.
            try { File.Delete(exe); if (File.Exists(ini)) File.Delete(ini); } catch { }
        }
        ct.ThrowIfCancellationRequested();
        string gpuRoot = Path.Combine(root, "GPU"); Directory.CreateDirectory(gpuRoot);
        string dir = GpuWorkDir, suffix = "_lite_" + Guid.NewGuid().ToString("N");
        string logFile = Path.Combine(dir, "_furmark_log" + suffix + ".txt"), csv = Path.Combine(dir, suffix + ".csv");
        string arguments = "--demo furmark-vk --width 1920 --height 1080 --benchmark --duration-ms 60000 --gpu-index "
            + selected.Index.ToString(CultureInfo.InvariantCulture)
            + " --vsync 0 --hpgfx 1 --print-render-speed --no-score-box --log-gpu-data --log-gpu-data-filename " + suffix
            + ".csv --hw-polling-interval 1000 --logfile-suffix " + suffix;
        File.WriteAllText(Path.Combine(gpuRoot, "command.txt"), "furmark.exe " + arguments, Encoding.UTF8);
        record.Gpu.GpuIndex = selected.Index;
        record.Gpu.RecordDirectory = gpuRoot;
        record.Gpu.ToolVersion = FileVersionInfo.GetVersionInfo(Path.Combine(GpuDir, "furmark.exe")).FileVersion ?? "";
        progress.Report("GPU 正式测试 60 秒");
        var gpuClock = Stopwatch.StartNew();
        try
        {
            RunTool(Path.Combine(dir, "furmark.exe"), arguments, dir, 150000, ct);
            if (!File.Exists(logFile)) throw new IOException("FurMark 没有生成本次独立日志。");
            string text = File.ReadAllText(logFile);
            InspectionMeasurements.ApplyFurMarkSummary(record.Gpu, text, selected.Name);
            InspectionMeasurements.ApplyGpuCsv(record.Gpu, File.Exists(csv) ? File.ReadAllText(csv) : "", InspectionMeasurements.ParseBenchmarkStartFrame(text));
            record.Gpu.RenderScore = (int)(record.Gpu.FurMarkScore / 4000.0 * 100);
            record.Gpu.Duration = gpuClock.Elapsed;
            record.GpuName = record.Gpu.GpuName;
        }
        finally
        {
            if (File.Exists(logFile)) File.Copy(logFile, Path.Combine(gpuRoot, "furmark.log"));
            if (File.Exists(csv)) File.Copy(csv, Path.Combine(gpuRoot, "gpu.csv"));
        }
        record.TotalDuration = clock.Elapsed;
        WriteReports(record, root, root);
        return record;
    }

    private static string DeviceKey()
    {
        string value = Registry.GetValue(@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Cryptography", "MachineGuid", null) as string;
        return string.IsNullOrEmpty(value) ? "" : ToolPath.Hash("self-use-inspection|" + value);
    }
    private static string CpuName()
    {
        try { using var query = new ManagementObjectSearcher("SELECT Name FROM Win32_Processor"); foreach (var p in query.Get()) return Convert.ToString(p["Name"]).Trim(); } catch { }
        return Convert.ToString(Registry.GetValue(@"HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\CentralProcessor\0", "ProcessorNameString", "CPU")).Trim();
    }

    private static object JsonValue(object value)
    {
        if (value == null) return null;
        if (value is DateTime time) return time.ToString("O", CultureInfo.InvariantCulture);
        if (value is TimeSpan duration) return duration.ToString("c", CultureInfo.InvariantCulture);
        if (value is string || value is bool || value.GetType().IsPrimitive || value is decimal) return value;
        if (value is IEnumerable list) { var items = new List<object>(); foreach (object item in list) items.Add(JsonValue(item)); return items; }
        var result = new Dictionary<string, object>();
        foreach (var property in value.GetType().GetProperties(BindingFlags.Instance | BindingFlags.Public)) result[property.Name] = JsonValue(property.GetValue(value, null));
        return result;
    }
    internal static void WriteReports(LiteRecord record, string directory, string finalDirectory)
    {
        Directory.CreateDirectory(directory);
        var data = (Dictionary<string, object>)JsonValue(record);
        data["RecordDirectory"] = finalDirectory;
        data["LocalRecordDirectory"] = record.RecordDirectory;
        data["UsbRecordDirectory"] = new DriveInfo(Path.GetPathRoot(finalDirectory)).DriveType == DriveType.Removable ? finalDirectory : "";
        ((Dictionary<string, object>)data["Cpu"])["RecordDirectory"] = Path.Combine(finalDirectory, "CPU-Z");
        ((Dictionary<string, object>)data["Gpu"])["RecordDirectory"] = Path.Combine(finalDirectory, "GPU");
        var serializer = new JavaScriptSerializer { MaxJsonLength = 8000000 };
        File.WriteAllText(Path.Combine(directory, "result.json"), serializer.Serialize(data), new UTF8Encoding(false));
        string[] names = { "CPU-Z 单核均分", "CPU-Z 多核均分", "GPU 平均帧率", "GPU 平均温度", "GPU 平均功耗" };
        string[] units = { "分", "分", "FPS", "℃", "W" };
        double?[] values = { record.Cpu.SingleCoreIterations, record.Cpu.MultiCoreIterations, record.Gpu.AvgFps, record.Gpu.AverageTemperatureC, record.Gpu.AveragePowerW };
        var csv = new StringBuilder("metric,value,unit\r\n");
        var cards = new StringBuilder();
        for (int i = 0; i < 5; i++)
        {
            csv.Append(names[i]).Append(',').Append(values[i]?.ToString("0.####", CultureInfo.InvariantCulture) ?? "").Append(',').Append(units[i]).Append("\r\n");
            cards.Append("<article class='c c").Append(i).Append("'><small>").Append(names[i]).Append("</small><strong>")
                .Append(WebUtility.HtmlEncode(InspectionMeasurements.Metric(values[i], units[i]))).Append("</strong></article>");
        }
        File.WriteAllText(Path.Combine(directory, "summary.csv"), csv.ToString(), Encoding.UTF8);
        string html = "<!doctype html><html lang='zh-CN'><meta charset='utf-8'><title>验机报告</title><style>body{font:16px 'Microsoft YaHei',sans-serif;background:#f4f6f9;color:#152238;max-width:1000px;margin:40px auto}h1{font-size:28px}.cards{display:grid;grid-template-columns:repeat(6,1fr);gap:14px}.c{background:white;border:1px solid #dde4ec;border-radius:12px;padding:24px;grid-column:span 2}.c0,.c1{grid-column:span 3}small,strong{display:block}strong{font-size:30px;margin-top:12px}p{line-height:1.7}button{padding:10px 18px}@media print{button{display:none}}</style><h1>CPU / GPU 验机报告</h1><p>"
            + record.TestTime.ToString("yyyy-MM-dd HH:mm:ss") + "<br>" + WebUtility.HtmlEncode(record.CpuName) + "<br>" + WebUtility.HtmlEncode(record.GpuName)
            + "</p><div class='cards'>" + cards + "</div><p>CPU-Z 三轮平均；GPU 1080p Vulkan 正式60秒（预热另计）。<br>GPU最高温度："
            + InspectionMeasurements.Metric(record.Gpu.MaximumTemperatureC, "℃") + "；温度 / 功耗有效采样：" + record.Gpu.TemperatureSampleCount + " / " + record.Gpu.PowerSampleCount
            + "。<br>" + WebUtility.HtmlEncode(record.Gpu.TelemetryWarning) + "<br>原始记录与 result.json、summary.csv 同目录保留；缺失值显示未获取。</p><button onclick='window.print()'>打印 / 保存PDF</button></html>";
        File.WriteAllText(Path.Combine(directory, "report.html"), html, new UTF8Encoding(false));
    }

    internal static string DefaultDestination()
    {
        string root = Path.GetPathRoot(BaseDir);
        return new DriveInfo(root).DriveType == DriveType.Removable ? Path.Combine(root, "数据") : Path.Combine(BaseDir, "数据");
    }
    internal static string CopyArchive(LiteRecord record, string root)
    {
        root = Path.GetFullPath(root);
        if (root.Length > Path.GetPathRoot(root).Length) root = root.TrimEnd('\\');
        if (root.Equals(record.RecordDirectory, StringComparison.OrdinalIgnoreCase) || root.StartsWith(record.RecordDirectory + "\\", StringComparison.OrdinalIgnoreCase))
            throw new IOException("保存位置不能位于本次原始记录目录内。");
        Directory.CreateDirectory(root);
        string final = Path.Combine(root, record.RecordId);
        if (Directory.Exists(final)) final += "_" + Guid.NewGuid().ToString("N").Substring(0, 8);
        string temp = Path.Combine(root, "." + record.RecordId + ".copying-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temp);
        try
        {
            CopyTree(record.RecordDirectory, temp);
            WriteReports(record, temp, final);
            Directory.Move(temp, final);
            return final;
        }
        catch { if (Directory.Exists(temp) && Path.GetDirectoryName(temp) == root) Directory.Delete(temp, true); throw; }
    }
    private static void CopyTree(string source, string target)
    {
        if ((File.GetAttributes(source) & FileAttributes.ReparsePoint) != 0) throw new IOException("原始记录包含链接，未复制。");
        foreach (string file in Directory.GetFiles(source))
        {
            if ((File.GetAttributes(file) & FileAttributes.ReparsePoint) != 0) throw new IOException("原始记录包含文件链接，未复制。");
            string dst = Path.Combine(target, Path.GetFileName(file));
            // Export readable bytes without carrying machine-specific EFS encryption to the USB drive.
            using (var input = File.OpenRead(file))
            using (var output = new FileStream(dst, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            { input.CopyTo(output); output.Flush(true); }
            using var sha = System.Security.Cryptography.SHA256.Create();
            using var a = File.OpenRead(file); using var b = File.OpenRead(dst);
            if (!sha.ComputeHash(a).SequenceEqual(sha.ComputeHash(b))) throw new IOException("数据复制校验失败，原始记录仍保留。");
        }
        foreach (string dir in Directory.GetDirectories(source)) { string dst = Path.Combine(target, Path.GetFileName(dir)); Directory.CreateDirectory(dst); CopyTree(dir, dst); }
    }
}
