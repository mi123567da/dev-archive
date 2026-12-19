using System.Buffers.Binary;
using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32;

namespace TubaWinUi3.Services;

/// <summary>
/// AIDA64 自动打开「计算机 → 传感器」的纯逻辑部分（不碰 Win32 / 注册表 / 文件，供单元测试）。
/// </summary>
internal static class Aida64SensorNavigation
{
    /// <summary>
    /// 「传感器」在「计算机」下的序号（从 0 起）。2026-12-03 在 AIDA64 Business v7.65.7400（中文界面）实测：
    /// 系统概述(0) 计算机名称(1) DMI(2) IPMI(3) 超频(4) 电源管理(5) 便携式计算机(6) 传感器(7，最后一个)。
    /// 可用设置项 <c>Aida64SensorNodeIndex</c> 覆盖，以适配其他版本节点顺序变化。
    /// </summary>
    internal const int DefaultSensorNodeIndex = 7;

    internal const string RelativeExecutablePath = @"综合检测\AIDA64\aida64.exe";
    internal const string IniFileName = "aida64.ini";
    internal const string ProcessName = "aida64";
    internal const string MainWindowClass = "TAIDA64";
    internal const string DialogClass = "#32770";
    internal const string ListViewClass = "TListView";

    /// <summary>首选方案：启动前写 HKCU 注册表 + ini，AIDA64 自己就开在传感器页（2026-12-03 在 7.65.7400 实测成功）。</summary>
    internal const string RegistrySubKey = @"Software\FinalWire\AIDA64";
    internal const string LastPageValueName = "LastPage";
    internal const string SensorPageId = "I|Computer|Sensor";
    internal const string LayoutSection = "Layout", RememberLastPageKey = "RememberLastPage";
    internal const string GenericSection = "Generic", NetUpdateFreqKey = "NetUpdateFreq";

    /// <summary>左侧导航树的窗口类名：AIDA64 是 Delphi 程序，树是 <c>TTreeView</c>；兼容标准 <c>SysTreeView32</c>。</summary>
    internal static bool IsNavigationTreeClass(string? className) =>
        string.Equals(className, "TTreeView", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(className, "SysTreeView32", StringComparison.OrdinalIgnoreCase);

    /// <summary>右侧页面列表：Delphi <c>TListView</c>；兼容标准 <c>SysListView32</c>。</summary>
    internal static bool IsPageListClass(string? className) =>
        string.Equals(className, "TListView", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(className, "SysListView32", StringComparison.OrdinalIgnoreCase);

    internal static bool IsMainWindowClass(string? className) =>
        string.Equals(className, MainWindowClass, StringComparison.OrdinalIgnoreCase);

    /// <summary>启动画面等小窗口不算主窗口。</summary>
    internal static bool MeetsMainWindowSize(int width, int height) => width > 400 && height > 300;

    internal static bool IsUpdatePrompt(string? className, string? title) =>
        string.Equals(className, DialogClass, StringComparison.OrdinalIgnoreCase) &&
        !string.IsNullOrWhiteSpace(title) &&
        title.Contains("NetUpdate", StringComparison.OrdinalIgnoreCase);

    /// <summary>升级提示框的「否 / No」按钮（不下载更新，直接进入主界面）。</summary>
    internal static bool IsDeclineButton(string? text)
    {
        if (string.IsNullOrWhiteSpace(text)) return false;
        string t = text.Trim();
        return t.StartsWith("否", StringComparison.Ordinal) || t.StartsWith("&No", StringComparison.OrdinalIgnoreCase) ||
               t.StartsWith("No", StringComparison.OrdinalIgnoreCase);
    }

    internal static bool IsComputerNode(string? name)
    {
        string t = (name ?? "").Trim();
        return t is "计算机" or "電腦" || string.Equals(t, "Computer", StringComparison.OrdinalIgnoreCase);
    }

    internal static bool IsSensorNode(string? name)
    {
        string t = (name ?? "").Trim();
        return t is "传感器" or "感測器" || t.StartsWith("Sensor", StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>解析「传感器」节点序号：设置项为非负整数时采用，否则回到默认值。</summary>
    internal static int ResolveSensorNodeIndex(int? configured) =>
        configured is >= 0 and <= 200 ? configured.Value : DefaultSensorNodeIndex;

    /// <summary>
    /// 只读核对出当前页之后怎么办：已是传感器页 → 不做任何导航；确认不在传感器页 → 退回键盘导航兜底；
    /// 无法核对（通常是本程序权限低于 AIDA64，读取被 UIPI 拒绝）→ 静默跳过，不盲发按键。
    /// </summary>
    internal static bool ShouldUseKeyboardFallback(Aida64PageState state) => state == Aida64PageState.Other;

    /// <summary>
    /// 在便携目录中定位 aida64.exe：优先 <paramref name="toolsRoot"/>（ToolCatalog 解析的 Tools 根），
    /// 其次 <paramref name="baseDirectory"/>\Tools。
    /// </summary>
    internal static string? FindExecutable(string? toolsRoot, string? baseDirectory, Func<string, bool>? fileExists = null)
    {
        fileExists ??= File.Exists;
        var candidates = new List<string>();
        if (!string.IsNullOrWhiteSpace(toolsRoot)) candidates.Add(Path.Combine(toolsRoot, RelativeExecutablePath));
        if (!string.IsNullOrWhiteSpace(baseDirectory)) candidates.Add(Path.Combine(baseDirectory, "Tools", RelativeExecutablePath));
        return candidates.Distinct(StringComparer.OrdinalIgnoreCase).FirstOrDefault(fileExists);
    }

    /// <summary>
    /// 键盘导航序列（兜底方案）：Home 选中首个根节点「计算机」；Left×2 保证它处于收起状态（已展开时按 Right 会跳进子节点）；
    /// Right 展开；Down×N 移动到第 N 个子节点。
    /// </summary>
    internal static IReadOnlyList<ushort> BuildKeySequence(int sensorNodeIndex)
    {
        var keys = new List<ushort> { NativeKey.Home, NativeKey.Left, NativeKey.Left, NativeKey.Right };
        for (int i = 0; i < Math.Max(0, sensorNodeIndex); i++) keys.Add(NativeKey.Down);
        return keys;
    }
}

/// <summary>只读核对 AIDA64 当前页的结果。</summary>
internal enum Aida64PageState { Unknown, Sensor, Other }

/// <summary>
/// aida64.ini 的字节级编辑。aida64.ini 是 ANSI/GBK 编码（含非 ASCII 字节、无 BOM、CRLF、约 1.1 MB），
/// 不能用 File.ReadAllText / WriteAllText 重写——那会破坏编码。这里把每个字节当成一个 Latin1 字符处理，
/// 只改动目标键所在的那一行，其余字节原样保留。
/// </summary>
internal static class Aida64IniText
{
    private readonly struct Line
    {
        public Line(int start, int contentEnd, int end, string text) { Start = start; ContentEnd = contentEnd; End = end; Text = text; }
        public int Start { get; }      // 行首（含缩进）
        public int ContentEnd { get; } // 换行符前
        public int End { get; }       // 含换行符
        public string Text { get; }
    }

    internal static string DetectNewline(string text) => text.Contains("\r\n") ? "\r\n" : text.Contains('\n') ? "\n" : "\r\n";

    /// <summary>按行切分，换行符归属本行；空文本得到空列表；末尾无换行的残行也算一行。</summary>
    internal static List<(int Start, int ContentEnd, int End, string Text)> Split(string text)
    {
        var lines = new List<Line>();
        int i = 0, n = text.Length;
        while (i < n)
        {
            int j = i;
            while (j < n && text[j] != '\r' && text[j] != '\n') j++;
            int contentEnd = j, k = j;
            if (k < n && text[k] == '\r') k++;
            if (k < n && text[k] == '\n') k++;
            lines.Add(new Line(i, contentEnd, k, text[i..contentEnd]));
            i = k;
        }
        return lines.Select(l => (l.Start, l.ContentEnd, l.End, l.Text)).ToList();
    }

    /// <summary>去掉行首空白与 BOM：既认 U+FEFF 本身，也认 UTF-8 BOM 按 Latin1 逐字节读入后的「ï»¿」三个字符。</summary>
    internal static string TrimStartBom(string s)
    {
        string t = s.TrimStart();
        while (true)
        {
            if (t.StartsWith("\uFEFF", StringComparison.Ordinal)) t = t[1..].TrimStart();
            else if (t.StartsWith("\u00EF\u00BB\u00BF", StringComparison.Ordinal)) t = t[3..].TrimStart();
            else return t;
        }
    }

    /// <summary>节标题行 <c>[Section]</c> 返回节名；不是节标题、或节名为空（<c>[]</c>）时返回 null。</summary>
    internal static string? SectionOf(string lineText)
    {
        string t = TrimStartBom(lineText).TrimEnd();
        return t.Length >= 3 && t[0] == '[' && t[^1] == ']' ? t[1..^1].Trim() : null;
    }

    /// <summary><c>Key=Value</c> 形式的行（键不区分大小写，允许 = 两侧空白；注释行不算）。</summary>
    internal static bool IsKeyLine(string lineText, string key)
    {
        string t = TrimStartBom(lineText);
        if (t.Length <= key.Length || !string.Equals(t[..key.Length], key, StringComparison.OrdinalIgnoreCase)) return false;
        int i = key.Length;
        while (i < t.Length && (t[i] == ' ' || i < t.Length && t[i] == '\t')) i++;
        return i < t.Length && t[i] == '=';
    }

    /// <summary>
    /// 把 <paramref name="section"/> 节里的 <paramref name="key"/> 设为 <paramref name="value"/>：
    /// 键已存在 → 只替换该行「=」之后的内容（保留原缩进、键的原始大小写和换行符）；
    /// 节存在但键不存在 → 紧跟节标题后插入一行；节不存在 → 文件末尾追加。
    /// </summary>
    internal static byte[] SetIniValue(byte[] bytes, string section, string key, string value)
    {
        string text = Encoding.Latin1.GetString(bytes);
        var lines = Split(text);
        string nl = DetectNewline(text);
        var output = new StringBuilder(text.Length + 64);
        string? current = null;
        bool inSection = false, sectionFound = false, replaced = false, headerRecorded = false;
        int headerEnd = -1, pos = 0;
        foreach (var line in lines)
        {
            if (line.Start > pos) output.Append(text, pos, line.Start - pos);
            string? sectionName = SectionOf(line.Text);
            if (sectionName != null)
            {
                current = sectionName;
                inSection = string.Equals(sectionName, section, StringComparison.OrdinalIgnoreCase);
                output.Append(line.Text);
            }
            else if (inSection && IsKeyLine(line.Text, key))
            {
                sectionFound = true;
                string trimmed = TrimStartBom(line.Text);
                string leading = line.Text[..^trimmed.Length];
                output.Append(leading).Append(trimmed[..key.Length]).Append('=').Append(value);
                replaced = true;
            }
            else output.Append(line.Text);
            output.Append(text, line.ContentEnd, line.End - line.ContentEnd);
            pos = line.End;
            if (sectionName != null && inSection && !headerRecorded)
            {
                sectionFound = true; headerRecorded = true; headerEnd = output.Length;
            }
        }
        output.Append(text, pos, text.Length - pos);

        string entry = key + "=" + value + nl;
        if (replaced) return Encoding.Latin1.GetBytes(output.ToString());
        if (sectionFound) { output.Insert(headerEnd, entry); return Encoding.Latin1.GetBytes(output.ToString()); }
        if (text.Length > 0 && !EndsWithNewline(text)) output.Append(nl);
        output.Append('[').Append(section).Append(']').Append(nl).Append(entry);
        return Encoding.Latin1.GetBytes(output.ToString());

        static bool EndsWithNewline(string t) => t.EndsWith('\n') || t.EndsWith('\r');
    }
}

/// <summary>虚拟键码（Win32 VK_*）。</summary>
internal static class NativeKey
{
    internal const ushort Home = 0x24, Left = 0x25, Up = 0x26, Right = 0x27, Down = 0x28;
}

/// <summary>一次自动打开的结果（供日志与诊断）。</summary>
internal enum Aida64LaunchOutcome
{
    DisabledOrAlreadyRunning,
    ExecutableNotFound,
    ProcessStartedButWindowNotReady,
    NavigationBlockedByPrivilege,
    /// <summary>注册表 + ini 已写好，但本程序权限不足、无法只读核对当前页（此时键盘导航同样不可用，已跳过）。</summary>
    PageUnverified,
    /// <summary>键盘导航兜底之后仍不在传感器页。</summary>
    FallbackFailed,
    Success
}

/// <summary>
/// 首选方案的落地：启动前写注册表 <c>HKCU\Software\FinalWire\AIDA64\LastPage = I|Computer|Sensor</c>，
/// 并保证 aida64.ini <c>[Layout] RememberLastPage=1</c>、<c>[Generic] NetUpdateFreq=0</c>。
/// 注册表写入路径可注入，单测用临时子键运行，不碰真实键。
/// </summary>
internal static class Aida64StartupConfig
{
    internal static void WriteLastPage(RegistryKey hive, string subKeyPath, string value)
    {
        using var key = hive.CreateSubKey(subKeyPath, writable: true) ?? throw new IOException("无法打开注册表项 " + subKeyPath);
        key.SetValue(Aida64SensorNavigation.LastPageValueName, value, RegistryValueKind.String);
    }

    /// <summary>把两处配置写好；任何一步失败都只记日志，不向外抛。</summary>
    internal static void Apply(string aidaDirectory, bool writeIni, Action<string> log)
    {
        try
        {
            WriteLastPage(Registry.CurrentUser, Aida64SensorNavigation.RegistrySubKey, Aida64SensorNavigation.SensorPageId);
            log("注册表 " + Aida64SensorNavigation.RegistrySubKey + "\\" + Aida64SensorNavigation.LastPageValueName + " 已写为 " + Aida64SensorNavigation.SensorPageId);
        }
        catch (Exception ex) { log("写注册表 LastPage 失败（不影响启动）：" + ex.Message); }

        if (!writeIni) { log("AIDA64 已在运行，跳过 aida64.ini 改写（退出时会由它自己重写）。"); return; }
        try { EnsureIni(Path.Combine(aidaDirectory, Aida64SensorNavigation.IniFileName), log); }
        catch (Exception ex) { log("更新 aida64.ini 失败（不影响启动）：" + ex.Message); }
    }

    /// <summary>字节级改写 aida64.ini；已是目标值时不写盘。先写临时文件再替换，避免写一半留下残缺的 ini。</summary>
    internal static void EnsureIni(string iniPath, Action<string> log)
    {
        if (!File.Exists(iniPath)) { log("未找到 " + iniPath + "，跳过 ini。"); return; }
        byte[] original = File.ReadAllBytes(iniPath);
        byte[] updated = Aida64IniText.SetIniValue(original, Aida64SensorNavigation.LayoutSection, Aida64SensorNavigation.RememberLastPageKey, "1");
        updated = Aida64IniText.SetIniValue(updated, Aida64SensorNavigation.GenericSection, Aida64SensorNavigation.NetUpdateFreqKey, "0");
        if (updated.AsSpan().SequenceEqual(original))
        {
            log("aida64.ini 已是 [" + Aida64SensorNavigation.LayoutSection + "] " + Aida64SensorNavigation.RememberLastPageKey + "=1 / ["
                + Aida64SensorNavigation.GenericSection + "] " + Aida64SensorNavigation.NetUpdateFreqKey + "=0，无需改写。");
            return;
        }
        string temp = iniPath + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            File.WriteAllBytes(temp, updated);
            File.Move(temp, iniPath, overwrite: true);
        }
        finally { try { if (File.Exists(temp)) File.Delete(temp); } catch { } }
        log("aida64.ini 已更新：[" + Aida64SensorNavigation.LayoutSection + "] " + Aida64SensorNavigation.RememberLastPageKey + "=1，["
            + Aida64SensorNavigation.GenericSection + "] " + Aida64SensorNavigation.NetUpdateFreqKey + "=0（" + original.Length + " → " + updated.Length + " 字节）。");
    }
}

/// <summary>
/// 跨进程读写用的 32 位结构体。aida64.exe 是 32 位（WOW64）进程，指针 4 字节：
/// TVITEM = 40 字节、LVITEM = 60 字节，全部按小端手动排布，不依赖本进程的结构体对齐。
/// </summary>
internal static class Aida64RemoteStructs
{
    internal const int TvItem32Size = 40, LvItem32Size = 60, LvItemTextChars = 512, NodeTextBytes = 512;
    private const uint TVIF_TEXT = 1, LVIF_TEXT = 1;

    internal static byte[] BuildTvItem32(uint hItem, uint textBuffer, int cchTextMax)
    {
        var s = new byte[TvItem32Size];
        BinaryPrimitives.WriteUInt32LittleEndian(s.AsSpan(0, 4), TVIF_TEXT);   // mask
        BinaryPrimitives.WriteUInt32LittleEndian(s.AsSpan(4, 4), hItem);        // hItem
        BinaryPrimitives.WriteUInt32LittleEndian(s.AsSpan(16, 4), textBuffer);  // pszText
        BinaryPrimitives.WriteUInt32LittleEndian(s.AsSpan(20, 4), (uint)cchTextMax); // cchTextMax
        return s;
    }

    internal static byte[] BuildLvItem32(int item, int subItem, uint textBuffer, int cchTextMax)
    {
        var s = new byte[LvItem32Size];
        BinaryPrimitives.WriteUInt32LittleEndian(s.AsSpan(0, 4), LVIF_TEXT);            // mask
        BinaryPrimitives.WriteUInt32LittleEndian(s.AsSpan(4, 4), (uint)item);          // iItem
        BinaryPrimitives.WriteUInt32LittleEndian(s.AsSpan(8, 4), (uint)subItem);        // iSubItem
        BinaryPrimitives.WriteUInt32LittleEndian(s.AsSpan(20, 4), textBuffer);          // pszText
        BinaryPrimitives.WriteUInt32LittleEndian(s.AsSpan(24, 4), (uint)cchTextMax);    // cchTextMax
        return s;
    }

    /// <summary>UTF-16 文本缓冲读回后按首个 '\0' 截断。</summary>
    internal static string ReadUtf16Z(byte[] bytes)
    {
        string s = Encoding.Unicode.GetString(bytes);
        int z = s.IndexOf('\0');
        return z >= 0 ? s[..z] : s;
    }

    /// <summary>ANSI 文本缓冲读回后按首个 0 字节截断，再按目标进程的 ANSI 代码页解码（中文系统为 GBK 936）。</summary>
    internal static string DecodeAnsiZ(byte[] bytes, int codePage)
    {
        int z = Array.IndexOf(bytes, (byte)0);
        if (z < 0) z = bytes.Length;
        try { Encoding.RegisterProvider(CodePagesEncodingProvider.Instance); } catch { }
        try { return Encoding.GetEncoding(codePage).GetString(bytes, 0, z); }
        catch { return Encoding.Latin1.GetString(bytes, 0, z); }
    }

    internal static int SystemAnsiCodePage
    {
        get { try { return CultureInfo.CurrentCulture.TextInfo.ANSICodePage; } catch { return 936; } }
    }
}

/// <summary>
/// 自用验机模式下，主窗口启动就绪后自动拉起便携目录里的 AIDA64 并停在「计算机 → 传感器」页。
/// 首选方案（不碰 AIDA64 界面）：启动前写注册表 LastPage + ini RememberLastPage=1，AIDA64 自己开在传感器页。
/// 启动后用只读的 Win32 消息核对当前页（TVM_GETNEXTITEM / TVM_GETITEMA / LVM_GETITEMTEXTW，32 位结构体）；
/// 确认不在传感器页时才退回键盘导航兜底。只读核对与键盘导航都要求本程序与 AIDA64 同等权限，
/// 权限不足时静默跳过、只记日志，绝不影响主程序。
/// 只在 <c>SelfUseInspection</c> 开启时触发，每个进程只触发一次；全程后台执行，不阻塞、不抛异常。
/// </summary>
internal static class Aida64AutoLaunchService
{
    private static int _started;

    /// <summary>后台触发一次：拉起 AIDA64（已在运行则复用）并停到传感器页。</summary>
    public static void TryLaunchSensorViewInBackground()
    {
        bool enabled;
        try { enabled = AppSettings.GetBool("SelfUseInspection", false); }
        catch (Exception) { return; }
        if (!enabled) return;
        if (Interlocked.Exchange(ref _started, 1) != 0) return;
        _ = Task.Run(async () =>
        {
            try { Log((await LaunchAndOpenSensorAsync().ConfigureAwait(false)).ToString()); }
            catch (Exception ex) { Log("失败：" + ex.Message); }
        });
    }

    /// <summary>执行完整流程并返回结果。每个步骤都独立容错，任何失败都不会向外抛出。</summary>
    internal static async Task<Aida64LaunchOutcome> LaunchAndOpenSensorAsync()
    {
        string? exe;
        try { exe = Aida64SensorNavigation.FindExecutable(ToolCatalog.ToolsRoot, AppContext.BaseDirectory); }
        catch (Exception) { exe = Aida64SensorNavigation.FindExecutable(null, AppContext.BaseDirectory); }
        if (exe is null) return Aida64LaunchOutcome.ExecutableNotFound;

        // 方案 A：启动前写注册表 LastPage + aida64.ini（RememberLastPage=1、NetUpdateFreq=0）。
        bool needStart = FindProcesses().Count == 0;
        Aida64StartupConfig.Apply(Path.GetDirectoryName(exe)!, writeIni: needStart, Log);
        if (needStart)
        {
            try
            {
                using Process? started = Process.Start(new ProcessStartInfo(exe) { WorkingDirectory = Path.GetDirectoryName(exe)!, UseShellExecute = true });
                if (started is null) Log("Process.Start 未返回进程对象，改为按进程名轮询。");
            }
            catch (Exception ex) { Log("启动 aida64.exe 失败：" + ex.Message); return Aida64LaunchOutcome.ProcessStartedButWindowNotReady; }
        }
        else Log("AIDA64 已在运行，直接复用。");

        // 轮询等待主窗口就绪：主窗口 + 导航树存在 + 没有挡路的升级提示框，最多约 20 秒。
        IntPtr main = IntPtr.Zero, tree = IntPtr.Zero;
        int processId = 0;
        var deadline = DateTime.UtcNow.AddSeconds(20);
        while (DateTime.UtcNow < deadline)
        {
            var processes = FindProcesses();
            if (processes.Count == 0) { await Task.Delay(500).ConfigureAwait(false); continue; }
            DismissUpdatePrompt(processes);
            (main, tree, processId) = FindMainWindow(processes);
            if (main != IntPtr.Zero && tree != IntPtr.Zero) break;
            await Task.Delay(500).ConfigureAwait(false);
        }
        if (main == IntPtr.Zero || tree == IntPtr.Zero) return Aida64LaunchOutcome.ProcessStartedButWindowNotReady;

        // 升级提示框关闭后主窗口可能停留在隐藏状态，这里确保它正常显示在屏幕上。
        if (!Native.IsWindowVisible(main) || Native.IsIconic(main)) Native.ShowWindow(main, Native.SW_RESTORE);

        // 只读核对当前页：已是传感器页就什么都不做。
        await Task.Delay(1000).ConfigureAwait(false);
        var state = Aida64PageProbe.Read(main, tree, processId, Log);
        if (state == Aida64PageState.Other)
        {
            await Task.Delay(1500).ConfigureAwait(false);
            state = Aida64PageProbe.Read(main, tree, processId, Log);
        }
        if (state == Aida64PageState.Sensor)
        {
            Log("AIDA64 已直接打开在「传感器」页（注册表 + ini 方案），未发送任何按键。");
            Native.SetForegroundWindow(main);
            return Aida64LaunchOutcome.Success;
        }
        if (!Aida64SensorNavigation.ShouldUseKeyboardFallback(state))
        {
            Log("无法只读核对 AIDA64 当前页（读取被系统拒绝，通常是本程序权限低于 AIDA64）；注册表与 ini 已写好，跳过键盘导航。");
            Native.SetForegroundWindow(main);
            return Aida64LaunchOutcome.PageUnverified;
        }

        // 兜底：确认不在传感器页，才用键盘导航。
        Log("AIDA64 当前不在传感器页，退回键盘导航兜底。");
        int index;
        try { index = Aida64SensorNavigation.ResolveSensorNodeIndex(AppSettings.GetInt("Aida64SensorNodeIndex", Aida64SensorNavigation.DefaultSensorNodeIndex)); }
        catch (Exception) { index = Aida64SensorNavigation.DefaultSensorNodeIndex; }
        if (!NavigateToSensor(main, tree, index)) return Aida64LaunchOutcome.NavigationBlockedByPrivilege;
        Thread.Sleep(1000);
        state = Aida64PageProbe.Read(main, tree, processId, Log);
        if (state == Aida64PageState.Other)
        {
            Log("键盘导航后仍未停在传感器页；可在设置中调整 Aida64SensorNodeIndex 后重试，无需重新编译。");
            return Aida64LaunchOutcome.FallbackFailed;
        }
        Native.SetForegroundWindow(main);
        return Aida64LaunchOutcome.Success;
    }

    private static List<Process> FindProcesses() =>
        [.. Process.GetProcessesByName(Aida64SensorNavigation.ProcessName).Where(p => { try { return !p.HasExited; } catch { return false; } })];

    /// <summary>
    /// 关闭启动时的 NetUpdate 升级提示框（模态，会让主窗口处于禁用状态）。第一轮尝试点「否 / No」，
    /// 若下一轮轮询时它仍在，则改发 WM_CLOSE。不下载任何东西。（ini 里 NetUpdateFreq=0 后通常不会弹，此处留作防御。）
    /// </summary>
    private static readonly HashSet<IntPtr> _updatePromptsClicked = [];

    private static void DismissUpdatePrompt(List<Process> processes)
    {
        var pids = processes.Select(p => { try { return p.Id; } catch { return 0; } }).ToHashSet();
        foreach (IntPtr dialog in Native.FindTopLevelWindows((hwnd, cls, title) =>
                     pids.Contains(Native.GetWindowProcessId(hwnd)) && Aida64SensorNavigation.IsUpdatePrompt(cls, title)).ToArray())
        {
            bool alreadyClicked;
            lock (_updatePromptsClicked) alreadyClicked = !_updatePromptsClicked.Add(dialog);
            IntPtr decline = alreadyClicked ? IntPtr.Zero
                : Native.FindChildWindows(dialog, (_, cls, text) => cls == "Button" && Aida64SensorNavigation.IsDeclineButton(text)).FirstOrDefault();
            if (decline != IntPtr.Zero) Native.SendMessage(decline, Native.BM_CLICK, IntPtr.Zero, IntPtr.Zero);
            else Native.PostMessage(dialog, Native.WM_CLOSE, IntPtr.Zero, IntPtr.Zero);
        }
    }

    /// <summary>
    /// 在 aida64 进程里找主窗口（类名 TAIDA64，宽&gt;400、高&gt;300）及其左侧导航树
    /// （可见的 TTreeView / SysTreeView32 里 X 最小的那个；AIDA64 里还有若干隐藏的树控件）。
    /// </summary>
    private static (IntPtr Main, IntPtr Tree, int ProcessId) FindMainWindow(List<Process> processes)
    {
        var pids = processes.Select(p => { try { return p.Id; } catch { return 0; } }).ToHashSet();
        var mains = Native.FindTopLevelWindows((hwnd, cls, _) =>
        {
            if (!pids.Contains(Native.GetWindowProcessId(hwnd)) || !Aida64SensorNavigation.IsMainWindowClass(cls)) return false;
            Native.GetWindowRect(hwnd, out var rect);
            return Aida64SensorNavigation.MeetsMainWindowSize(rect.Right - rect.Left, rect.Bottom - rect.Top);
        });
        foreach (IntPtr main in mains)
        {
            if (!Native.IsWindowEnabled(main)) continue; // 被模态框挡住时先不算就绪
            IntPtr tree = Native.LeftmostVisibleChild(main, Aida64SensorNavigation.IsNavigationTreeClass);
            if (tree != IntPtr.Zero) return (main, tree, Native.GetWindowProcessId(main));
        }
        return (IntPtr.Zero, IntPtr.Zero, 0);
    }

    /// <summary>聚焦导航树并按键：Home → Left×2 → Right → Down×N。</summary>
    private static bool NavigateToSensor(IntPtr main, IntPtr tree, int sensorNodeIndex)
    {
        Native.ShowWindow(main, Native.SW_SHOW);
        Native.SetForegroundWindow(main);
        uint targetThread = Native.GetWindowThreadProcessId(tree, out _);
        uint ownThread = Native.GetCurrentThreadId();
        bool attached = targetThread != 0 && ownThread != 0 && Native.AttachThreadInput(ownThread, targetThread, true);
        try
        {
            Native.BringWindowToTop(main);
            Native.SetForegroundWindow(main);
            Native.SetFocus(tree);
            Thread.Sleep(200);
            // UIPI：本进程权限低于 AIDA64（它以最高权限运行）时 SetFocus 会被系统静默拦掉，这里如实识别出来。
            if (Native.GetFocus() != tree) { Log("无法聚焦 AIDA64 导航树：本程序权限低于 AIDA64（需以管理员身份运行），键盘导航已跳过。"); return false; }
        }
        finally { if (attached) Native.AttachThreadInput(ownThread, targetThread, false); }

        IReadOnlyList<ushort> keys = Aida64SensorNavigation.BuildKeySequence(sensorNodeIndex);
        for (int i = 0; i < keys.Count; i++)
        {
            Native.PressKey(keys[i]);
            // Right 展开、第一个 Down（进入“系统概述”，右页加载较重）之后多等一会，避免按键被吞。
            int delay = i <= 3 ? 800 : i == 4 ? 900 : 300;
            Thread.Sleep(delay);
        }
        Thread.Sleep(400);
        return true;
    }

    private static void Log(string message)
    {
        string line = "[Aida64AutoLaunch] " + message;
        Debug.WriteLine(line);
        try { LogService.Info(LogService.App, line); } catch { }
    }
}

/// <summary>
/// 只读核对 AIDA64 当前是不是「传感器」页。不改任何界面状态（不展开、不选中、不发键），
/// 只用 7.65 上实测可用的消息：TVM_GETNEXTITEM(TVGN_CARET) 取当前选中节点、TVM_GETITEMA 读节点文字（GBK）、
/// LVM_GETITEMCOUNT / LVM_GETITEMTEXTW 读右侧列表。结构体必须按 32 位布局（见 <see cref="Aida64RemoteStructs"/>）。
/// </summary>
internal static class Aida64PageProbe
{
    internal const uint TVM_GETNEXTITEM = 0x110A, TVM_GETITEMA = 0x110C, LVM_GETITEMCOUNT = 0x1004, LVM_GETITEMTEXTW = 0x1073;
    internal const int TVGN_CARET = 9;

    internal static Aida64PageState Read(IntPtr main, IntPtr tree, int processId, Action<string> log)
    {
        try
        {
            IntPtr hp = Native.OpenProcess(Native.PROCESS_VM_OPERATION | Native.PROCESS_VM_READ | Native.PROCESS_VM_WRITE | Native.PROCESS_QUERY_INFORMATION, false, (uint)processId);
            if (hp == IntPtr.Zero)
            {
                log("OpenProcess(" + processId + ") 失败，错误 " + Marshal.GetLastWin32Error() + "。");
                return Aida64PageState.Unknown;
            }
            try
            {
                // 1) 右侧当前可见的页面列表：传感器页首行是「传感器」且行数很多（实测 39 行）。
                IntPtr list = Native.LeftmostVisibleChild(main, Aida64SensorNavigation.IsPageListClass);
                if (list != IntPtr.Zero)
                {
                    int count = Native.SendMessageResult(list, LVM_GETITEMCOUNT, IntPtr.Zero, IntPtr.Zero, out _);
                    if (count > 10)
                    {
                        string first = ReadListItemText(hp, list, 0, 0);
                        if (!string.IsNullOrWhiteSpace(first))
                        {
                            bool sensor = Aida64SensorNavigation.IsSensorNode(first);
                            log("右侧列表 " + count + " 行，首行「" + first + "」→ " + (sensor ? "传感器页" : "非传感器页") + "。");
                            return sensor ? Aida64PageState.Sensor : Aida64PageState.Other;
                        }
                    }
                    else log("右侧列表 " + count + " 行，暂不足以判断。");
                }
                // 2) 列表读不到时，看导航树当前选中节点。
                int result = 0;
                long caret = (long)Native.SendMessageTimeout(tree, TVM_GETNEXTITEM, (IntPtr)TVGN_CARET, IntPtr.Zero, out result);
                if (result != 0)
                {
                    string? name = ReadNodeText(hp, tree, (uint)result);
                    if (!string.IsNullOrWhiteSpace(name))
                    {
                        bool sensor = Aida64SensorNavigation.IsSensorNode(name);
                        log("导航树当前节点「" + name + "」→ " + (sensor ? "传感器页" : "非传感器页") + "。");
                        return sensor ? Aida64PageState.Sensor : Aida64PageState.Other;
                    }
                }
                log("当前页无法读出（消息被拒绝或尚未就绪）。");
                return Aida64PageState.Unknown;
            }
            finally { Native.CloseHandle(hp); }
        }
        catch (Exception ex) { log("核对页面时出错（已忽略）：" + ex.Message); return Aida64PageState.Unknown; }
    }

    private static string? ReadNodeText(IntPtr hp, IntPtr tree, uint item)
    {
        using var mem = RemoteMemory.Allocate(hp, Aida64RemoteStructs.TvItem32Size + Aida64RemoteStructs.NodeTextBytes);
        uint textBuffer = (uint)(mem.Address + Aida64RemoteStructs.TvItem32Size);
        mem.Write(0, Aida64RemoteStructs.BuildTvItem32(item, textBuffer, Aida64RemoteStructs.NodeTextBytes / 2));
        mem.Zero(Aida64RemoteStructs.TvItem32Size, Aida64RemoteStructs.NodeTextBytes);
        int result;
        Native.SendMessageTimeout(tree, TVM_GETITEMA, IntPtr.Zero, (IntPtr)mem.Address, out result);
        if (result == 0) return null;
        byte[] raw = mem.Read(Aida64RemoteStructs.TvItem32Size, Aida64RemoteStructs.NodeTextBytes);
        return Aida64RemoteStructs.DecodeAnsiZ(raw, Aida64RemoteStructs.SystemAnsiCodePage);
    }

    private static string? ReadListItemText(IntPtr hp, IntPtr list, int item, int subItem)
    {
        int textBytes = Aida64RemoteStructs.LvItemTextChars * 2;
        using var mem = RemoteMemory.Allocate(hp, Aida64RemoteStructs.LvItem32Size + textBytes);
        uint textBuffer = (uint)(mem.Address + Aida64RemoteStructs.LvItem32Size);
        mem.Write(0, Aida64RemoteStructs.BuildLvItem32(item, subItem, textBuffer, Aida64RemoteStructs.LvItemTextChars));
        mem.Zero(Aida64RemoteStructs.LvItem32Size, textBytes);
        int result;
        Native.SendMessageTimeout(list, LVM_GETITEMTEXTW, (IntPtr)item, (IntPtr)mem.Address, out result);
        if (!Native.LastMessageDelivered || result <= 0) return null;
        return Aida64RemoteStructs.ReadUtf16Z(mem.Read(Aida64RemoteStructs.LvItem32Size, textBytes));
    }
}

/// <summary>在目标进程里分配的一小块内存（32 位地址），用完即释放。</summary>
internal sealed class RemoteMemory : IDisposable
{
    private readonly IntPtr _process;
    internal IntPtr Address { get; }
    internal int Size { get; }

    private RemoteMemory(IntPtr process, IntPtr address, int size) { _process = process; Address = address; Size = size; }

    internal static RemoteMemory Allocate(IntPtr process, int size)
    {
        IntPtr address = Native.VirtualAllocEx(process, IntPtr.Zero, (uint)size, Native.MEM_COMMIT | Native.MEM_RESERVE, Native.PAGE_READWRITE);
        if (address == IntPtr.Zero) throw new InvalidOperationException("VirtualAllocEx 失败，错误 " + Marshal.GetLastWin32Error());
        return new RemoteMemory(process, address, size);
    }

    internal void Write(int offset, byte[] data)
    {
        if (!Native.WriteProcessMemory(_process, Address + offset, data, (uint)data.Length, out _)) throw new InvalidOperationException("WriteProcessMemory 失败，错误 " + Marshal.GetLastWin32Error());
    }

    internal void Zero(int offset, int count) => Write(offset, new byte[count]);

    internal byte[] Read(int offset, int count)
    {
        var buffer = new byte[count];
        if (!Native.ReadProcessMemory(_process, Address + offset, buffer, (uint)count, out _)) throw new InvalidOperationException("ReadProcessMemory 失败，错误 " + Marshal.GetLastWin32Error());
        return buffer;
    }

    public void Dispose() => Native.VirtualFreeEx(_process, Address, 0, Native.MEM_RELEASE);
}

/// <summary>本服务用到的 user32 / kernel32 子集。</summary>
internal static class Native
{
    internal const uint WM_CLOSE = 0x0010, BM_CLICK = 0x00F5;
    internal const int SW_SHOW = 5, SW_RESTORE = 9;
    internal const uint PROCESS_VM_OPERATION = 0x0008, PROCESS_VM_READ = 0x0010, PROCESS_VM_WRITE = 0x0020, PROCESS_QUERY_INFORMATION = 0x0400;
    internal const uint MEM_COMMIT = 0x1000, MEM_RESERVE = 0x2000, MEM_RELEASE = 0x8000, PAGE_READWRITE = 0x04;

    private delegate bool EnumWindowsProc(IntPtr hwnd, IntPtr lParam);

    [StructLayout(LayoutKind.Sequential)]
    private struct RECT { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct INPUT { public uint type; public INPUTUNION u; }

    [StructLayout(LayoutKind.Explicit)]
    private struct INPUTUNION { [FieldOffset(0)] public KEYBDINPUT ki; [FieldOffset(0)] public MOUSEINPUT mi; }

    [StructLayout(LayoutKind.Sequential)]
    private struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }

    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);
    [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr parent, EnumWindowsProc callback, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] internal static extern int GetClassName(IntPtr hwnd, StringBuilder buffer, int max);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] internal static extern int GetWindowText(IntPtr hwnd, StringBuilder buffer, int max);
    [DllImport("user32.dll")] internal static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint processId);
    [DllImport("user32.dll", EntryPoint = "GetWindowRect")] private static extern bool GetWindowRectNative(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] internal static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] internal static extern bool IsWindowEnabled(IntPtr hwnd);
    [DllImport("user32.dll")] internal static extern bool IsIconic(IntPtr hwnd);
    [DllImport("user32.dll")] internal static extern bool ShowWindow(IntPtr hwnd, int command);
    [DllImport("user32.dll")] internal static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("user32.dll")] internal static extern bool BringWindowToTop(IntPtr hwnd);
    [DllImport("user32.dll")] internal static extern IntPtr SetFocus(IntPtr hwnd);
    [DllImport("user32.dll")] internal static extern IntPtr GetFocus();
    [DllImport("user32.dll")] internal static extern bool AttachThreadInput(uint ownThread, uint targetThread, bool attach);
    [DllImport("kernel32.dll")] internal static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] internal static extern bool PostMessage(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] internal static extern IntPtr SendMessage(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", SetLastError = true)] private static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out int result);
    [DllImport("user32.dll", SetLastError = true)] private static extern uint SendInput(uint count, INPUT[] inputs, int size);
    [DllImport("kernel32.dll", SetLastError = true)] internal static extern IntPtr OpenProcess(uint access, bool inherit, uint processId);
    [DllImport("kernel32.dll", SetLastError = true)] internal static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll", SetLastError = true)] internal static extern IntPtr VirtualAllocEx(IntPtr process, IntPtr address, uint size, uint type, uint protect);
    [DllImport("kernel32.dll", SetLastError = true)] internal static extern bool VirtualFreeEx(IntPtr process, IntPtr address, uint size, uint type);
    [DllImport("kernel32.dll", SetLastError = true)] internal static extern bool WriteProcessMemory(IntPtr process, IntPtr address, byte[] buffer, uint size, out IntPtr written);
    [DllImport("kernel32.dll", SetLastError = true)] internal static extern bool ReadProcessMemory(IntPtr process, IntPtr address, [Out] byte[] buffer, uint size, out IntPtr read);

    /// <summary>最近一次 <see cref="SendMessageTimeout"/> 是否送达（目标挂起 / 被 UIPI 拒绝时为 false）。</summary>
    [ThreadStatic] private static bool _lastDelivered;
    internal static bool LastMessageDelivered => _lastDelivered;

    internal static int GetWindowProcessId(IntPtr hwnd) { GetWindowThreadProcessId(hwnd, out uint pid); return (int)pid; }
    internal static void GetWindowRect(IntPtr hwnd, out (int Left, int Top, int Right, int Bottom) rect)
    { GetWindowRectNative(hwnd, out RECT r); rect = (r.Left, r.Top, r.Right, r.Bottom); }

    internal static IntPtr[] FindTopLevelWindows(Func<IntPtr, string, string, bool> predicate)
    {
        var result = new List<IntPtr>();
        EnumWindows((hwnd, _) => { if (predicate(hwnd, ClassOf(hwnd), TextOf(hwnd))) result.Add(hwnd); return true; }, IntPtr.Zero);
        return [.. result];
    }

    internal static IntPtr[] FindChildWindows(IntPtr parent, Func<IntPtr, string, string, bool> predicate)
    {
        var result = new List<IntPtr>();
        EnumChildWindows(parent, (hwnd, _) => { if (predicate(hwnd, ClassOf(hwnd), TextOf(hwnd))) result.Add(hwnd); return true; }, IntPtr.Zero);
        return [.. result];
    }

    /// <summary>子窗口里「可见且类名匹配」的 X 最小者（AIDA64 的左侧导航树 / 当前页列表都满足）。</summary>
    internal static IntPtr LeftmostVisibleChild(IntPtr parent, Func<string?, bool> classMatches)
    {
        IntPtr best = IntPtr.Zero; int minX = int.MaxValue;
        foreach (IntPtr child in FindChildWindows(parent, (hwnd, cls, _) => Native.IsWindowVisible(hwnd) && classMatches(cls)))
        {
            GetWindowRect(child, out var rect);
            if (rect.Left < minX) { minX = rect.Left; best = child; }
        }
        return best;
    }

    /// <summary>阻塞式消息，带超时：目标挂起时不卡死本程序。</summary>
    internal static IntPtr SendMessageTimeout(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam, out int result)
    {
        const uint SMTO_ABORTIFHUNG = 0x0002;
        IntPtr ok = SendMessageTimeout(hwnd, message, wParam, lParam, SMTO_ABORTIFHUNG, 3000, out result);
        _lastDelivered = ok != IntPtr.Zero;
        return ok;
    }

    internal static int SendMessageResult(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam, out int result)
    {
        SendMessageTimeout(hwnd, message, wParam, lParam, out result);
        return result;
    }

    private static string ClassOf(IntPtr hwnd) { var sb = new StringBuilder(256); GetClassName(hwnd, sb, sb.Capacity); return sb.ToString(); }
    private static string TextOf(IntPtr hwnd) { var sb = new StringBuilder(512); GetWindowText(hwnd, sb, sb.Capacity); return sb.ToString(); }

    /// <summary>发送一次按键（按下 + 抬起）。被 UIPI 拦截时 SendInput 返回 0，由调用方的焦点检查兜底。</summary>
    internal static void PressKey(ushort virtualKey)
    {
        var input = new INPUT
        {
            type = 1 /* INPUT_KEYBOARD */,
            u = new INPUTUNION { ki = new KEYBDINPUT { wVk = virtualKey, dwFlags = 0 } }
        };
        SendInput(1, [input], Marshal.SizeOf<INPUT>());
        input.u.ki.dwFlags = 2 /* KEYEVENTF_KEYUP */;
        SendInput(1, [input], Marshal.SizeOf<INPUT>());
    }
}
