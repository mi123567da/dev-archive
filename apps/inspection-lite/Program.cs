using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using TubaWinUi3.Models;
using TubaWinUi3.Services;

namespace InspectionLite;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Length == 6 && args[0] == "--export-jpg")
        {
            try
            {
                var before = RecordStore.ReadOne(Path.Combine(args[1], "result.json")); var after = RecordStore.ReadOne(Path.Combine(args[2], "result.json"));
                ComparisonImage.SaveJpeg(args[4], before, after, args[3] == "cleaning");
                File.WriteAllText(args[5], new JavaScriptSerializer().Serialize(new { success = true, image = args[4], loadStarted = false })); return 0;
            }
            catch (Exception ex) { File.WriteAllText(args[5], new JavaScriptSerializer().Serialize(new { success = false, error = ex.ToString() })); return 1; }
        }
        if ((args.Length == 3 && args[0] == "--verify") || (args.Length == 4 && args[0] == "--verify-copy"))
        {
            string outputPath = args[args.Length - 1];
            try
            {
                var record = Verify(args[1], outputPath);
                if (args[0] == "--verify-copy")
                {
                    string saved = Engine.CopyArchive(record, args[2]);
                    File.WriteAllText(outputPath, new JavaScriptSerializer().Serialize(new { success = true, saved, raw_copy_verified = true }));
                }
                return 0;
            }
            catch (Exception ex) { File.WriteAllText(outputPath, new JavaScriptSerializer().Serialize(new { success = false, error = ex.ToString() })); return 1; }
        }
        if (args.Length == 4 && args[0] == "--verify-comparisons") return ComparisonChecks.Run(args[1], args[2], args[3]);
        Application.EnableVisualStyles(); Application.SetCompatibleTextRenderingDefault(false);
        if (args.Length == 4 && args[0] == "--verify-ui") return UiChecks.Run(args[1], args[2], args[3]);
        if (args.Length == 4 && args[0] == "--show-comparison")
        {
            try { Application.Run(new ComparisonForm(args[3] == "cleaning", null, new[] { RecordStore.ReadOne(Path.Combine(args[1], "result.json")), RecordStore.ReadOne(Path.Combine(args[2], "result.json")) })); return 0; }
            catch (Exception ex) { MessageBox.Show(ex.Message, "无法读取对比记录"); return 1; }
        }
        if (args.Length == 2 && args[0] == "--show-record") { Application.Run(new MainForm(false, "", Verify(args[1], null))); return 0; }
        bool run = args.Contains("--run"); string output = "";
        int index = Array.IndexOf(args, "--result"); if (index >= 0 && index + 1 < args.Length) output = args[index + 1];
        Application.Run(new MainForm(run, output)); return 0;
    }
    private static LiteRecord Verify(string folder, string output)
    {
        var serializer = new JavaScriptSerializer { MaxJsonLength = 8000000 };
        var expected = serializer.Deserialize<Dictionary<string, object>>(File.ReadAllText(Path.Combine(folder, "result.json")));
        var eCpu = (Dictionary<string, object>)expected["Cpu"]; var eGpu = (Dictionary<string, object>)expected["Gpu"];
        var cpu = new CpuBenchmarkResult();
        var paths = Directory.GetFiles(Path.Combine(folder, "CPU-Z"), "*.txt", SearchOption.AllDirectories).OrderBy(p => p).ToArray();
        var rounds = new List<CpuInspectionRound>();
        foreach (string path in paths)
        {
            try { rounds.Add(InspectionMeasurements.ParseCpu(File.ReadAllText(path), rounds.Count + 1)); } catch (InvalidDataException) { }
        }
        InspectionMeasurements.ApplyCpuRounds(cpu, rounds);
        var gpu = new GpuBenchmarkResult { RequestedSeconds = Convert.ToInt32(eGpu["RequestedSeconds"], CultureInfo.InvariantCulture) };
        string log = File.ReadAllText(Path.Combine(folder, "GPU", "furmark.log"));
        InspectionMeasurements.ApplyFurMarkSummary(gpu, log, Convert.ToString(eGpu["GpuName"]));
        InspectionMeasurements.ApplyGpuCsv(gpu, File.ReadAllText(Path.Combine(folder, "GPU", "gpu.csv")), InspectionMeasurements.ParseBenchmarkStartFrame(log));
        void Equal(double? actual, object wanted)
        {
            if (wanted == null) { if (actual.HasValue) throw new Exception("Missing value was replaced by a value"); return; }
            if (!actual.HasValue || Math.Abs(actual.Value - Convert.ToDouble(wanted, CultureInfo.InvariantCulture)) > 0.000001) throw new Exception("Raw calculation does not match archived measurement");
        }
        Equal(cpu.SingleCoreIterations, eCpu["SingleCoreIterations"]); Equal(cpu.MultiCoreIterations, eCpu["MultiCoreIterations"]);
        Equal(gpu.AvgFps, eGpu["AvgFps"]); Equal(gpu.AverageTemperatureC, eGpu["AverageTemperatureC"]); Equal(gpu.AveragePowerW, eGpu["AveragePowerW"]);
        bool malformedRejected = false;
        try { InspectionMeasurements.ParseCpu("NaN,100", 1); } catch (InvalidDataException) { malformedRejected = true; }
        if (!malformedRejected) throw new Exception("Malformed CPU data accepted");
        var unavailable = new GpuBenchmarkResult { GpuName = gpu.GpuName };
        InspectionMeasurements.ApplyGpuCsv(unavailable, "", null);
        if (unavailable.AveragePowerW.HasValue || unavailable.AverageTemperatureC.HasValue) throw new Exception("Missing sensors invented");
        if (output != null) {
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(output)));
        File.WriteAllText(output, serializer.Serialize(new { success = true, cpu_single = cpu.SingleCoreIterations, cpu_multi = cpu.MultiCoreIterations,
            gpu_fps = gpu.AvgFps, gpu_temperature = gpu.AverageTemperatureC, gpu_power = gpu.AveragePowerW, valid_samples = gpu.TemperatureSampleCount,
            malformed_cpu_rejected = true, missing_sensors_remain_null = true, framework = Environment.Version.ToString() }));
        }
        cpu.ToolVersion = Convert.ToString(eCpu["ToolVersion"]); cpu.RecordDirectory = Path.Combine(folder, "CPU-Z");
        cpu.SingleCoreScore = Math.Max(0, (int)(cpu.SingleCoreIterations / 728.0 * 100)); cpu.MultiCoreScore = Math.Max(0, (int)(cpu.MultiCoreIterations / 8351.0 * 100));
        gpu.ToolVersion = Convert.ToString(eGpu["ToolVersion"]); gpu.RecordDirectory = Path.Combine(folder, "GPU"); gpu.RenderScore = (int)(gpu.FurMarkScore / 4000.0 * 100);
        TimeSpan total; TimeSpan.TryParse(Convert.ToString(expected["TotalDuration"]), CultureInfo.InvariantCulture, out total);
        return new LiteRecord { RecordId = Convert.ToString(expected["RecordId"]), RecordDirectory = folder, DeviceKey = Convert.ToString(expected["DeviceKey"]),
            CpuName = Convert.ToString(expected["CpuName"]), GpuName = gpu.GpuName, Cpu = cpu, Gpu = gpu, TotalDuration = total,
            TestTime = DateTime.Parse(Convert.ToString(expected["TestTime"]), CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind) };
    }
}
