using System.Buffers.Binary;
using System.Text;
using Microsoft.Win32;
using TubaWinUi3.Services;

namespace TubaWinUi3.Tests;

/// <summary>AIDA64 自动打开传感器页的纯逻辑测试：节点名匹配、窗口识别、路径查找、按键序列。</summary>
public sealed class Aida64AutoLaunchTests
{
    [Theory]
    [InlineData("计算机")]
    [InlineData("Computer")]
    [InlineData(" computer ")]
    [InlineData("電腦")]
    public void ComputerNode_MatchesChineseAndEnglishNames(string name) => Assert.True(Aida64SensorNavigation.IsComputerNode(name));

    [Theory]
    [InlineData("主板")]
    [InlineData("操作系统")]
    [InlineData("")]
    [InlineData(null)]
    public void ComputerNode_RejectsOtherNodes(string? name) => Assert.False(Aida64SensorNavigation.IsComputerNode(name));

    [Theory]
    [InlineData("传感器")]
    [InlineData("Sensor")]
    [InlineData("sensor")]
    [InlineData("感測器")]
    public void SensorNode_MatchesChineseAndEnglishNames(string name) => Assert.True(Aida64SensorNavigation.IsSensorNode(name));

    [Theory]
    [InlineData("系统概述")]
    [InlineData("便携式计算机")]
    [InlineData(null)]
    public void SensorNode_RejectsOtherNodes(string? name) => Assert.False(Aida64SensorNavigation.IsSensorNode(name));

    [Fact]
    public void WindowRecognition_UsesMeasuredClassNames()
    {
        // 2026-12-03 实测 AIDA64 Business v8.30.8300：主窗口类 TAIDA64，左侧树为 Delphi TTreeView。
        Assert.True(Aida64SensorNavigation.IsMainWindowClass("TAIDA64"));
        Assert.True(Aida64SensorNavigation.IsMainWindowClass("taida64"));
        Assert.False(Aida64SensorNavigation.IsMainWindowClass("TForm_Main"));
        Assert.True(Aida64SensorNavigation.IsNavigationTreeClass("TTreeView"));
        Assert.True(Aida64SensorNavigation.IsNavigationTreeClass("SysTreeView32"));
        Assert.False(Aida64SensorNavigation.IsNavigationTreeClass("TListView"));
        Assert.True(Aida64SensorNavigation.MeetsMainWindowSize(935, 668));
        Assert.False(Aida64SensorNavigation.MeetsMainWindowSize(366, 189));
        Assert.False(Aida64SensorNavigation.MeetsMainWindowSize(400, 300));
    }

    [Fact]
    public void UpdatePrompt_AndDeclineButton_AreRecognized()
    {
        Assert.True(Aida64SensorNavigation.IsUpdatePrompt("#32770", "NetUpdate - AIDA64"));
        Assert.False(Aida64SensorNavigation.IsUpdatePrompt("TAIDA64", "NetUpdate - AIDA64"));
        Assert.False(Aida64SensorNavigation.IsUpdatePrompt("#32770", "AIDA64 Business v8.30.8300"));
        Assert.True(Aida64SensorNavigation.IsDeclineButton("否(&N)"));
        Assert.True(Aida64SensorNavigation.IsDeclineButton("&No"));
        Assert.True(Aida64SensorNavigation.IsDeclineButton("No"));
        Assert.False(Aida64SensorNavigation.IsDeclineButton("是(&Y)"));
        Assert.False(Aida64SensorNavigation.IsDeclineButton("&Yes"));
    }

    [Fact]
    public void SensorNodeIndex_DefaultsToMeasuredPosition_AndIgnoresInvalidSettings()
    {
        Assert.Equal(7, Aida64SensorNavigation.DefaultSensorNodeIndex);
        Assert.Equal(7, Aida64SensorNavigation.ResolveSensorNodeIndex(null));
        Assert.Equal(7, Aida64SensorNavigation.ResolveSensorNodeIndex(-1));
        Assert.Equal(7, Aida64SensorNavigation.ResolveSensorNodeIndex(999));
        Assert.Equal(5, Aida64SensorNavigation.ResolveSensorNodeIndex(5));
    }

    [Fact]
    public void KeySequence_CollapsesComputerBeforeExpanding_ThenMovesDownToSensor()
    {
        var keys = Aida64SensorNavigation.BuildKeySequence(7);
        Assert.Equal(new ushort[] { NativeKey.Home, NativeKey.Left, NativeKey.Left, NativeKey.Right }, keys.Take(4));
        Assert.Equal(11, keys.Count);
        Assert.All(keys.Skip(4), k => Assert.Equal(NativeKey.Down, k));
        Assert.Equal(4, Aida64SensorNavigation.BuildKeySequence(0).Count);
    }

    [Fact]
    public void Executable_IsFoundUnderToolsRoot_ThenFallsBackToBaseDirectoryTools()
    {
        // 布局：<root>\Elsewhere（空 Tools 根）、<root>\Tools\综合检测\AIDA64\aida64.exe（真实文件）
        string root = Path.Combine(Path.GetTempPath(), "aida64-lookup-" + Guid.NewGuid().ToString("N"));
        string emptyTools = Path.Combine(root, "Elsewhere");
        string underBaseTools = Path.Combine(root, "Tools", Aida64SensorNavigation.RelativeExecutablePath);
        string underToolsRoot = Path.Combine(emptyTools, Aida64SensorNavigation.RelativeExecutablePath);
        var existing = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        try
        {
            Func<string, bool> exists = existing.Contains;
            // 两处都没有 → 找不到
            Assert.Null(Aida64SensorNavigation.FindExecutable(emptyTools, root, exists));
            Assert.Null(Aida64SensorNavigation.FindExecutable(null, null, _ => true));
            // 只在 Tools 根下有 → 用它
            existing.Add(underToolsRoot);
            Assert.Equal(underToolsRoot, Aida64SensorNavigation.FindExecutable(emptyTools, root, exists));
            // Tools 根没有、程序目录\Tools 下有 → 回退到后者
            existing.Clear(); existing.Add(underBaseTools);
            Assert.Equal(underBaseTools, Aida64SensorNavigation.FindExecutable(emptyTools, root, exists));
            Assert.Equal(underBaseTools, Aida64SensorNavigation.FindExecutable(null, root, exists));
            // Tools 根与程序目录指向同一处时不重复、不报错
            Assert.Equal(underBaseTools, Aida64SensorNavigation.FindExecutable(Path.Combine(root, "Tools"), root, exists));
        }
        finally { if (Directory.Exists(root)) Directory.Delete(root, true); }
    }
}

/// <summary>首选方案（注册表 LastPage + aida64.ini）与只读核对所用 32 位结构体的测试。</summary>
public sealed class Aida64StartupConfigTests
{
    private const string RealKey = @"HKEY_CURRENT_USER\Software\FinalWire\AIDA64";

    [Fact]
    public void SensorPageId_MatchesMeasuredRegistryValue()
    {
        Assert.Equal("I|Computer|Sensor", Aida64SensorNavigation.SensorPageId);
        Assert.Equal(@"Software\FinalWire\AIDA64", Aida64SensorNavigation.RegistrySubKey);
        Assert.Equal("LastPage", Aida64SensorNavigation.LastPageValueName);
        Assert.Equal("Layout", Aida64SensorNavigation.LayoutSection);
        Assert.Equal("RememberLastPage", Aida64SensorNavigation.RememberLastPageKey);
        Assert.Equal("Generic", Aida64SensorNavigation.GenericSection);
        Assert.Equal("NetUpdateFreq", Aida64SensorNavigation.NetUpdateFreqKey);
    }

    [Fact]
    public void Ini_ReplacesOnlyTargetKey_PreservingIndentCasingNewlineAndOtherBytes()
    {
        byte[] ini = "splash=0\r\n[Generic]\r\nSplashScreen=1\r\nNetUpdateFreq=1\r\nLanguage=cn\r\n[Layout]\r\nSilentMode=0\r\n  rememberlastpage = 0  \r\nIcon=\xB0\xFA\r\n".Select(c => (byte)c).ToArray();
        byte[] r1 = Aida64IniText.SetIniValue(ini, "Layout", "RememberLastPage", "1");
        byte[] e1 = "splash=0\r\n[Generic]\r\nSplashScreen=1\r\nNetUpdateFreq=1\r\nLanguage=cn\r\n[Layout]\r\nSilentMode=0\r\n  rememberlastpage=1\r\nIcon=\xB0\xFA\r\n".Select(c => (byte)c).ToArray();
        Assert.Equal(e1, r1);
        byte[] r2 = Aida64IniText.SetIniValue(r1, "Generic", "NetUpdateFreq", "0");
        byte[] e2 = "splash=0\r\n[Generic]\r\nSplashScreen=1\r\nNetUpdateFreq=0\r\nLanguage=cn\r\n[Layout]\r\nSilentMode=0\r\n  rememberlastpage=1\r\nIcon=\xB0\xFA\r\n".Select(c => (byte)c).ToArray();
        Assert.Equal(e2, r2);
        // 幂等：再次执行结果不变
        Assert.Equal(e2, Aida64IniText.SetIniValue(e2, "Generic", "NetUpdateFreq", "0"));
        Assert.Equal(e2, Aida64IniText.SetIniValue(e2, "Layout", "RememberLastPage", "1"));
        // 同名键在别的节里不受影响
        byte[] decoy = "[Other]\r\nNetUpdateFreq=1\r\n[Generic]\r\nNetUpdateFreq=1\r\n".Select(c => (byte)c).ToArray();
        Assert.Equal("[Other]\r\nNetUpdateFreq=1\r\n[Generic]\r\nNetUpdateFreq=0\r\n", System.Text.Encoding.ASCII.GetString(Aida64IniText.SetIniValue(decoy, "Generic", "NetUpdateFreq", "0")));
        // 注释行里的同名文字不算键
        byte[] comment = "[Generic]\r\n; NetUpdateFreq=1\r\n".Select(c => (byte)c).ToArray();
        Assert.Equal("[Generic]\r\nNetUpdateFreq=0\r\n; NetUpdateFreq=1\r\n", System.Text.Encoding.ASCII.GetString(Aida64IniText.SetIniValue(comment, "Generic", "NetUpdateFreq", "0")));
    }

    [Fact]
    public void Ini_ExactByteDiff_WhenValuesHaveSameLength()
    {
        // 与 U 盘 aida64.ini 相同的形态：节头 + 若干键；只允许目标位置的一个字节不同
        byte[] ini = "x\r\n[Generic]\r\nSplashScreen=1\r\nNetUpdateFreq=1\r\ny\r\n[Layout]\r\nSilentMode=0\r\nRememberLastPage=0\r\nz\r\n".Select(c => (byte)c).ToArray();
        byte[] r = Aida64IniText.SetIniValue(ini, "Generic", "NetUpdateFreq", "0");
        Assert.Equal(ini.Length, r.Length);
        var diff = Enumerable.Range(0, ini.Length).Where(i => ini[i] != r[i]).ToArray();
        Assert.Single(diff);
        Assert.Equal((byte)'1', ini[diff[0]]); Assert.Equal((byte)'0', r[diff[0]]);
        r = Aida64IniText.SetIniValue(r, "Layout", "RememberLastPage", "1");
        diff = Enumerable.Range(0, ini.Length).Where(i => ini[i] != r[i]).ToArray();
        Assert.Equal(2, diff.Length);
    }

    [Fact]
    public void Ini_InsertsKeyAfterSectionHeader_OrAppendsMissingSection()
    {
        byte[] noKey = "[Layout]\r\nSilentMode=0\r\n[Other]\r\nx=1\r\n".Select(c => (byte)c).ToArray();
        Assert.Equal("[Layout]\r\nRememberLastPage=1\r\nSilentMode=0\r\n[Other]\r\nx=1\r\n", System.Text.Encoding.ASCII.GetString(Aida64IniText.SetIniValue(noKey, "Layout", "RememberLastPage", "1")));
        byte[] noSection = "[Generic]\r\nx=1".Select(c => (byte)c).ToArray(); // 末尾没有换行
        Assert.Equal("[Generic]\r\nx=1\r\n[Layout]\r\nRememberLastPage=1\r\n", System.Text.Encoding.ASCII.GetString(Aida64IniText.SetIniValue(noSection, "Layout", "RememberLastPage", "1")));
        byte[] empty = [];
        Assert.Equal("[Layout]\r\nRememberLastPage=1\r\n", System.Text.Encoding.ASCII.GetString(Aida64IniText.SetIniValue(empty, "Layout", "RememberLastPage", "1")));
        // 节名不区分大小写；LF 换行的文件插入时也用 LF
        byte[] lf = "[layout]\nSilentMode=0\n".Select(c => (byte)c).ToArray();
        Assert.Equal("[layout]\nRememberLastPage=1\nSilentMode=0\n", System.Text.Encoding.ASCII.GetString(Aida64IniText.SetIniValue(lf, "Layout", "RememberLastPage", "1")));
        // UTF-8 BOM 与多字节内容原样保留
        byte[] bom = Encoding.UTF8.GetBytes("\uFEFF[Layout]\r\n名称=中文\r\n");
        byte[] rb = Aida64IniText.SetIniValue(bom, "Layout", "RememberLastPage", "1");
        Assert.True(rb.AsSpan(0, 3).SequenceEqual(new byte[] { 0xEF, 0xBB, 0xBF }));
        Assert.Equal(Encoding.Latin1.GetString(bom).Replace("[Layout]\r\n", "[Layout]\r\nRememberLastPage=1\r\n"), Encoding.Latin1.GetString(rb));
    }

    [Fact]
    public void Ini_Parser_HandlesLineVariants()
    {
        var lines = Aida64IniText.Split("a\r\nb\nc\rd");
        Assert.Equal(new[] { "a", "b", "c", "d" }, lines.Select(l => l.Text).ToArray());
        Assert.Equal((3, 4, 5, "b"), lines[1]); // b 紧跟在 a\r\n 之后
        Assert.Empty(Aida64IniText.Split(""));
        Assert.Equal("\r\n", Aida64IniText.DetectNewline("a\r\nb\n")); Assert.Equal("\n", Aida64IniText.DetectNewline("a\nb")); Assert.Equal("\r\n", Aida64IniText.DetectNewline(""));
        Assert.Equal("Layout", Aida64IniText.SectionOf("  [Layout]  ")); Assert.Null(Aida64IniText.SectionOf("key=1")); Assert.Null(Aida64IniText.SectionOf("[]"));
        Assert.True(Aida64IniText.IsKeyLine("RememberLastPage=0", "rememberlastpage"));
        Assert.True(Aida64IniText.IsKeyLine("\tRememberLastPage \t= 0", "RememberLastPage"));
        Assert.False(Aida64IniText.IsKeyLine("; RememberLastPage=0", "RememberLastPage"));
        Assert.False(Aida64IniText.IsKeyLine("RememberLastPageX=0", "RememberLastPage"));
        Assert.False(Aida64IniText.IsKeyLine("RememberLastPage", "RememberLastPage"));
    }

    [Fact]
    public void Registry_WritesLastPage_ToInjectableTestKey_WithoutTouchingRealKey()
    {
        object? before = Registry.GetValue(RealKey, "LastPage", null);
        string testKey = @"Software\FinalWire\AIDA64Tests\" + Guid.NewGuid().ToString("N");
        try
        {
            Aida64StartupConfig.WriteLastPage(Registry.CurrentUser, testKey, Aida64SensorNavigation.SensorPageId);
            Assert.Equal("I|Computer|Sensor", Registry.GetValue(@"HKEY_CURRENT_USER\" + testKey, "LastPage", null));
            Aida64StartupConfig.WriteLastPage(Registry.CurrentUser, testKey, "I|Computer|Computer Name");
            Assert.Equal("I|Computer|Computer Name", Registry.GetValue(@"HKEY_CURRENT_USER\" + testKey, "LastPage", null));
        }
        finally
        {
            Registry.CurrentUser.DeleteSubKeyTree(testKey, throwOnMissingSubKey: false);
            try { Registry.CurrentUser.DeleteSubKey(@"Software\FinalWire\AIDA64Tests", throwOnMissingSubKey: false); } catch { }
        }
        Assert.Null(Registry.GetValue(@"HKEY_CURRENT_USER\" + testKey, "LastPage", null));
        Assert.Equal(before, Registry.GetValue(RealKey, "LastPage", null));
    }

    [Fact]
    public void RemoteStructs_Follow32BitLayout()
    {
        // aida64.exe 是 32 位进程：TVITEM 40 字节、LVITEM 60 字节，指针字段都是 4 字节
        byte[] tv = Aida64RemoteStructs.BuildTvItem32(0x1234, 0x00F10000, 256);
        Assert.Equal(40, tv.Length);
        Assert.Equal(1u, BinaryPrimitives.ReadUInt32LittleEndian(tv.AsSpan(0, 4)));           // TVIF_TEXT
        Assert.Equal(0x1234u, BinaryPrimitives.ReadUInt32LittleEndian(tv.AsSpan(4, 4)));      // hItem
        Assert.Equal(0x00F10000u, BinaryPrimitives.ReadUInt32LittleEndian(tv.AsSpan(16, 4))); // pszText（远端缓冲）
        Assert.Equal(256u, BinaryPrimitives.ReadUInt32LittleEndian(tv.AsSpan(20, 4)));         // cchTextMax
        byte[] lv = Aida64RemoteStructs.BuildLvItem32(3, 1, 0x00F20000, 512);
        Assert.Equal(60, lv.Length);
        Assert.Equal(1u, BinaryPrimitives.ReadUInt32LittleEndian(lv.AsSpan(0, 4)));
        Assert.Equal(3u, BinaryPrimitives.ReadUInt32LittleEndian(lv.AsSpan(4, 4)));
        Assert.Equal(1u, BinaryPrimitives.ReadUInt32LittleEndian(lv.AsSpan(8, 4)));
        Assert.Equal(0x00F20000u, BinaryPrimitives.ReadUInt32LittleEndian(lv.AsSpan(20, 4)));
        Assert.Equal(512u, BinaryPrimitives.ReadUInt32LittleEndian(lv.AsSpan(24, 4)));
        Assert.Equal(0, lv.Skip(28).Sum(b => b)); // 其余字段为 0
    }

    [Fact]
    public void TextDecoding_GbkNodeName_AndTruncatesAtTerminator()
    {
        // 「传感器」「计算机」的 GBK 编码（逐字节核对：B4 AB B8 D0 C6 F7 / BC C6 CB E3 BB FA）；后面补 0 表示以 NUL 结尾
        Assert.Equal("传感器", Aida64RemoteStructs.DecodeAnsiZ(new byte[] { 0xB4, 0xAB, 0xB8, 0xD0, 0xC6, 0xF7, 0, 0xFF, 0xFF }, 936));
        Assert.Equal("计算机", Aida64RemoteStructs.DecodeAnsiZ(new byte[] { 0xBC, 0xC6, 0xCB, 0xE3, 0xBB, 0xFA }, 936));
        Assert.Equal("", Aida64RemoteStructs.DecodeAnsiZ(new byte[] { 0, 0x41 }, 936));
        Assert.True(Aida64SensorNavigation.IsSensorNode(Aida64RemoteStructs.DecodeAnsiZ(new byte[] { 0xB4, 0xAB, 0xB8, 0xD0, 0xC6, 0xF7, 0 }, 936)));
        byte[] utf16 = Encoding.Unicode.GetBytes("传感器\0garbage");
        Assert.Equal("传感器", Aida64RemoteStructs.ReadUtf16Z(utf16));
        Assert.Equal("no terminator", Aida64RemoteStructs.ReadUtf16Z(Encoding.Unicode.GetBytes("no terminator")));
        Assert.InRange(Aida64RemoteStructs.SystemAnsiCodePage, 1, 100_000);
    }

    [Theory]
    [InlineData(0, false)] // Unknown：无法核对 → 不盲发按键
    [InlineData(1, false)] // Sensor
    [InlineData(2, true)]  // Other：确认不在传感器页 → 键盘导航兜底
    public void KeyboardFallback_OnlyWhenPageIsConfirmedNotSensor(int stateValue, bool expected) =>
        Assert.Equal(expected, Aida64SensorNavigation.ShouldUseKeyboardFallback((Aida64PageState)stateValue));

    [Fact]
    public void PageStates_KeepDocumentedOrder()
    {
        Assert.Equal(0, (int)Aida64PageState.Unknown); Assert.Equal(1, (int)Aida64PageState.Sensor); Assert.Equal(2, (int)Aida64PageState.Other);
        Assert.True(Aida64SensorNavigation.IsPageListClass("TListView"));
        Assert.True(Aida64SensorNavigation.IsPageListClass("SysListView32"));
        Assert.False(Aida64SensorNavigation.IsPageListClass("TTreeView"));
    }
}
