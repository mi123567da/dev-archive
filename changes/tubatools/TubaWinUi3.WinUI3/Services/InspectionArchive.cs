using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.Win32;
using TubaWinUi3.Models;

namespace TubaWinUi3.Services;

internal static class InspectionArchive
{
    internal static string CreateRunDirectory()
    {
        string dir = Path.Combine(InspectionStorage.StagingRoot, DateTime.Now.ToString("yyyyMMdd_HHmmss") + "_" + Guid.NewGuid().ToString("N")[..8]);
        Directory.CreateDirectory(dir);
        return dir;
    }

    internal static string DeviceKey()
    {
        try
        {
            string? guid = Registry.GetValue(@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Cryptography", "MachineGuid", null) as string;
            return string.IsNullOrEmpty(guid) ? "" : Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes("self-use-inspection|" + guid)));
        }
        catch { return ""; } // No reliable device identity means no automatic before/after comparison.
    }

    internal static void WriteText(string path, string text)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        string temp = path + ".new";
        using (var stream = new FileStream(temp, FileMode.Create, FileAccess.Write, FileShare.None))
        {
            byte[] bytes = Encoding.UTF8.GetBytes(text);
            stream.Write(bytes); stream.Flush(flushToDisk: true);
        }
        File.Move(temp, path, overwrite: true);
    }

    internal static void Save(PerformanceBenchmarkResult result, string? outputDirectory = null)
    {
        if (string.IsNullOrWhiteSpace(result.RecordDirectory)) throw new InvalidOperationException("本次记录目录未创建。");
        string directory = outputDirectory ?? result.RecordDirectory;
        WriteText(Path.Combine(directory, "result.json"), JsonSerializer.Serialize(result, new JsonSerializerOptions { WriteIndented = true }));
        string json = PerformanceBenchmarkService.BuildReportJson(result);
        WriteText(Path.Combine(directory, "report-data.json"), json);
        WriteText(Path.Combine(directory, "report.html"), InspectionReportHtml.BuildRecord(result));
        static string Number(double? value) => value?.ToString("0.####", CultureInfo.InvariantCulture) ?? "";
        string csv = "metric,value,unit,status\r\n"
            + $"CPU-Z single,{Number(result.CompletedStages.Contains(0) ? result.Cpu.SingleCoreIterations : null)},points,{(result.CompletedStages.Contains(0) ? "measured" : "not measured")}\r\n"
            + $"CPU-Z multi,{Number(result.CompletedStages.Contains(0) ? result.Cpu.MultiCoreIterations : null)},points,{(result.CompletedStages.Contains(0) ? "measured" : "not measured")}\r\n"
            + $"GPU average FPS,{Number(result.CompletedStages.Contains(4) ? result.Gpu.AvgFps : null)},FPS,{(result.CompletedStages.Contains(4) ? "measured" : "not measured")}\r\n"
            + $"GPU average temperature,{Number(result.Gpu.AverageTemperatureC)},C,{(result.Gpu.AverageTemperatureC.HasValue ? "measured" : "unavailable")}\r\n"
            + $"GPU peak temperature,{Number(result.Gpu.MaximumTemperatureC)},C,{(result.Gpu.MaximumTemperatureC.HasValue ? "measured" : "unavailable")}\r\n"
            + $"GPU average power,{Number(result.Gpu.AveragePowerW)},W,{(result.Gpu.AveragePowerW.HasValue ? "measured" : "unavailable")}\r\n";
        WriteText(Path.Combine(directory, "summary.csv"), csv);
    }
}
