using System;
using System.ComponentModel;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Threading;
using Microsoft.Win32.SafeHandles;

namespace InspectionLite;

internal static class ToolPath
{
    internal static string Hash(string value)
    {
        using var sha = SHA256.Create();
        return BitConverter.ToString(sha.ComputeHash(Encoding.UTF8.GetBytes(value))).Replace("-", "");
    }
    internal static string Prepare(string target)
    {
        target = Path.GetFullPath(target).TrimEnd('\\');
        if (target.All(c => c < 128)) return target;
        string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "InspectionLite", "tool-paths");
        if (root.Any(c => c >= 128))
        {
            root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "InspectionLite", Hash(WindowsIdentity.GetCurrent().User.Value));
            Directory.CreateDirectory(root);
            var security = new System.Security.AccessControl.DirectorySecurity();
            security.SetAccessRuleProtection(true, false);
            security.AddAccessRule(new System.Security.AccessControl.FileSystemAccessRule(WindowsIdentity.GetCurrent().User,
                System.Security.AccessControl.FileSystemRights.FullControl,
                System.Security.AccessControl.InheritanceFlags.ContainerInherit | System.Security.AccessControl.InheritanceFlags.ObjectInherit,
                System.Security.AccessControl.PropagationFlags.None, System.Security.AccessControl.AccessControlType.Allow));
            Directory.SetAccessControl(root, security);
        }
        Directory.CreateDirectory(root);
        string id = Hash(target.ToUpperInvariant()), alias = Path.Combine(root, id), marker = alias + ".target";
        using var gate = new Mutex(false, "Local\\InspectionLite-" + id);
        bool acquired;
        try { acquired = gate.WaitOne(10000); } catch (AbandonedMutexException) { acquired = true; }
        if (!acquired) throw new IOException("工具目录正在准备，请稍后重试。");
        try
        {
            if (Directory.Exists(alias))
            {
                if ((File.GetAttributes(alias) & FileAttributes.ReparsePoint) == 0 || !File.Exists(marker) || File.ReadAllText(marker) != target)
                    throw new IOException("工具兼容入口已被其他内容占用。");
                return alias;
            }
            Directory.CreateDirectory(alias);
            try { CreateJunction(alias, target); }
            catch { Directory.Delete(alias); throw; }
            File.WriteAllText(marker, target, Encoding.UTF8);
            return alias;
        }
        finally { gate.ReleaseMutex(); }
    }

    // Reused from FurMarkLaunchPath in the full edition; no shell command interpolation.
    private static void CreateJunction(string alias, string target)
    {
        var substitute = Encoding.Unicode.GetBytes(@"\??\" + target);
        var print = Encoding.Unicode.GetBytes(target);
        using var stream = new MemoryStream();
        using var writer = new BinaryWriter(stream);
        writer.Write(0xA0000003u);
        writer.Write(checked((ushort)(8 + substitute.Length + 2 + print.Length + 2)));
        writer.Write((ushort)0); writer.Write((ushort)0); writer.Write(checked((ushort)substitute.Length));
        writer.Write(checked((ushort)(substitute.Length + 2))); writer.Write(checked((ushort)print.Length));
        writer.Write(substitute); writer.Write((ushort)0); writer.Write(print); writer.Write((ushort)0);
        byte[] buffer = stream.ToArray();
        using var handle = CreateFileW(alias, 0x40000000, 0, IntPtr.Zero, 3, 0x02200000, IntPtr.Zero);
        if (handle.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
        if (!DeviceIoControl(handle, 0x000900A4, buffer, buffer.Length, IntPtr.Zero, 0, out int _, IntPtr.Zero))
            throw new Win32Exception(Marshal.GetLastWin32Error());
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true, ExactSpelling = true)]
    private static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security, uint creation, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool DeviceIoControl(SafeFileHandle handle, uint code, byte[] input, int inputSize, IntPtr output, int outputSize, out int returned, IntPtr overlapped);
}
