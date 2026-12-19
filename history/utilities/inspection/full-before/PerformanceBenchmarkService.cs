using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using TubaWinUi3.Models;

namespace TubaWinUi3.Services;

public static partial class PerformanceBenchmarkService
{
	private static CancellationTokenSource? _cts;
	private static volatile bool _running;
	private static readonly object SessionLock = new();
	internal static bool TryBeginSession()
	{
		lock (SessionLock) { if (_running) return false; _running = true; return true; }
	}
	internal static void EndSession() { lock (SessionLock) _running = false; }
	private const double CpuSingleBaseline = 728.0;
	private const double CpuMultiBaseline = 8351.0;

	private static readonly JsonSerializerOptions s_jsonOpts = new()
	{
		WriteIndented = false,
		Converters = { new LatencyMatrixJsonConverter() }
	};

	public static bool IsRunning => _running;

	public static void Cancel()
	{
		_cts?.Cancel();
	}

	public static async Task<PerformanceBenchmarkResult> RunAllAsync(IProgress<BenchmarkProgress>? progress, CancellationToken ct)
	{
		if (!TryBeginSession())
		{
			throw new InvalidOperationException("测试已在运行中");
		}
		var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
		try
		{
			_cts = cts;
			var sw = Stopwatch.StartNew();
			var result = new PerformanceBenchmarkResult
			{
				TestTime = DateTime.Now,
				DurationMode = "Deep"
			};
			try
			{
				var monitor = LiteMonitorService.Instance;
				monitor.EnsureInit();
				var sample = monitor.Read();
				result.CpuName = sample.CpuName;
				result.GpuName = sample.GpuName;
				result.OsName = GetOsName();
				result.Cpu = await Task.Run(() => RunCpuBenchmark(60, progress, cts.Token), cts.Token);
				ct.ThrowIfCancellationRequested();
				result.Memory = await Task.Run(() => RunMemoryBenchmark(1, progress, cts.Token), cts.Token);
				ct.ThrowIfCancellationRequested();
				result.Disk = await Task.Run(() => RunDiskBenchmark(120, progress, cts.Token), cts.Token);
				ct.ThrowIfCancellationRequested();
				result.Gpu = await Task.Run(() => RunGpuBenchmarkFurMark(60, progress, cts.Token), cts.Token);
				ct.ThrowIfCancellationRequested();
				if (!string.IsNullOrEmpty(result.Gpu.GpuName))
					result.GpuName = result.Gpu.GpuName;
				result.Browser = new BrowserBenchmarkResult();
				result.GamingScore = ComputeGamingScore(result);
				result.GamingGrade = ComputeGrade(result.GamingScore);
				result.OfficeScore = ComputeOfficeScore(result);
				result.OfficeGrade = ComputeGrade(result.OfficeScore);
				sw.Stop();
				result.TotalDuration = sw.Elapsed;
				SaveHistory(result);
			}
			catch (OperationCanceledException)
			{
				sw.Stop();
				result.TotalDuration = sw.Elapsed;
			}
			finally
			{
				EndSession();
				_cts = null;
			}
			return result;
		}
		finally
		{
			cts.Dispose();
		}
	}

	public static CpuBenchmarkResult RunCpuBenchmark(int durationSec, IProgress<BenchmarkProgress>? progress, CancellationToken ct, string? recordDirectory = null)
		=> RunCpuInspection(progress, ct, recordDirectory);
	internal static (int singleCore, int multiCore) ParseCpuzBenchCsv(string content)
	{
		// Accept only a complete pair of numeric measurements, never numbers from an error message.
		var match = Regex.Match(content.Trim(), """^"?([0-9]+(?:\.[0-9]+)?)"?\s*,\s*"?([0-9]+(?:\.[0-9]+)?)"?$""");
		if (!match.Success) throw new InvalidDataException("CPU-Z 未返回完整的单核、多核测试数据。");
		double single = double.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture);
		double multi = double.Parse(match.Groups[2].Value, CultureInfo.InvariantCulture);
		BenchmarkResultValidation.RequirePositive(single, "CPU 单核测试");
		BenchmarkResultValidation.RequirePositive(multi, "CPU 多核测试");
		if (single > int.MaxValue || multi > int.MaxValue) throw new InvalidDataException("CPU-Z 返回的数据超出范围。");
		return ((int)Math.Round(single), (int)Math.Round(multi));
	}

	public static void ApplyLatencyResult(CpuBenchmarkResult cpu, InterCoreLatencyMatrix latency)
	{
		BenchmarkResultValidation.Latency(latency);
		cpu.LatencyMatrix = latency;
		cpu.LatencyScore = NormalizeLatency(latency.AverageNs);
		cpu.TotalScore = (int)((double)cpu.SingleCoreScore * 0.5 + (double)cpu.MultiCoreScore * 0.5);
		cpu.Grade = ComputeGrade(cpu.TotalScore);
	}

	public static GpuBenchmarkResult RunGpuBenchmarkFurMark(int durationSec, IProgress<BenchmarkProgress>? progress, CancellationToken ct, int gpuIndex = 0, string? gpuName = null, string? recordDirectory = null)
		=> RunGpuInspection(durationSec, progress, ct, gpuIndex, gpuName, recordDirectory);
	public static string? FindFurMarkExe()
	{
		try
		{
			string toolsRoot = ToolCatalog.ToolsRoot;
			if (!string.IsNullOrEmpty(toolsRoot))
			{
				string dir = Path.Combine(toolsRoot, "烤鸡工具", "FurMark_win64");
				if (Directory.Exists(dir))
				{
					string exe = Path.Combine(dir, "furmark.exe");
					if (File.Exists(exe)) return exe;
				}
			}
		}
		catch { }
		return null;
	}

	public static List<FurMarkGpuInfo> GetFurMarkGpus()
	{
		var result = new List<FurMarkGpuInfo>();
		try
		{
			string? exe = FindFurMarkExe();
			if (exe == null) return result;
			string dir = Path.GetDirectoryName(exe)!;
			string infoOutput = RunFurMarkCli(exe, dir, "--gpuinfo");
			if (string.IsNullOrWhiteSpace(infoOutput)) return result;

			var indexes = new List<int>();
			var blocks = new Dictionary<int, (string deviceId, string memory, string driver)>();
			int current = -1;
			foreach (var rawLine in infoOutput.Split('\n'))
			{
				string line = rawLine.Trim();
				var gpuMatch = Regex.Match(line, @"^GPU\s+(\d+)\s*:$");
				if (gpuMatch.Success)
				{
					current = int.Parse(gpuMatch.Groups[1].Value);
					indexes.Add(current);
					blocks[current] = ("", "", "");
					continue;
				}
				if (current < 0) continue;
				var kv = Regex.Match(line, @"^-?\s*([A-Za-z ]+?)\s*:\s*(.+)$");
				if (!kv.Success) continue;
				string key = kv.Groups[1].Value.Trim();
				string value = kv.Groups[2].Value.Trim();
				var block = blocks[current];
				if (key == "deviceID") block.deviceId = value;
				else if (key == "memory") block.memory = value;
				else if (key == "driver") block.driver = value;
				blocks[current] = block;
			}

			var vkNames = new Dictionary<int, string>();
			string vkOutput = RunFurMarkCli(exe, dir, "--vkinfo");
			if (!string.IsNullOrWhiteSpace(vkOutput))
			{
				int device = -1;
				foreach (var rawLine in vkOutput.Split('\n'))
				{
					string line = rawLine.Trim();
					var devMatch = Regex.Match(line, @"^-?\s*\[device\s+(\d+)\]\s*$");
					if (devMatch.Success)
					{
						device = int.Parse(devMatch.Groups[1].Value);
						continue;
					}
					if (device < 0) continue;
					var nameMatch = Regex.Match(line, @"^-?\s*name\s*:\s*(.+)$");
					if (nameMatch.Success)
					{
						vkNames[device] = nameMatch.Groups[1].Value.Trim();
						device = -1;
					}
				}
			}

			foreach (var i in indexes)
			{
				blocks.TryGetValue(i, out var block);
				string name = vkNames.TryGetValue(i, out var n) && !string.IsNullOrWhiteSpace(n) ? n : "GPU " + i;
				result.Add(new FurMarkGpuInfo
				{
					Index = i,
					Name = name,
					DeviceId = block.deviceId,
					Memory = block.memory,
					Driver = block.driver
				});
			}
		}
		catch { }
		return result;
	}

	private static string RunFurMarkCli(string exe, string dir, string arguments)
	{
		try
		{
			var launch = FurMarkLaunchPath.Prepare(exe, dir);
			exe = launch.ExePath;
			dir = launch.WorkingDirectory!;
			using var process = Process.Start(new ProcessStartInfo(exe, arguments)
			{
				WorkingDirectory = dir,
				UseShellExecute = false,
				CreateNoWindow = true,
				RedirectStandardOutput = true,
				RedirectStandardError = true
			});
			if (process == null) return "";
			var readTask = process.StandardOutput.ReadToEndAsync();
			if (!process.WaitForExit(20000))
			{
				try { process.Kill(entireProcessTree: true); } catch { }
			}
			return readTask.Wait(20000) ? readTask.Result : "";
		}
		catch { return ""; }
	}

	public static MemoryBenchmarkResult RunMemoryBenchmark(int durationSec, IProgress<BenchmarkProgress>? progress, CancellationToken ct)
	{
		var sw = Stopwatch.StartNew();
		var mem = new MemoryBenchmarkResult();
		var monitor = LiteMonitorService.Instance;
		monitor.EnsureInit();
		var sample = monitor.Read();
		mem.TotalCapacityGB = sample.MemTotalGB > 0f ? sample.MemTotalGB : GetTotalMemoryGB();
		mem.CapacityScore = NormalizeMemCapacity(mem.TotalCapacityGB);
		mem.TotalScore = mem.CapacityScore;
		mem.Grade = ComputeGrade(mem.TotalScore);
		sw.Stop();
		mem.Duration = sw.Elapsed;
		return mem;
	}

	public static DiskBenchmarkResult RunDiskBenchmark(int durationSec, IProgress<BenchmarkProgress>? progress, CancellationToken ct)
	{
		var sw = Stopwatch.StartNew();
		var disk = new DiskBenchmarkResult();
		string diskSpdExe = FindDiskSpdExe()!;
		if (diskSpdExe == null) throw new InvalidOperationException("未找到 DiskSpd，请安装完整工具内核后重试。");
		// Each run owns its file: overlapping processes must not truncate or delete another run's data.
		string tempDir = Path.Combine(Path.GetTempPath(), "TubaWinUi3_Benchmark", Guid.NewGuid().ToString("N"));
		Directory.CreateDirectory(tempDir);
		try
		{
			string filePath = Path.Combine(tempDir, "bench_temp.dat");
			int halfDuration = Math.Max(durationSec / 2, 3);
			string fileSize = "1G";
			progress?.Report(new BenchmarkProgress { Phase = "硬盘", SubPhase = "顺序读取", Progress = 0.6 });
			disk.SeqReadMBs = RunDiskSpd(diskSpdExe, filePath, fileSize, "1M", 1, 8, 0, halfDuration, ct);
			BenchmarkResultValidation.RequirePositive(disk.SeqReadMBs, "硬盘顺序读取");
			disk.SeqReadScore = NormalizeDiskSeq(disk.SeqReadMBs);
			ct.ThrowIfCancellationRequested();
			progress?.Report(new BenchmarkProgress { Phase = "硬盘", SubPhase = "顺序写入", Progress = 0.65 });
			disk.SeqWriteMBs = RunDiskSpd(diskSpdExe, filePath, fileSize, "1M", 1, 8, 100, halfDuration, ct);
			BenchmarkResultValidation.RequirePositive(disk.SeqWriteMBs, "硬盘顺序写入");
			disk.SeqWriteScore = NormalizeDiskSeq(disk.SeqWriteMBs);
			ct.ThrowIfCancellationRequested();
			progress?.Report(new BenchmarkProgress { Phase = "硬盘", SubPhase = "4K随机读取", Progress = 0.7 });
			disk.Random4KReadIops = RunDiskSpdIops(diskSpdExe, filePath, fileSize, "4K", 1, 32, 0, halfDuration, ct);
			BenchmarkResultValidation.RequirePositive(disk.Random4KReadIops, "硬盘随机读取");
			disk.Random4KReadScore = NormalizeDisk4K(disk.Random4KReadIops);
			ct.ThrowIfCancellationRequested();
			progress?.Report(new BenchmarkProgress { Phase = "硬盘", SubPhase = "4K随机写入", Progress = 0.75 });
			disk.Random4KWriteIops = RunDiskSpdIops(diskSpdExe, filePath, fileSize, "4K", 1, 32, 100, halfDuration, ct);
			BenchmarkResultValidation.RequirePositive(disk.Random4KWriteIops, "硬盘随机写入");
			disk.Random4KWriteScore = NormalizeDisk4K(disk.Random4KWriteIops);
			progress?.Report(new BenchmarkProgress { Phase = "硬盘", SubPhase = "温度", Progress = 0.78 });
			var temps = LiteMonitorService.ReadDiskTemperatures();
			disk.Temperature = temps.Count > 0 ? temps.Values.Max() : -1f;
			disk.TempScore = disk.Temperature > 0f ? NormalizeDiskTemp(disk.Temperature) : 500;
		}
		finally
		{
			try
			{
				File.Delete(Path.Combine(tempDir, "bench_temp.dat"));
				Directory.Delete(tempDir);
			}
			catch { }
		}
		ct.ThrowIfCancellationRequested();
		BenchmarkResultValidation.Disk(disk);
		disk.TotalScore = (int)((double)disk.SeqReadScore * 0.25 + (double)disk.SeqWriteScore * 0.2 + (double)disk.Random4KReadScore * 0.25 + (double)disk.Random4KWriteScore * 0.2 + (double)disk.TempScore * 0.1);
		disk.Grade = ComputeGrade(disk.TotalScore);
		sw.Stop();
		disk.Duration = sw.Elapsed;
		return disk;
	}

	public static string? FindDiskSpdExe()
	{
		try
		{
			string archSuffix = RuntimeInformation.ProcessArchitecture switch
			{
				Architecture.Arm64 => "A64",
				Architecture.X86 => "32",
				_ => "64",
			};
			string toolsRoot = ToolCatalog.ToolsRoot;
			if (!string.IsNullOrEmpty(toolsRoot))
			{
				string dir = Path.Combine(toolsRoot, "硬盘工具", "CrystalDiskMark", "CdmResource", "DiskSpd");
				if (Directory.Exists(dir))
				{
					string exe = Path.Combine(dir, "DiskSpd" + archSuffix + ".exe");
					if (File.Exists(exe)) return exe;
					exe = Path.Combine(dir, "DiskSpd" + archSuffix + "L.exe");
					if (File.Exists(exe)) return exe;
					exe = Path.Combine(dir, "DiskSpd64.exe");
					if (File.Exists(exe)) return exe;
				}
			}
			string baseDir = Path.Combine(AppContext.BaseDirectory, "Tools", "硬盘工具", "CrystalDiskMark", "CdmResource", "DiskSpd");
			if (Directory.Exists(baseDir))
			{
				string exe = Path.Combine(baseDir, "DiskSpd" + archSuffix + ".exe");
				if (File.Exists(exe)) return exe;
				exe = Path.Combine(baseDir, "DiskSpd64.exe");
				if (File.Exists(exe)) return exe;
			}
		}
		catch { }
		return null;
	}

	private static double RunDiskSpd(string diskSpdPath, string filePath, string fileSize, string blockSize, int threads, int outstanding, int writePct, int durationSec, CancellationToken ct)
	{
		try
		{
			string arguments = "-c" + fileSize + " -b" + blockSize + " -t" + threads + " -o" + outstanding + " -W5 -d" + durationSec + " -w" + writePct + " -Sh \"" + filePath + "\"";
			using var process = Process.Start(new ProcessStartInfo(diskSpdPath, arguments)
			{
				RedirectStandardOutput = true,
				RedirectStandardError = true,
				UseShellExecute = false,
				CreateNoWindow = true
			});
			if (process == null) throw new InvalidOperationException("DiskSpd 启动失败。");
			string output = ReadDiskSpdOutput(process, durationSec, ct);
			return ParseDiskSpdMeasurement(output, writePct != 0, iops: false);
		}
		catch (OperationCanceledException) { throw; }
		catch (Exception ex) { throw new InvalidOperationException("DiskSpd 测试失败：" + ex.Message, ex); }
	}

	private static double RunDiskSpdIops(string diskSpdPath, string filePath, string fileSize, string blockSize, int threads, int outstanding, int writePct, int durationSec, CancellationToken ct)
	{
		try
		{
			string arguments = "-c" + fileSize + " -b" + blockSize + " -t" + threads + " -o" + outstanding + " -r -W5 -d" + durationSec + " -w" + writePct + " -Sh \"" + filePath + "\"";
			using var process = Process.Start(new ProcessStartInfo(diskSpdPath, arguments)
			{
				RedirectStandardOutput = true,
				RedirectStandardError = true,
				UseShellExecute = false,
				CreateNoWindow = true
			});
			if (process == null) throw new InvalidOperationException("DiskSpd 启动失败。");
			string output = ReadDiskSpdOutput(process, durationSec, ct);
			return ParseDiskSpdMeasurement(output, writePct != 0, iops: true);
		}
		catch (OperationCanceledException) { throw; }
		catch (Exception ex) { throw new InvalidOperationException("DiskSpd 测试失败：" + ex.Message, ex); }
	}

	private static double ParseDiskSpdMeasurement(string output, bool write, bool iops)
	{
		try { return DiskSpdResultParser.Measurement(output, write, iops); }
		catch (InvalidDataException ex)
		{
			LogService.Error(LogService.App, $"DiskSpd 无效测量（write={write}, iops={iops}）\n{output}", ex);
			throw;
		}
	}

	private static string ReadDiskSpdOutput(Process process, int durationSec, CancellationToken ct)
	{
		using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
		timeout.CancelAfter(TimeSpan.FromSeconds(durationSec + 90));
		using var cancelProcess = timeout.Token.Register(() => { try { if (!process.HasExited) process.Kill(entireProcessTree: true); } catch { } });
		try
		{
			var outputTask = process.StandardOutput.ReadToEndAsync(timeout.Token);
			var errorTask = process.StandardError.ReadToEndAsync(timeout.Token);
			process.WaitForExitAsync(timeout.Token).GetAwaiter().GetResult();
			string output = outputTask.GetAwaiter().GetResult();
			string error = errorTask.GetAwaiter().GetResult();
			ct.ThrowIfCancellationRequested();
			try { DiskSpdResultParser.ValidateCompletion(output, error, process.ExitCode, durationSec); }
			catch (InvalidDataException ex)
			{
				LogService.Error(LogService.App, $"DiskSpd 执行失败（exit={process.ExitCode}）\n{error}\n{output}", ex);
				throw;
			}
			return output;
		}
		catch (OperationCanceledException) when (!ct.IsCancellationRequested)
		{
			throw new TimeoutException("DiskSpd 测试超时，本次结果无效。");
		}
	}

	public static string? FindCoreToCoreLatencyExe()
	{
		try
		{
			string[] folders = { ToolCatalog.ToolsRoot, Path.Combine(AppContext.BaseDirectory, "Tools") };
			foreach (string root in folders)
			{
				if (string.IsNullOrEmpty(root)) continue;
				string dir = Path.Combine(root, "处理器工具", "C2CLatency");
				string exe = Path.Combine(dir, "C2CLatency.exe");
				if (File.Exists(exe)) return exe;
				string exeOld = Path.Combine(dir, "core-to-core-latency.exe");
				if (File.Exists(exeOld)) return exeOld;
			}
		}
		catch { }
		return null;
	}

	/// <summary>
	/// Converts the "X to Y: Z ns" lines printed by C2CLatency.exe (on stderr) into
	/// the same CSV matrix format emitted by core-to-core-latency.exe --csv,
	/// so that <see cref="ParseCoreToCoreCsv"/> can consume it unchanged.
	/// </summary>
	public static string ConvertC2CLatencyTextToCsv(string text, int maxCores)
	{
		int coreCount = Math.Max(2, Math.Min(maxCores, Environment.ProcessorCount));
		var rows = new string[coreCount];
		for (int i = 0; i < coreCount; i++)
			rows[i] = string.Join(',', Enumerable.Repeat("", coreCount));
		foreach (string raw in text.Split('\n'))
		{
			var m = Regex.Match(raw.Trim(), @"^(\d+)\s+to\s+(\d+):\s+([\d.]+)\s+ns$");
			if (!m.Success) continue;
			if (!int.TryParse(m.Groups[1].Value, NumberStyles.Integer, CultureInfo.InvariantCulture, out int a)) continue;
			if (!int.TryParse(m.Groups[2].Value, NumberStyles.Integer, CultureInfo.InvariantCulture, out int b)) continue;
			if (a < 0 || a >= coreCount || b < 0 || b >= coreCount) continue;
			if (!double.TryParse(m.Groups[3].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out double v)) continue;
			var cols = rows[a].Split(',');
			cols[b] = v.ToString("0.######", CultureInfo.InvariantCulture);
			rows[a] = string.Join(',', cols);
		}
		return string.Join('\n', rows);
	}

	public static InterCoreLatencyMatrix ParseCoreToCoreCsv(string csv, int maxCores)
	{
		int coreCount = Math.Min(maxCores, Environment.ProcessorCount);
		if (coreCount < 2) coreCount = 2;
		var latencies = new double[coreCount, coreCount];
		var values = new List<double>();
		for (int i = 0; i < coreCount; i++)
			for (int j = 0; j < coreCount; j++)
				latencies[i, j] = -1.0;
		string[] lines = csv.Split('\n', StringSplitOptions.RemoveEmptyEntries);
		int lineCount = Math.Min(lines.Length, maxCores);
		if (lineCount > coreCount) coreCount = lineCount;
		for (int k = 0; k < Math.Min(lines.Length, coreCount); k++)
		{
			string[] cols = lines[k].Split(',');
			for (int l = 0; l < Math.Min(cols.Length, coreCount); l++)
			{
				string val = cols[l].Trim();
				if (!string.IsNullOrEmpty(val) && double.TryParse(val, NumberStyles.Float, CultureInfo.InvariantCulture, out var num))
				{
					latencies[k, l] = num;
					if (k != l) values.Add(num);
				}
			}
		}
		for (int m = 0; m < coreCount; m++)
			latencies[m, m] = 0.0;
		return new InterCoreLatencyMatrix
		{
			CoreCount = coreCount,
			Latencies = latencies,
			AverageNs = values.Count > 0 ? values.Average() : 0.0,
			MinNs = values.Count > 0 ? values.Min() : 0.0,
			MaxNs = values.Count > 0 ? values.Max() : 0.0
		};
	}

	public static string? GenerateLatencyHeatmap(InterCoreLatencyMatrix lm)
	{
		try
		{
			int coreCount = lm.CoreCount;
			if (coreCount < 2) return null;
			int cellSize = Math.Max(28, Math.Min(48, 600 / coreCount));
			int leftMargin = 36;
			int topMargin = 24;
			int rightMargin = 80;
			int width = leftMargin + coreCount * cellSize + rightMargin;
			int height = topMargin + leftMargin + coreCount * cellSize;
			using var bitmap = new Bitmap(width, height, PixelFormat.Format32bppArgb);
			using var g = Graphics.FromImage(bitmap);
			g.SmoothingMode = SmoothingMode.HighQuality;
			g.TextRenderingHint = TextRenderingHint.AntiAlias;
			bool isDark = ThemeService.IsDarkEffective;
			var bgColor = isDark ? Color.FromArgb(255, 30, 30, 30) : Color.FromArgb(255, 255, 255, 255);
			var titleColor = isDark ? Color.FromArgb(255, 200, 200, 200) : Color.FromArgb(255, 40, 40, 40);
			var labelColor = isDark ? Color.FromArgb(255, 140, 140, 140) : Color.FromArgb(255, 120, 120, 120);
			g.Clear(bgColor);
			using var titleFont = new Font("Segoe UI", 10f, FontStyle.Bold);
			using var labelFont = new Font("Segoe UI", 7f);
			using var cellFont = new Font("Segoe UI", 6.5f);
			using var legendFont = new Font("Segoe UI", 7f);
			g.DrawString("Core-to-Core Latency (ns)", titleFont, new SolidBrush(titleColor), leftMargin, 4f);
			double maxVal = 0.0;
			for (int i = 0; i < coreCount; i++)
				for (int j = 0; j < coreCount; j++)
					if (lm.Latencies[i, j] > maxVal) maxVal = lm.Latencies[i, j];
			if (maxVal <= 0.0) maxVal = 200.0;
			for (int k = 0; k < coreCount; k++)
			{
				int x = leftMargin + k * cellSize;
				int y = topMargin + leftMargin + k * cellSize;
				var format = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
				g.DrawString(k.ToString(), labelFont, new SolidBrush(labelColor), x + cellSize / 2, topMargin + leftMargin / 2, format);
				g.DrawString(k.ToString(), labelFont, new SolidBrush(labelColor), leftMargin / 2, y + cellSize / 2, format);
			}
			for (int l = 0; l < coreCount; l++)
			{
				for (int m = 0; m < coreCount; m++)
				{
					int x2 = leftMargin + m * cellSize;
					int y2 = topMargin + leftMargin + l * cellSize;
					double val = lm.Latencies[l, m];
					Color cellColor;
					if (l == m)
					{
						cellColor = isDark ? Color.FromArgb(255, 20, 60, 20) : Color.FromArgb(255, 200, 240, 200);
					}
					else if (val < 0.0)
					{
						cellColor = isDark ? Color.FromArgb(255, 50, 50, 50) : Color.FromArgb(255, 230, 230, 230);
					}
					else
					{
						double ratio = Math.Min(val / maxVal, 1.0);
						if (ratio < 0.5)
						{
							double t = ratio * 2.0;
							cellColor = Color.FromArgb(255, (int)(30.0 + t * 200.0), (int)(180.0 - t * 80.0), (int)(30.0 + t * 20.0));
						}
						else
						{
							double t = (ratio - 0.5) * 2.0;
							cellColor = Color.FromArgb(255, (int)(230.0 + t * 25.0), (int)(100.0 - t * 80.0), (int)(50.0 - t * 30.0));
						}
					}
					using var brush = new SolidBrush(cellColor);
					g.FillRectangle(brush, x2 + 1, y2 + 1, cellSize - 2, cellSize - 2);
					if (val >= 0.0 && l != m)
					{
						var textColor = val / maxVal > 0.6 ? Color.White : Color.Black;
						var format2 = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
						g.DrawString(string.Format("{0:F0}", val), cellFont, new SolidBrush(textColor), x2 + cellSize / 2, y2 + cellSize / 2, format2);
					}
				}
			}
			int legendX = leftMargin + coreCount * cellSize + 8;
			int legendY = topMargin + leftMargin;
			int legendH = coreCount * cellSize;
			for (int n = 0; n < legendH; n++)
			{
				double ratio2 = 1.0 - (double)n / (double)legendH;
				Color legendColor;
				if (ratio2 < 0.5)
				{
					double t = ratio2 * 2.0;
					legendColor = Color.FromArgb(255, (int)(30.0 + t * 200.0), (int)(180.0 - t * 80.0), (int)(30.0 + t * 20.0));
				}
				else
				{
					double t = (ratio2 - 0.5) * 2.0;
					legendColor = Color.FromArgb(255, (int)(230.0 + t * 25.0), (int)(100.0 - t * 80.0), (int)(50.0 - t * 30.0));
				}
				using var legendBrush = new SolidBrush(legendColor);
				g.FillRectangle(legendBrush, legendX, legendY + n, 16, 1);
			}
			g.DrawString(string.Format("{0:F0}", maxVal), legendFont, new SolidBrush(labelColor), legendX + 20, legendY - 2);
			g.DrawString("0", legendFont, new SolidBrush(labelColor), legendX + 20, legendY + legendH - 12);
			g.DrawString("ns", legendFont, new SolidBrush(labelColor), legendX + 20, legendY + legendH / 2 - 6);
			string cacheDir = Path.Combine(ConfigManager.GetDataDir(), "BenchmarkCache");
			Directory.CreateDirectory(cacheDir);
			string outputPath = Path.Combine(cacheDir, "latency_heatmap_" + DateTime.Now.ToString("yyyyMMdd_HHmmss") + ".png");
			bitmap.Save(outputPath, ImageFormat.Png);
			return outputPath;
		}
		catch { return null; }
	}

	private static float GetTotalMemoryGB()
	{
		try
		{
			var searcher = new ManagementObjectSearcher("SELECT TotalVisibleMemorySize FROM Win32_OperatingSystem");
			try
			{
				using var enumerator = searcher.Get().GetEnumerator();
				if (enumerator.MoveNext())
				{
					return (float)Convert.ToInt64(enumerator.Current["TotalVisibleMemorySize"]) / 1024f / 1024f;
				}
			}
			finally
			{
				searcher.Dispose();
			}
		}
		catch { }
		return -1f;
	}

	private static int NormalizeCpuSingle(double rawScore)
	{
		if (rawScore <= 0.0) return 0;
		return Math.Max(0, (int)(rawScore / 728.0 * 100.0));
	}

	private static int NormalizeCpuMulti(double rawScore)
	{
		if (rawScore <= 0.0) return 0;
		return Math.Max(0, (int)(rawScore / 8351.0 * 100.0));
	}

	public static int NormalizeLatency(double ns)
	{
		if (!double.IsFinite(ns) || ns <= 0.0) return 0;
		if (ns <= 20.0) return 100;
		if (ns >= 300.0) return 0;
		return Math.Max(0, (int)((300.0 - ns) / 280.0 * 100.0));
	}

	private static int NormalizeMemCapacity(float gb)
	{
		if (gb <= 0f) return 0;
		return (int)((double)gb / 32.0 * 100.0);
	}

	private static int NormalizeDiskSeq(double mbs)
	{
		if (mbs <= 0.0) return 0;
		return (int)(mbs / 5911.0 * 100.0);
	}

	private static int NormalizeDisk4K(double iops)
	{
		if (iops <= 0.0) return 0;
		return (int)(iops / 99000.0 * 100.0);
	}

	private static int NormalizeDiskTemp(float temp)
	{
		if (temp <= 0f) return 50;
		if (temp <= 30f) return 100;
		if (temp >= 70f) return 0;
		return Math.Max(0, (int)((double)(70f - temp) / 40.0 * 100.0));
	}

	private static int NormalizeFurMarkScore(int furmarkScore)
	{
		if (furmarkScore <= 0) return 0;
		return (int)((double)furmarkScore / 4000.0 * 100.0);
	}

	public static int ComputeGamingScore(PerformanceBenchmarkResult r)
	{
		return (int)((double)r.Cpu.SingleCoreScore * 0.25 + (double)r.Cpu.MultiCoreScore * 0.1 + (double)r.Gpu.RenderScore * 0.35 + (double)r.Memory.CapacityScore * 0.05 + (double)r.Disk.SeqReadScore * 0.05 + (double)r.Disk.SeqWriteScore * 0.03 + (double)r.Disk.Random4KReadScore * 0.05 + (double)r.Disk.Random4KWriteScore * 0.02 + (double)r.Browser.TotalScore * 0.1);
	}

	public static int ComputeOfficeScore(PerformanceBenchmarkResult r)
	{
		return (int)((double)r.Cpu.SingleCoreScore * 0.2 + (double)r.Cpu.MultiCoreScore * 0.05 + (double)r.Gpu.RenderScore * 0.05 + (double)r.Memory.CapacityScore * 0.12 + (double)r.Disk.SeqReadScore * 0.1 + (double)r.Disk.SeqWriteScore * 0.08 + (double)r.Disk.Random4KReadScore * 0.06 + (double)r.Disk.Random4KWriteScore * 0.05 + (double)r.Browser.TotalScore * 0.29);
	}

	public static string ComputeGrade(int score)
	{
		if (score >= 55)
		{
			if (score >= 100)
			{
				if (score >= 130) return "S";
				return "A+";
			}
			if (score >= 75) return "A";
			return "B+";
		}
		if (score >= 20)
		{
			if (score >= 40) return "B";
			return "C";
		}
		if (score >= 10) return "D";
		return "E";
	}

	/// <summary>验机历史（BenchmarkHistory.json）的保存上限：超过时只保留最近的 N 条。加载（LoadHistory）从不截断。</summary>
	internal const int HistoryLimit = 200;

	internal static string HistoryPath => Path.Combine(ConfigManager.GetDataDir(), "BenchmarkHistory.json");

	public static List<PerformanceBenchmarkResult> LoadHistory()
	{
		string path = HistoryPath;
		if (!File.Exists(path)) return [];
		try
		{
			return JsonSerializer.Deserialize<List<PerformanceBenchmarkResult>>(File.ReadAllText(path), s_jsonOpts) ?? [];
		}
		catch { return []; }
	}

	public static void SaveHistory(PerformanceBenchmarkResult result)
	{
		try
		{
			var list = LoadHistory();
			list.Add(result);
			if (list.Count > HistoryLimit)
			{
				list = list.TakeLast(HistoryLimit).ToList();
			}
			File.WriteAllText(HistoryPath, JsonSerializer.Serialize(list, s_jsonOpts));
		}
		catch (Exception ex)
		{
			// 历史保存失败不打断验机主流程，但不能悄悄吞掉：写进 app 日志（非 crash 类别），留完整异常。
			try { LogService.Error(LogService.App, "保存验机历史记录 BenchmarkHistory.json 失败：" + ex.Message, ex); }
			catch { }
		}
	}

	public static void DeleteHistory(int index)
	{
		try
		{
			var list = LoadHistory();
			if (index >= 0 && index < list.Count)
			{
				list.RemoveAt(index);
				string path = Path.Combine(ConfigManager.GetDataDir(), "BenchmarkHistory.json");
				File.WriteAllText(path, JsonSerializer.Serialize(list, s_jsonOpts));
			}
		}
		catch { }
	}

	public static void ClearHistory()
	{
		try
		{
			string path = Path.Combine(ConfigManager.GetDataDir(), "BenchmarkHistory.json");
			if (File.Exists(path)) File.Delete(path);
		}
		catch { }
	}

	private static string GetOsName()
	{
		try
		{
			var searcher = new ManagementObjectSearcher("SELECT Caption FROM Win32_OperatingSystem");
			try
			{
				using var enumerator = searcher.Get().GetEnumerator();
				if (enumerator.MoveNext())
				{
					return enumerator.Current["Caption"]?.ToString() ?? "";
				}
			}
			finally
			{
				searcher.Dispose();
			}
		}
		catch { }
		return Environment.OSVersion.VersionString;
	}

	/// <summary>
	/// 采集硬件信息快照。数据统一来自 HardwareInfoService（与「硬件信息」页同源，含 CPU-Z 数据源设置），
	/// 不再各自读取 WMI，避免性能测试报告与硬件信息页显示不一致。
	/// </summary>
	public static async Task PopulateHardwareInfoAsync(PerformanceBenchmarkResult result)
	{
		try
		{
			var detail = await HardwareInfoService.LoadDetailForDisplayAsync();

			result.CpuName = detail.Cpu?.Name ?? "";
			if (detail.Gpus.Count > 0)
			{
				result.GpuName = PickBestGpuName(detail.Gpus);
			}
			if (detail.Motherboard != null)
			{
				var mb = detail.Motherboard;
				result.MotherboardName = (mb.Manufacturer + " " + mb.Model).Trim();
				if (!string.IsNullOrWhiteSpace(mb.Chipset))
				{
					result.MotherboardName = result.MotherboardName + " (" + mb.Chipset + ")";
				}
				if (!string.IsNullOrWhiteSpace(mb.BiosVersion))
				{
					result.MotherboardName = result.MotherboardName + " BIOS " + mb.BiosVersion;
				}
			}
			if (detail.Memory != null)
			{
				var mem = detail.Memory;
				var memParts = new List<string>();
				if (!string.IsNullOrWhiteSpace(mem.TotalCapacity)) memParts.Add(mem.TotalCapacity);
				if (!string.IsNullOrWhiteSpace(mem.MemoryType)) memParts.Add(mem.MemoryType);
				if (!string.IsNullOrWhiteSpace(mem.ChannelMode)) memParts.Add(mem.ChannelMode);
				foreach (var module in mem.Modules)
				{
					// 空插槽占位条目（无厂商/料号/频率）跳过
					if (string.IsNullOrWhiteSpace(module.Manufacturer) &&
						string.IsNullOrWhiteSpace(module.PartNumber) &&
						string.IsNullOrWhiteSpace(module.Speed))
						continue;
					var modParts = new List<string>();
					if (!string.IsNullOrWhiteSpace(module.Manufacturer)) modParts.Add(module.Manufacturer);
					if (!string.IsNullOrWhiteSpace(module.PartNumber)) modParts.Add(module.PartNumber);
					if (!string.IsNullOrWhiteSpace(module.Capacity)) modParts.Add(module.Capacity);
					if (!string.IsNullOrWhiteSpace(module.Speed)) modParts.Add(module.Speed);
					if (modParts.Count > 0) memParts.Add(string.Join(" ", modParts));
				}
				result.MemoryInfo = string.Join(" | ", memParts);
			}
			if (detail.Disks.Count > 0)
			{
				var diskParts = new List<string>();
				foreach (var disk in detail.Disks)
				{
					var dParts = new List<string>();
					if (!string.IsNullOrWhiteSpace(disk.Model)) dParts.Add(disk.Model);
					if (!string.IsNullOrWhiteSpace(disk.MediaType)) dParts.Add(disk.MediaType);
					if (!string.IsNullOrWhiteSpace(disk.Size)) dParts.Add(disk.Size);
					if (!string.IsNullOrWhiteSpace(disk.InterfaceType)) dParts.Add(disk.InterfaceType);
					if (dParts.Count > 0) diskParts.Add(string.Join(" ", dParts));
				}
				result.DiskInfo = string.Join(" | ", diskParts);
			}
			if (detail.Displays.Count > 0)
			{
				var displayParts = new List<string>();
				foreach (var display in detail.Displays)
				{
					var dParts = new List<string>();
					if (!string.IsNullOrWhiteSpace(display.Name)) dParts.Add(display.Name);
					if (!string.IsNullOrWhiteSpace(display.Resolution)) dParts.Add(display.Resolution);
					if (!string.IsNullOrWhiteSpace(display.RefreshRate)) dParts.Add(display.RefreshRate);
					if (display.IsPrimary) dParts.Add("主显");
					if (dParts.Count > 0) displayParts.Add(string.Join(" ", dParts));
				}
				result.DisplayInfo = string.Join(" | ", displayParts);
			}
		}
		catch { }

		// 兜底：硬件信息读取失败时退回轻量监控（LibreHardwareMonitor）
		if (string.IsNullOrWhiteSpace(result.CpuName) || string.IsNullOrWhiteSpace(result.GpuName))
		{
			try
			{
				var monitor = LiteMonitorService.Instance;
				monitor.EnsureInit();
				var sample = monitor.Read();
				if (string.IsNullOrWhiteSpace(result.CpuName)) result.CpuName = sample.CpuName;
				if (string.IsNullOrWhiteSpace(result.GpuName)) result.GpuName = sample.GpuName;
			}
			catch { }
		}

		result.OsName = await HardwareInfoService.GetSystemInfoTextAsync();
		if (string.IsNullOrWhiteSpace(result.OsName)) result.OsName = GetOsName();
	}

	public static string BuildReportJson(PerformanceBenchmarkResult result, string? latencyHeatmapPath = null)
	{
		var lm = result.Cpu.LatencyMatrix;
		double[][]? latArray = null;
		if (lm != null)
		{
			latArray = new double[lm.CoreCount][];
			for (int i = 0; i < lm.CoreCount; i++)
			{
				latArray[i] = new double[lm.CoreCount];
				for (int j = 0; j < lm.CoreCount; j++)
				{
					latArray[i][j] = lm.Latencies[i, j];
				}
			}
		}
		return JsonSerializer.Serialize(new
		{
			testTime = result.TestTime.ToString("yyyy-MM-dd HH:mm:ss"),
			durationMode = result.DurationMode,
            inspection = true,
            recordId = result.RecordId,
            runStatus = result.RunStatus,
            completedStages = result.CompletedStages,
            requestedStages = result.RequestedStages,
            recordDirectory = result.RecordDirectory,
			totalDuration = result.TotalDuration.ToString("m\\mss\\s"),
			cpuName = result.CpuName,
			gpuName = result.GpuName,
			osName = result.OsName,
			motherboardName = result.MotherboardName,
			memoryInfo = result.MemoryInfo,
			diskInfo = result.DiskInfo,
			displayInfo = result.DisplayInfo,
			gamingScore = result.GamingScore,
			gamingGrade = result.GamingGrade,
			officeScore = result.OfficeScore,
			officeGrade = result.OfficeGrade,
			winScore = result.Win.FinalScore,
			winGrade = result.Win.Grade,
			winBestAvgMs = result.Win.BestAvgMs,
			cpu = new
			{
				singleCoreScore = result.Cpu.SingleCoreScore,
                rounds = result.Cpu.Rounds,
				singleCoreIterations = result.Cpu.SingleCoreIterations,
				multiCoreScore = result.Cpu.MultiCoreScore,
				multiCoreIterations = result.Cpu.MultiCoreIterations,
				latencyScore = result.Cpu.LatencyScore,
			grade = result.Cpu.Grade,
			totalScore = result.Cpu.TotalScore,
				latencyMatrix = (object?)(lm != null ? new
				{
					coreCount = lm.CoreCount,
					averageNs = lm.AverageNs,
					minNs = lm.MinNs,
					maxNs = lm.MaxNs,
					latencies = latArray,
					heatmapBase64 = latencyHeatmapPath != null && File.Exists(latencyHeatmapPath) ? Convert.ToBase64String(File.ReadAllBytes(latencyHeatmapPath)) : (string?)null
				} : null)
			},
			gpu = new
			{
				gpuName = result.Gpu.GpuName,
				gpuIndex = result.Gpu.GpuIndex,
				renderScore = result.Gpu.RenderScore,
				renderFps = result.Gpu.RenderFps,
				furMarkScore = result.Gpu.FurMarkScore,
				avgFps = result.Gpu.AvgFps,
				minFps = result.Gpu.MinFps,
				maxFps = result.Gpu.MaxFps,
                averageTemperatureC = result.Gpu.AverageTemperatureC,
                maximumTemperatureC = result.Gpu.MaximumTemperatureC,
                averagePowerW = result.Gpu.AveragePowerW,
                temperatureSampleCount = result.Gpu.TemperatureSampleCount,
                powerSampleCount = result.Gpu.PowerSampleCount,
                requestedSeconds = result.Gpu.RequestedSeconds,
                benchmarkSeconds = result.Gpu.BenchmarkSeconds,
                telemetryWarning = result.Gpu.TelemetryWarning,
				grade = result.Gpu.Grade,
				totalScore = result.Gpu.TotalScore,
				// 逐秒采样原始值（正式计分期间）：报告里的温度 / 功耗曲线只画这些真实读数。
				samples = result.Gpu.Samples.Select(s => new { s = s.Seconds, t = s.TemperatureC, p = s.PowerW }).ToArray()
			},
			memory = new
			{
				capacityScore = result.Memory.CapacityScore,
				totalCapacityGB = result.Memory.TotalCapacityGB
			},
			disk = new
			{
				seqReadScore = result.Disk.SeqReadScore,
				seqReadMBs = result.Disk.SeqReadMBs,
				seqWriteScore = result.Disk.SeqWriteScore,
				seqWriteMBs = result.Disk.SeqWriteMBs,
				random4KReadScore = result.Disk.Random4KReadScore,
				random4KReadIops = result.Disk.Random4KReadIops,
				random4KWriteScore = result.Disk.Random4KWriteScore,
				random4KWriteIops = result.Disk.Random4KWriteIops,
				tempScore = result.Disk.TempScore,
				temperature = result.Disk.Temperature
			},
			browser = new
			{
				totalScore = result.Browser.TotalScore,
				jsScore = result.Browser.JsScore,
				domScore = result.Browser.DomScore,
				cardScore = result.Browser.CardScore,
				cssScore = result.Browser.CssScore,
				layoutScore = result.Browser.LayoutScore,
				eventScore = result.Browser.EventScore
			},
			filename = "性能测试报告_" + result.TestTime.ToString("yyyyMMdd_HHmmss") + ".pdf",
			appVersion = "1.8.1-selfuse.1"
		});
	}

	private static int GpuNamePriority(string? name)
	{
		if (string.IsNullOrWhiteSpace(name)) return 4;
		if (name.Contains("NVIDIA", StringComparison.OrdinalIgnoreCase)) return 0;
		if (name.Contains("Radeon(TM) Graphics", StringComparison.OrdinalIgnoreCase)) return 2;
		if (name.Contains("AMD", StringComparison.OrdinalIgnoreCase)) return 0;
		if (name.Contains("Arc", StringComparison.OrdinalIgnoreCase)) return 1;
		if (name.Contains("Intel", StringComparison.OrdinalIgnoreCase)) return 3;
		return 4;
	}

	private static string PickBestGpuName(List<GpuDetail> gpus)
	{
		if (gpus.Count == 0) return "";
		var best = gpus[0];
		int bestPri = GpuNamePriority(best.Name);
		foreach (var gpu in gpus)
		{
			int pri = GpuNamePriority(gpu.Name);
			if (pri < bestPri)
			{
				bestPri = pri;
				best = gpu;
			}
		}
		return best.Name ?? "";
	}
}
