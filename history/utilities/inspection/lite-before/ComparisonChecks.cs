using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;
using TubaWinUi3.Models;

namespace InspectionLite;

// Offline regression checks. All variants stay in memory or in the explicitly selected evidence folder.
internal static class ComparisonChecks
{
    internal static int Run(string firstFolder, string secondFolder, string output)
    {
        var checks = new List<object>();
        var json = new JavaScriptSerializer { MaxJsonLength = 8000000 };
        var passed = new List<string>();
        void Check(string name, bool condition) { if (!condition) throw new Exception(name); passed.Add(name); }
        try
        {
            var a = RecordStore.ReadOne(Path.Combine(firstFolder, "result.json"));
            var b = RecordStore.ReadOne(Path.Combine(secondFolder, "result.json"));
            Check("real records complete", Comparison.Validate(a) == null && Comparison.Validate(b) == null);
            Check("real records compatible", Comparison.CanCompare(a, b));
            var clean = Comparison.Compare(a, b, true);
            var machines = Comparison.Compare(a, b, false);
            Check("real cleaning comparison allowed", clean.Allowed);
            Check("real machine comparison has four scored metrics and power reference", machines.Allowed && machines.Rows.Count == 4 && machines.Power != null);
            Check("real cleaning rows obey directions", clean.Rows.All(r => r.Improved == true && (r.Key != "cpu-single" || r.Percent > 3)));
            Check("power never marked as improvement", clean.Power.Improved == null && !clean.Rows.Any(r => r.Key == "gpu-power"));
            Check("temperature uses degrees", machines.Rows.Single(r => r.Key == "gpu-temperature").Change.Contains("℃") && !machines.Rows.Single(r => r.Key == "gpu-temperature").Change.Contains("%"));
            Check("real record deduplication", RecordStore.Distinct(new[] { a, b, a }).Count == 2);
            Check("same record rejected", !Comparison.Compare(a, a, true).Allowed && !Comparison.Compare(a, a, false).Allowed);
            Check("reverse time rejected for cleaning", !Comparison.Compare(b, a, true).Allowed);
            Check("reverse time allowed for machines", Comparison.Compare(b, a, false).Allowed);
            LiteRecord Fresh() => RecordStore.ReadOne(Path.Combine(secondFolder, "result.json"));
            void Rejected(string name, Action<LiteRecord> mutate) { var r = Fresh(); mutate(r); Check(name, !Comparison.Compare(a, r, true).Allowed); }
            Rejected("device mismatch rejected", r => r.DeviceKey += "X");
            Rejected("missing device key rejected", r => r.DeviceKey = "");
            Rejected("CPU mismatch rejected", r => r.CpuName += " X");
            Rejected("GPU mismatch rejected", r => { r.GpuName += " X"; r.Gpu.GpuName = r.GpuName; });
            Rejected("GPU identity inconsistency rejected", r => r.GpuName += " X");
            Rejected("CPU tool mismatch rejected", r => r.Cpu.ToolVersion += "X");
            Rejected("GPU tool mismatch rejected", r => r.Gpu.ToolVersion += "X");
            Rejected("resolution mismatch rejected", r => r.Gpu.Width = 1280);
            Rejected("height mismatch rejected", r => r.Gpu.Height = 720);
            Rejected("API mismatch rejected", r => r.Gpu.Demo = "furmark-gl");
            Rejected("duration mismatch rejected", r => { r.Gpu.RequestedSeconds = 180; r.Gpu.BenchmarkSeconds = 180; });
            Rejected("incomplete CPU rounds rejected", r => r.Cpu.Rounds.RemoveAt(0));
            Rejected("duplicate CPU rounds rejected", r => r.Cpu.Rounds[0].Round = 2);
            Rejected("partial run rejected", r => r.RunStatus = "PartialFailure");
            Rejected("pending save rejected", r => r.StorageStage = "PendingUsb");
            Rejected("failed stage rejected", r => r.FailedStages.Add(4));
            Rejected("missing GPU stage rejected", r => r.CompletedStages.Remove(4));
            Rejected("incomplete GPU duration rejected", r => r.Gpu.BenchmarkSeconds = 8);
            Rejected("invalid FPS rejected", r => r.Gpu.AvgFps = double.NaN);
            Rejected("invalid CPU score rejected", r => r.Cpu.SingleCoreIterations = double.PositiveInfinity);
            Rejected("inconsistent CPU mean rejected", r => r.Cpu.SingleCoreIterations += 1);
            Rejected("missing tool version rejected", r => r.Cpu.ToolVersion = "");
            var equalTime = Fresh(); equalTime.TestTime = a.TestTime;
            Check("equal timestamp rejected", !Comparison.Compare(a, equalTime, true).Allowed);
            var cross = Fresh(); cross.DeviceKey += "OTHER"; cross.CpuName = "Other CPU"; cross.GpuName = cross.Gpu.GpuName = "Other GPU"; cross.Gpu.Width = 1280;
            Check("different machine and parameters allowed in machine mode", Comparison.Compare(a, cross, false).Allowed);
            void SetCpu(LiteRecord r, double single, double multi)
            { r.Cpu.SingleCoreIterations = single; r.Cpu.MultiCoreIterations = multi; foreach (var round in r.Cpu.Rounds) { round.SingleCore = single; round.MultiCore = multi; } }
            var first = Fresh(); first.RecordId = "qa-before"; SetCpu(first, 100, 1000); first.Gpu.AvgFps = 100; first.Gpu.AverageTemperatureC = 80;
            var second = Fresh(); second.RecordId = "qa-after"; second.TestTime = first.TestTime.AddHours(1); SetCpu(second, 103, 900); second.Gpu.AvgFps = 90; second.Gpu.AverageTemperatureC = 85;
            var threshold = Comparison.Compare(first, second, true);
            Check("exactly 3 percent excluded and regressions excluded", threshold.Allowed && threshold.Rows.Count == 0);
            SetCpu(second, 103.001, 1100); second.Gpu.AvgFps = 101; second.Gpu.AverageTemperatureC = 78;
            var improvement = Comparison.Compare(first, second, true);
            Check("over 3 percent and performance gains included", improvement.Rows.Count == 4);
            Check("temperature decrease formatted", improvement.Rows.Single(r => r.Key == "gpu-temperature").Change == "降低 2.0 ℃");
            second.Gpu.AverageTemperatureC = null; second.Gpu.AveragePowerW = null;
            var missing = Comparison.Compare(first, second, false);
            Check("missing telemetry not fabricated", missing.Rows.Single(r => r.Key == "gpu-temperature").After == null && missing.Power.After == null && missing.Power.Change == "未获取完整数据");
            Check("missing temperature excluded for cleaning", !Comparison.Compare(first, second, true).Rows.Any(r => r.Key == "gpu-temperature"));
            string html = Comparison.Html(a, b, true);
            Check("mobile HTML viewport", html.Contains("name='viewport'") && html.Contains("max-width:620px"));
            Check("customer report avoids filtering terminology", !html.Contains("仅显示改善") && !html.Contains("筛选") && !html.Contains("正向"));
            Check("report contains hardware and parameters", html.Contains(a.CpuName) && html.Contains(a.Gpu.Width.ToString()) && html.Contains("FurMark"));
            var injection = Fresh(); injection.CpuName = "<script>alert(1)</script>";
            Check("report escapes metadata", !Comparison.Html(a, injection, false).Contains("<script>alert"));
            bool blocked = false;
            try { Comparison.Export(Path.Combine(a.RecordDirectory, "qa-should-not-write.html"), a, b, true); } catch (IOException) { blocked = true; }
            Check("cannot overwrite source archives with report", blocked);
            var warnings = new List<string>(); var imported = RecordStore.ReadFolder(Path.GetDirectoryName(firstFolder), warnings);
            Check("folder import finds real records", imported.Any(r => r.RecordId == a.RecordId));
            string outputDir = Path.GetDirectoryName(Path.GetFullPath(output)); Directory.CreateDirectory(outputDir);
            string fixtures = Path.Combine(outputDir, "import-fixtures"); Directory.CreateDirectory(fixtures);
            foreach (string field in new[] { "Width", "RequestedSeconds", "BenchmarkSeconds", "ToolVersion", "AvgFps" })
            {
                var data = json.Deserialize<Dictionary<string, object>>(File.ReadAllText(Path.Combine(firstFolder, "result.json"))); ((Dictionary<string, object>)data["Gpu"]).Remove(field);
                string dir = Path.Combine(fixtures, "missing-" + field); Directory.CreateDirectory(dir); File.WriteAllText(Path.Combine(dir, "result.json"), json.Serialize(data));
                bool rejected = false; try { RecordStore.ReadOne(Path.Combine(dir, "result.json")); } catch (InvalidDataException) { rejected = true; }
                Check("missing GPU " + field + " not defaulted", rejected);
            }
            string malformed = Path.Combine(fixtures, "malformed"); Directory.CreateDirectory(malformed); File.WriteAllText(Path.Combine(malformed, "result.json"), "{broken");
            string valid = Path.Combine(fixtures, "valid"); Directory.CreateDirectory(valid); File.WriteAllText(Path.Combine(valid, "result.json"), File.ReadAllText(Path.Combine(firstFolder, "result.json")));
            var mixedWarnings = new List<string>(); var mixed = RecordStore.ReadFolder(fixtures, mixedWarnings);
            Check("mixed valid and corrupt folder imports valid record", mixed.Count == 1 && mixedWarnings.Count == 6);
            Comparison.Export(Path.Combine(outputDir, "真实数据-清灰对比验证.html"), a, b, true);
            Comparison.Export(Path.Combine(outputDir, "真实数据-机型对比验证.html"), a, b, false);
            string images = Path.Combine(outputDir, "jpg-checks-" + Guid.NewGuid().ToString("N").Substring(0, 8)); Directory.CreateDirectory(images);
            foreach (bool cleaning in new[] { true, false })
            {
                string imageFile = Path.Combine(images, cleaning ? "cleaning.jpg" : "machines.jpg");
                ComparisonImage.SaveJpeg(imageFile, a, b, cleaning);
                using var picture = Image.FromFile(imageFile);
                Check("valid full JPEG " + cleaning, picture.RawFormat.Guid == ImageFormat.Jpeg.Guid && picture.Width == 1600 && picture.Height > 600);
            }
            bool imageBlocked = false;
            try { ComparisonImage.SaveJpeg(Path.Combine(a.RecordDirectory, "qa-must-not-write.jpg"), a, b, false); } catch (IOException) { imageBlocked = true; }
            Check("JPEG cannot overwrite raw archive", imageBlocked && !File.Exists(Path.Combine(a.RecordDirectory, "qa-must-not-write.jpg")));
            string existingImage = Path.Combine(images, "machines.jpg"); byte[] originalImage = File.ReadAllBytes(existingImage);
            bool overwriteBlocked = false; try { ComparisonImage.SaveJpeg(existingImage, a, b, false); } catch (IOException) { overwriteBlocked = true; }
            Check("JPEG existing file preserved", overwriteBlocked && originalImage.SequenceEqual(File.ReadAllBytes(existingImage)));
            bool reverseBlocked = false; string reverseImage = Path.Combine(images, "reverse.jpg");
            try { ComparisonImage.SaveJpeg(reverseImage, b, a, true); } catch (InvalidDataException) { reverseBlocked = true; }
            Check("JPEG obeys cleaning time validation", reverseBlocked && !File.Exists(reverseImage));
            var verbose = Fresh(); verbose.RecordId = "image-long-text"; verbose.CpuName = string.Concat(Enumerable.Repeat(a.CpuName + " ", 12));
            string longImage = Path.Combine(images, "long-metadata.jpg"); ComparisonImage.SaveJpeg(longImage, a, verbose, false);
            using (var baselinePicture = Image.FromFile(existingImage)) using (var longPicture = Image.FromFile(longImage))
                Check("JPEG expands for long device text", longPicture.Height > baselinePicture.Height && longPicture.Width == baselinePicture.Width);
            Check("JPEG export leaves no temporary files", !Directory.GetFiles(images, "*.tmp").Any());
            File.WriteAllText(output, json.Serialize(new { success = true, passed = passed.Count, checks = passed, sourceA = firstFolder, sourceB = secondFolder,
                actual = new { cleaningRows = clean.Rows.Select(r => new { key = r.Key, before = r.Before, after = r.After, change = r.Change }).ToArray(), machineRows = machines.Rows.Count, powerReferenceOnly = true }, loadStarted = false }));
            return 0;
        }
        catch (Exception ex) { File.WriteAllText(output, json.Serialize(new { success = false, passed = passed.Count, checks = passed, error = ex.ToString() })); return 1; }
    }
}
