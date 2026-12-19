using System.Security.Cryptography;
using System.Text.Json;
using TubaWinUi3.Models;

namespace TubaWinUi3.Services;

internal static class InspectionStorage
{
    internal const string PendingLocal = "PendingLocal", PendingUsb = "PendingUsb", Complete = "Complete";
    internal static string StagingRoot => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TubaWinUi3", "SelfUseInspection", "Pending");
    private static string PendingFile => Path.Combine(StagingRoot, "pending.json");
    internal static bool IsPending(PerformanceBenchmarkResult r) => r.StorageStage is PendingLocal or PendingUsb;
    internal static PerformanceBenchmarkResult Clone(PerformanceBenchmarkResult r) => JsonSerializer.Deserialize<PerformanceBenchmarkResult>(JsonSerializer.Serialize(r))!;

    internal static void SavePending(PerformanceBenchmarkResult r, string? file = null) => InspectionArchive.WriteText(file ?? PendingFile, JsonSerializer.Serialize(r));
    internal static PerformanceBenchmarkResult? LoadPending(string? file = null)
    {
        file ??= PendingFile;
        if (!File.Exists(file)) return null;
        var r = JsonSerializer.Deserialize<PerformanceBenchmarkResult>(File.ReadAllText(file));
        if (r == null || !IsPending(r) || !Directory.Exists(r.RecordDirectory)) return null;
        return r;
    }
    internal static void ClearPending(PerformanceBenchmarkResult r)
    {
        var pending = LoadPending();
        if (pending?.RecordId == r.RecordId && pending?.TestTime == r.TestTime) File.Delete(PendingFile);
    }

    private static readonly string AppRoot = Path.GetDirectoryName(Path.TrimEndingDirectorySeparator(AppContext.BaseDirectory))!;
    internal static string PortableDataFolder => Path.Combine(AppRoot, "验机数据");

    internal static string EnsurePortableDataFolder()
    {
        string root = Path.GetPathRoot(AppRoot)!;
        var drive = new DriveInfo(root);
        if (!drive.IsReady || drive.DriveType != DriveType.Removable || !File.Exists(Path.Combine(AppRoot, "自用验机.exe")))
            throw new IOException("启动验机软件的 U 盘不可用。请接回原 U 盘后重试。");
        RejectLink(AppRoot);
        Directory.CreateDirectory(PortableDataFolder);
        RejectLink(PortableDataFolder);
        return PortableDataFolder;
    }

    internal static PerformanceBenchmarkResult SaveToPortable(PerformanceBenchmarkResult pending)
    {
        string destination = EnsurePortableDataFolder();
        string id = pending.RecordId;
        if (!string.IsNullOrWhiteSpace(id) && id is not ("." or "..") && id.IndexOfAny(Path.GetInvalidFileNameChars()) < 0)
        {
            string published = Path.Combine(destination, id);
            if (Directory.Exists(published))
            {
                var existing = ReadFolder(published).FirstOrDefault(record => record.RecordDirectory.Equals(published, StringComparison.OrdinalIgnoreCase)
                    && record.StorageStage == Complete && record.RecordId == id && record.TestTime == pending.TestTime
                    && record.DeviceKey == pending.DeviceKey);
                if (existing != null) return existing;
            }
        }
        return CopyRecord(pending, destination, usb: true);
    }

    /// <summary>Copy and verify raw files before publishing a new directory. Never overwrite an archive.</summary>
    internal static PerformanceBenchmarkResult CopyRecord(PerformanceBenchmarkResult original, string destinationRoot, bool usb)
    {
        if (!Path.IsPathFullyQualified(original.RecordDirectory) || !Path.IsPathFullyQualified(destinationRoot)) throw new IOException("请选择完整的记录和保存路径。");
        string source = Path.TrimEndingDirectorySeparator(Path.GetFullPath(original.RecordDirectory));
        string targetRoot = Path.TrimEndingDirectorySeparator(Path.GetFullPath(destinationRoot));
        if (!Directory.Exists(source)) throw new DirectoryNotFoundException("原始记录找不到，未复制。");
        if (targetRoot.Equals(source, StringComparison.OrdinalIgnoreCase) || targetRoot.StartsWith(source + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            throw new IOException("保存位置不能位于本次原始记录文件夹内。");
        string id = string.IsNullOrWhiteSpace(original.RecordId) ? Path.GetFileName(source) : original.RecordId;
        if (id is "." or ".." || id.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 || string.IsNullOrWhiteSpace(id)) throw new IOException("记录编号无效。");
        Directory.CreateDirectory(targetRoot);
        RejectLink(targetRoot);
        string destination = Path.Combine(targetRoot, id);
        if (Directory.Exists(destination) || File.Exists(destination)) destination += "_" + Guid.NewGuid().ToString("N")[..8];
        string temporary = Path.Combine(targetRoot, "." + id + ".copying-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temporary);
        try
        {
            CopyTree(source, temporary);
            var saved = Clone(original);
            saved.RecordId = id;
            saved.RecordDirectory = destination;
            saved.Cpu.RecordDirectory = Relocate(saved.Cpu.RecordDirectory, source, destination);
            saved.Gpu.RecordDirectory = Relocate(saved.Gpu.RecordDirectory, source, destination);
            saved.StorageStage = usb ? Complete : PendingUsb;
            if (usb) saved.UsbRecordDirectory = destination;
            else saved.LocalRecordDirectory = destination;
            InspectionArchive.Save(saved, temporary);
            Directory.Move(temporary, destination);
            return saved;
        }
        catch
        {
            // Only this uniquely created sibling can be removed. A failed transfer never removes source data.
            if (Directory.Exists(temporary) && Path.GetDirectoryName(temporary) == targetRoot) Directory.Delete(temporary, true);
            throw;
        }
    }

    private static string Relocate(string path, string source, string destination)
        => !string.IsNullOrEmpty(path) && (path.Equals(source, StringComparison.OrdinalIgnoreCase) || path.StartsWith(source + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            ? destination + path[source.Length..] : path;
    private static void RejectLink(string path)
    {
        if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0) throw new IOException("记录目录包含链接，未执行复制。");
    }
    private static void CopyTree(string source, string destination)
    {
        RejectLink(source);
        foreach (string file in Directory.EnumerateFiles(source))
        {
            RejectLink(file);
            string target = Path.Combine(destination, Path.GetFileName(file));
            File.Copy(file, target, overwrite: false);
            using var a = File.OpenRead(file); using var b = File.OpenRead(target);
            if (!SHA256.HashData(a).SequenceEqual(SHA256.HashData(b))) throw new IOException("复制后的数据校验失败，原文件仍保留。");
        }
        foreach (string directory in Directory.EnumerateDirectories(source))
        {
            RejectLink(directory);
            string target = Path.Combine(destination, Path.GetFileName(directory));
            Directory.CreateDirectory(target); CopyTree(directory, target);
        }
    }

    internal static void RemoveStagingCopy(string path)
    {
        string full = Path.GetFullPath(path).TrimEnd(Path.DirectorySeparatorChar);
        if (!string.Equals(Path.GetDirectoryName(full), StagingRoot, StringComparison.OrdinalIgnoreCase) || !Directory.Exists(full)) return;
        RejectLink(full);
        Directory.Delete(full, true);
    }

    internal static List<PerformanceBenchmarkResult> ReadFolder(string folder)
    {
        if (!Directory.Exists(folder)) throw new DirectoryNotFoundException("数据文件夹不存在。");
        RejectLink(folder);
        var paths = new List<string> { Path.Combine(folder, "result.json") };
        foreach (string dir in Directory.EnumerateDirectories(folder).Take(1000))
            if (!Path.GetFileName(dir).StartsWith('.') && (File.GetAttributes(dir) & FileAttributes.ReparsePoint) == 0) paths.Add(Path.Combine(dir, "result.json"));
        var results = new List<PerformanceBenchmarkResult>();
        foreach (string path in paths)
        {
            try
            {
                if (!File.Exists(path) || new FileInfo(path).Length > 10_000_000) continue;
                var r = JsonSerializer.Deserialize<PerformanceBenchmarkResult>(File.ReadAllText(path));
                if (r == null || r.Cpu == null || r.Gpu == null || r.Cpu.Rounds == null || r.CompletedStages == null || r.Memory == null || r.Disk == null || r.Browser == null || r.Win == null || IsPending(r) || r.TestTime == default) continue;
                string old = r.RecordDirectory;
                r.RecordDirectory = Path.GetDirectoryName(Path.GetFullPath(path))!;
                if (string.IsNullOrWhiteSpace(r.RecordId)) r.RecordId = Path.GetFileName(r.RecordDirectory);
                r.Cpu.RecordDirectory = Relocate(r.Cpu.RecordDirectory, old, r.RecordDirectory);
                r.Gpu.RecordDirectory = Relocate(r.Gpu.RecordDirectory, old, r.RecordDirectory);
                results.Add(r);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException or ArgumentException) { }
        }
        return results;
    }

    internal static List<PerformanceBenchmarkResult> AvailableRecords()
    {
        var list = PerformanceBenchmarkService.LoadHistory().Where(r => !IsPending(r)).ToList();
        foreach (string folder in new[] { Path.Combine(ConfigManager.GetDataDir(), "InspectionRecords"), Path.Combine(Path.GetPathRoot(AppContext.BaseDirectory)!, "数据"), PortableDataFolder })
            try { list.AddRange(ReadFolder(folder)); } catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException) { }
        return list.GroupBy(r => string.IsNullOrWhiteSpace(r.RecordId) ? (string.IsNullOrWhiteSpace(r.RecordDirectory) ? r.TestTime.ToString("O") + "|" + r.DeviceKey : Path.GetFileName(r.RecordDirectory)) : r.RecordId)
            .Select(g => g.Last()).OrderBy(r => r.TestTime).ToList();
    }
}
