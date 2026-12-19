using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using Microsoft.Win32;

namespace InspectionLite;

internal static class CompanionTools
{
    internal static string Open()
    {
        string drive = Path.GetPathRoot(Engine.BaseDir);
        string aida = Path.Combine(drive, "图吧验机自用版", "src", "Tools", "综合检测", "AIDA64", "aida64.exe");
        string gpuZ = Path.Combine(drive, "图吧工具箱202507", "tools", "显卡工具", "GPUZ", "GPU-Z.exe");
        return string.Join(" · ", new[] {
            Start("aida64", "AIDA64", aida, () => PrepareSensors(aida)),
            Start("GPU-Z", "GPU-Z", gpuZ, null)
        });
    }

    private static string Start(string processName, string label, string path, Action prepare)
    {
        try
        {
            var running = Process.GetProcessesByName(processName);
            try { if (running.Length > 0) return label + " 已打开"; }
            finally { foreach (var process in running) process.Dispose(); }
            if (!File.Exists(path)) return "未找到 " + label;
            prepare?.Invoke();
            using var started = Process.Start(new ProcessStartInfo(path) {
                WorkingDirectory = Path.GetDirectoryName(path), UseShellExecute = true
            });
            return started == null ? label + " 未启动" : label + " 已启动";
        }
        catch (Exception ex)
        {
            Debug.WriteLine(label + "：" + ex.Message);
            return label + " 未启动";
        }
    }

    private static void PrepareSensors(string path)
    {
        var version = FileVersionInfo.GetVersionInfo(path);
        if (version.FileMajorPart != 7 || version.FileMinorPart != 65 || version.FileBuildPart != 7400)
            throw new InvalidDataException("AIDA64 版本与指定的 7.65.7400 不符。");
        string ini = Path.Combine(Path.GetDirectoryName(path), "aida64.ini");
        if (!File.ReadLines(ini).Any(line => line.Trim().Equals("RememberLastPage=1", StringComparison.OrdinalIgnoreCase)))
            throw new InvalidDataException("随盘 AIDA64 未启用记住页面。");
        using var key = Registry.CurrentUser.CreateSubKey(@"Software\FinalWire\AIDA64");
        key.SetValue("LastPage", "I|Computer|Sensor", RegistryValueKind.String);
    }
}
