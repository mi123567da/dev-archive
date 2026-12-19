using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using Microsoft.Win32.SafeHandles;
using Path = System.IO.Path;

// The caller supplies an explicit workspace and an independent local backup directory.
// No task attribution is inferred from the current index or the time of the last turn.
internal static class ChangeReview {
    const int MiB = 1024 * 1024, FileLimit = 512 * 1024;
    static readonly UTF8Encoding Utf8 = new UTF8Encoding(false, true);
    sealed class Refusal : Exception { internal Refusal(string message) : base(message) {} }
    static void Need(bool ok, string why) { if (!ok) throw new Refusal(why); }
    static string Explain(Exception e) {
        if (e is Refusal) return e.Message;
        if (e is UnauthorizedAccessException) return "没有读写权限，请检查工作区或备份目录。";
        if (e is DecoderFallbackException) return "内容不是受支持的文本编码，已停止处理。";
        if (e is IOException) return "文件被占用、已变化或磁盘不可用。请检查后刷新。";
        return "无法安全完成操作。请检查本地仓库、文件权限和备份位置。";
    }
    static string Digest(byte[] bytes) {
        using (var sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "");
    }
    static bool Same(byte[] a, byte[] b) {
        if (a.Length != b.Length) return false;
        for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
        return true;
    }
    static byte[] ReadAll(FileStream f, int limit) {
        Need(f.Length <= limit, "文件过大，已停止读取。");
        f.Position = 0;
        var bytes = new byte[(int)f.Length];
        for (int n = 0; n < bytes.Length; ) {
            int count = f.Read(bytes, n, bytes.Length - n);
            if (count == 0) throw new EndOfStreamException();
            n += count;
        }
        Need(f.Length == bytes.Length, "读取期间文件发生变化，请刷新。");
        return bytes;
    }

    // Keep parent directories open without FILE_SHARE_DELETE for the lifetime of a write.
    [StructLayout(LayoutKind.Sequential)]
    struct Info {
        internal uint Attributes;
        internal System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Written;
        internal uint Volume, High, Low, Links, IdHigh, IdLow;
        internal string Stamp {
            get { return Volume + "/" + IdHigh + "/" + IdLow + "/" + Created.dwHighDateTime + "/" +
                Created.dwLowDateTime + "/" + Written.dwHighDateTime + "/" + Written.dwLowDateTime + "/" + Attributes; }
        }
    }
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sa, uint mode, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool GetFileInformationByHandle(SafeFileHandle file, out Info info);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern uint GetFinalPathNameByHandle(SafeFileHandle file, StringBuilder result, uint size, uint flags);
    const string UnsafePath = "只支持本机固定磁盘上的普通路径，不能经过链接、挂载点或脱机文件。";
    const string Changed = "文件、暂存区或当前提交已变动。请刷新后重新核对。";
    const uint Special = 0x400 | 0x1000 | 0x40000 | 0x400000; // reparse, offline, recall
    static Info CheckHandle(SafeFileHandle h, string path, bool directory, bool program = false) {
        Info i;
        if (h.IsInvalid || !GetFileInformationByHandle(h, out i)) throw new IOException();
        var final = new StringBuilder(1024);
        uint n = GetFinalPathNameByHandle(h, final, (uint)final.Capacity, 0);
        Need(n > 0 && n < final.Capacity && String.Equals(final.ToString(), @"\\?\" + path, StringComparison.OrdinalIgnoreCase)
            && (i.Attributes & Special) == 0 && ((i.Attributes & 16) != 0) == directory, UnsafePath);
        Need(directory || program || i.Links == 1, "文件具有多个硬链接，无法安全操作。");
        return i;
    }
    static void Component(string part) {
        Need(part.Length != 0 && part.TrimEnd(' ', '.') == part && part.IndexOfAny(Path.GetInvalidFileNameChars()) < 0, UnsafePath);
        string stem = part.Split('.')[0].TrimEnd().ToUpperInvariant();
        Need(stem != "CON" && stem != "NUL" && stem != "PRN" && stem != "AUX" && stem != "CONIN$" && stem != "CONOUT$"
            && !(stem.Length == 4 && (stem.StartsWith("COM") || stem.StartsWith("LPT")) && "0123456789¹²³".IndexOf(stem[3]) >= 0), UnsafePath);
        foreach (char c in part) Need(Char.GetUnicodeCategory(c) != UnicodeCategory.Format && !Char.IsControl(c)
            && c != '\u2028' && c != '\u2029', UnsafePath);
    }
    static string Local(string value) {
        string s = (value ?? "").Replace('/', '\\').TrimEnd('\\');
        Need(s.Length > 3 && s[1] == ':' && s[2] == '\\' && "ABCDEFGHIJKLMNOPQRSTUVWXYZ".IndexOf(Char.ToUpperInvariant(s[0])) >= 0, UnsafePath);
        foreach (string c in s.Substring(3).Split('\\')) Component(c);
        Need(new DriveInfo(s.Substring(0, 3)).DriveType == DriveType.Fixed &&
             String.Equals(Path.GetFullPath(s), s, StringComparison.OrdinalIgnoreCase), UnsafePath);
        return s;
    }
    static bool Under(string parent, string child) {
        return (child + "\\").StartsWith(parent + "\\", StringComparison.OrdinalIgnoreCase);
    }
    static string Join(string root, string relative) {
        Need(relative.IndexOf('\\') < 0, UnsafePath);
        foreach (string c in relative.Split('/')) {
            Component(c);
            Need(!c.Equals(".git", StringComparison.OrdinalIgnoreCase) && !c.StartsWith("git~", StringComparison.OrdinalIgnoreCase), UnsafePath);
        }
        string p = Path.Combine(root, relative.Replace('/', '\\'));
        Need(Under(root, p) && p.Length < 260, UnsafePath);
        return p;
    }
    sealed class Pins : IDisposable {
        readonly List<IDisposable> held = new List<IDisposable>();
        internal bool DirectoryPath(string path, bool create, bool optional = false) {
            string dir = path.Substring(0, 3);
            foreach (var c in path.Substring(3).Split('\\')) {
                dir = Path.Combine(dir, c);
                var h = CreateFile(dir, 0x80, 3, IntPtr.Zero, 3, 0x02200000, IntPtr.Zero);
                int error = Marshal.GetLastWin32Error();
                held.Add(h);
                if (optional && h.IsInvalid && (error == 2 || error == 3)) return false;
                if (create && h.IsInvalid && (error == 2 || error == 3)) {
                    Need(CreateDirectory(dir, IntPtr.Zero), "无法安全建立备份目录，请检查目录和权限。");
                    h = CreateFile(dir, 0x80, 3, IntPtr.Zero, 3, 0x02200000, IntPtr.Zero);
                    held.Add(h);
                }
                CheckHandle(h, dir, true);
            }
            return true;
        }
        internal FileStream Read(string path, bool write, bool optional = false) {
            if (!DirectoryPath(Path.GetDirectoryName(path), false, optional)) return null;
            var h = CreateFile(path, write ? 0xC0000000u : 0x80000000u, write ? 0u : 1u, IntPtr.Zero, 3, 0x00200000, IntPtr.Zero);
            int error = Marshal.GetLastWin32Error();
            held.Add(h);
            if (optional && h.IsInvalid && error == 2) return null;
            if (h.IsInvalid && error == 5) throw new UnauthorizedAccessException();
            Info info = CheckHandle(h, path, false);
            Need(!write || (info.Attributes & 1) == 0, "文件为只读，不能回退。");
            var stream = new FileStream(h, write ? FileAccess.ReadWrite : FileAccess.Read);
            held.Add(stream);
            return stream;
        }
        public void Dispose() {
            for (int i = held.Count - 1; i >= 0; --i) held[i].Dispose();
            held.Clear();
        }
    }

    static string TrustedGit(string root) {
        var bases = new List<string> { Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
                                       Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86) };
        if (Environment.Is64BitOperatingSystem && !Environment.Is64BitProcess && !String.IsNullOrEmpty(bases[1]))
            bases.Add(Path.Combine(Path.GetDirectoryName(bases[1]), "Program Files"));
        foreach (string basePath in bases) {
            if (String.IsNullOrEmpty(basePath)) continue;
            string exe = Local(Path.Combine(basePath, @"Git\mingw64\bin\git.exe"));
            if (Under(root, exe) || !File.Exists(exe)) continue;
            using (var pins = new Pins()) {
                pins.DirectoryPath(Path.GetDirectoryName(exe), false);
                using (var h = CreateFile(exe, 0x80, 7, IntPtr.Zero, 3, 0x00200000, IntPtr.Zero))
                    CheckHandle(h, exe, false, true);
                return exe;
            }
        }
        throw new Refusal("未找到受信任的本机 Git。请检查系统程序目录中的标准安装。");
    }
    static byte[] Drain(Stream stream, int limit) {
        using (var data = new MemoryStream()) {
            var block = new byte[16384];
            int n;
            while ((n = stream.Read(block, 0, block.Length)) > 0)
                if (data.Length <= limit) data.Write(block, 0, n);
            return data.Length > limit ? null : data.ToArray();
        }
    }
    static bool ObjectId(string value) {
        if (value.Length != 40) return false;
        foreach (char c in value) if ("0123456789abcdef".IndexOf(c) < 0) return false;
        return value != new string('0', 40);
    }

    // Read only HEAD, refs and the index. Never let git load config, includes, drivers,
    // hooks or worktree extensions from the repository (or the user's environment).
    sealed class Revision {
        internal string Head, Ref, Key;
        internal byte[] Index;
        internal DateTime IndexTime;
        internal Revision(string meta, Pins pins) {
            string head = Utf8.GetString(ReadAll(pins.Read(Path.Combine(meta, "HEAD"), false), 1024)).TrimEnd('\r', '\n');
            string id = head;
            if (head.StartsWith("ref: refs/heads/", StringComparison.Ordinal)) {
                Ref = head.Substring(5);
                string file = Join(meta, Ref);
                var loose = pins.Read(file, false, true);
                if (loose != null) id = Utf8.GetString(ReadAll(loose, 1024)).TrimEnd('\r', '\n');
                else {
                    id = "";
                    var packed = pins.Read(Path.Combine(meta, "packed-refs"), false, true);
                    if (packed != null) {
                        string refs = Utf8.GetString(ReadAll(packed, 8 * MiB));
                        foreach (var line in refs.Split('\n'))
                            if (line.Length > 41 && line[40] == ' ' && line.Substring(41).TrimEnd('\r') == Ref)
                                id = line.Substring(0, 40);
                    }
                }
            }
            Need(ObjectId(id) || (id == "" && Ref != null), "暂不支持这种提交或引用格式。");
            Head = id;
            string index = Path.Combine(meta, "index");
            var actual = pins.Read(index, false, true);
            if (actual != null) {
                Index = ReadAll(actual, 32 * MiB);
                IndexTime = File.GetLastWriteTimeUtc(index);
            }
            else Need(id == "", "找不到本地暂存区，已停止读取。");
            Key = head + "\n" + id + "\n" + Digest(Index ?? new byte[0]);
        }
    }
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern bool CreateDirectory(string path, IntPtr security);
    sealed class Repo : IDisposable {
        internal readonly string Root, Meta, Exe, Scratch;
        internal readonly Revision Rev;
        readonly Pins pins = new Pins();
        bool made;
        internal Repo(string workspace) {
            try {
                Root = Local(workspace);
                pins.DirectoryPath(Root, false);
                Meta = Path.Combine(Root, ".git");
                Need(Directory.Exists(Meta), "请选择含本地仓库的工作区根目录。普通文件夹、子目录和外接工作树无法审阅。");
                pins.DirectoryPath(Meta, false);
                Exe = TrustedGit(Root);
                string objects = Path.Combine(Meta, "objects");
                pins.DirectoryPath(objects, false);
                Need(!File.Exists(Path.Combine(Meta, "commondir")), "不支持共享的仓库目录。");
                using (var snapshot = new Pins()) Rev = new Revision(Meta, snapshot);
                string temp = Local(Path.GetTempPath());
                Need(!Under(Root, temp), "本机临时目录不能位于工作区内。");
                pins.DirectoryPath(temp, false);
                Scratch = Path.Combine(temp, "Review-" + Guid.NewGuid().ToString("N"));
                made = CreateDirectory(Scratch, IntPtr.Zero);
                Need(made, "无法建立本机隔离目录。");
                pins.DirectoryPath(Scratch, false);
                Directory.CreateDirectory(Path.Combine(Scratch, "refs"));
                Directory.CreateDirectory(Path.Combine(Scratch, "objects"));
                Directory.CreateDirectory(Path.Combine(Scratch, "info"));
                var excludes = pins.Read(Path.Combine(Meta, @"info\exclude"), false, true);
                if (excludes != null) File.WriteAllBytes(Path.Combine(Scratch, @"info\exclude"), ReadAll(excludes, MiB));
                File.WriteAllText(Path.Combine(Scratch, "HEAD"), (Rev.Head == "" ? "ref: refs/heads/unborn" : Rev.Head) + "\n", Utf8);
                if (Rev.Index != null) {
                    string copy = Path.Combine(Scratch, "index");
                    File.WriteAllBytes(copy, Rev.Index);
                    // A freshly timestamped copy would suppress git's racy-index check
                    // for same-size edits made in the same second as the real index.
                    File.SetLastWriteTimeUtc(copy, Rev.IndexTime);
                }
                int entries = 0;
                Inspect(objects, true, ref entries);
            } catch { Dispose(); throw; }
        }
        // Reject redirected directories before letting git walk them. The isolated
        // object store must not be able to chain into other local or network stores.
        void Inspect(string start, bool objects, ref int entries) {
            var todo = new Stack<string>();
            todo.Push(start);
            while (todo.Count != 0) {
                string dir = todo.Pop();
                foreach (var item in new DirectoryInfo(dir).EnumerateFileSystemInfos()) {
                    Need(++entries <= 200000, "本地目录太大，无法在安全限制内完成审阅。");
                    if (String.Equals(item.FullName, Meta, StringComparison.OrdinalIgnoreCase)) continue;
                    bool directory = (item.Attributes & FileAttributes.Directory) != 0;
                    if (objects) Need(!item.Name.Equals("alternates", StringComparison.OrdinalIgnoreCase)
                        && !item.Name.Equals("http-alternates", StringComparison.OrdinalIgnoreCase)
                        && !item.Name.EndsWith(".promisor", StringComparison.OrdinalIgnoreCase), "不支持外部对象库或需要下载的仓库。");
                    Need(((uint)item.Attributes & Special) == 0, UnsafePath);
                    if (!objects && item.Name.Equals(".git", StringComparison.OrdinalIgnoreCase)) {
                        Need(directory, "工作区包含外接仓库，已停止扫描。");
                        continue;
                    }
                    if (directory) todo.Push(item.FullName);
                }
            }
        }
        const string Options = "--no-pager --no-optional-locks --literal-pathspecs --no-replace-objects "
            + "-c core.hooksPath=NUL -c core.fsmonitor=false -c core.untrackedCache=false -c core.preloadIndex=false "
            + "-c core.attributesFile=NUL -c core.excludesFile=NUL -c core.autocrlf=false -c core.symlinks=true "
            + "-c core.ignorecase=true -c core.filemode=false -c protocol.allow=never -c credential.helper= "
            + "-c gc.auto=0 -c maintenance.auto=false -c submodule.recurse=false -c color.ui=false ";
        byte[] Git(string args, int limit, bool diff = false) {
            // Start the process in the trusted installation directory. Only change
            // git's own current directory after its runtime has been loaded.
            var start = new ProcessStartInfo(Exe, Options + "-C \"" + (diff ? Scratch : Root) + "\" " + args) {
                WorkingDirectory = Path.GetDirectoryName(Exe), UseShellExecute = false, CreateNoWindow = true,
                RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true
            };
            var env = start.EnvironmentVariables;
            env.Clear();
            string sys = Environment.SystemDirectory;
            env["SystemRoot"] = Path.GetDirectoryName(sys);
            env["WINDIR"] = env["SystemRoot"];
            env["PATH"] = Path.GetDirectoryName(Exe) + ";" + sys;
            env["HOME"] = env["USERPROFILE"] = env["TMP"] = env["TEMP"] = Scratch;
            env["GIT_CONFIG_NOSYSTEM"] = env["GIT_ATTR_NOSYSTEM"] = env["GIT_NO_LAZY_FETCH"] = "1";
            env["GIT_TERMINAL_PROMPT"] = env["GIT_OPTIONAL_LOCKS"] = "0";
            env["GIT_CONFIG_GLOBAL"] = env["GIT_CONFIG_SYSTEM"] = "NUL";
            env["GIT_ALLOW_PROTOCOL"] = "none";
            env["GIT_DIR"] = Scratch;
            env["GIT_WORK_TREE"] = diff ? Scratch : Root;
            env["GIT_OBJECT_DIRECTORY"] = Path.Combine(Meta, "objects");
            env["GIT_INDEX_FILE"] = Path.Combine(Scratch, "index");
            env["LC_ALL"] = "C";
            using (var child = Process.Start(start)) {
                child.StandardInput.Close();
                var output = Task.Run(() => Drain(child.StandardOutput.BaseStream, limit));
                var error = Task.Run(() => Drain(child.StandardError.BaseStream, 4096));
                if (!child.WaitForExit(15000)) {
                    try { child.Kill(); child.WaitForExit(3000); } catch {}
                    throw new Refusal("本地读取超时，请稍后刷新。");
                }
                Need(Task.WaitAll(new Task[] {output, error}, 3000), "读取输出超时，请刷新。");
                Need(child.ExitCode == 0 || (diff && child.ExitCode == 1), "无法读取本地版本。可能缺少对象、暂存区不兼容或文件正被占用。");
                Need(output.Result != null, "变更过大，无法完整显示，已禁止回退。");
                return output.Result;
            }
        }
        internal List<Entry> Status() {
            int entries = 0;
            Inspect(Root, false, ref entries);
            byte[] status = Git("status --porcelain=v2 -z --untracked-files=all --ignore-submodules=all --no-renames", 4 * MiB);
            var result = new List<Entry>();
            var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var row in Utf8.GetString(status).Split('\0')) {
                if (row == "") continue;
                var item = new Entry(row, Rev.Key);
                Need(names.Add(item.Name), "发现同名或仅大小写不同的路径，无法安全区分。");
                Need(result.Count < 10000, "变更文件太多，请缩小仓库规模后再审阅。");
                result.Add(item);
            }
            return result;
        }
        internal byte[] Blob(string id) {
            if (id == new string('0', 40)) return new byte[0];
            Need(ObjectId(id), "文件版本不可用。");
            long size;
            Need(long.TryParse(Utf8.GetString(Git("cat-file -s " + id, 64)).Trim(), out size) && size >= 0 && size <= FileLimit,
                 "文件超过 512 千字节，只显示状态。");
            byte[] bytes = Git("cat-file blob " + id, FileLimit);
            Need(bytes.Length == size, Changed);
            byte[] header = Encoding.ASCII.GetBytes("blob " + size.ToString(CultureInfo.InvariantCulture) + "\0");
            using (var sha = SHA1.Create()) {
                sha.TransformBlock(header, 0, header.Length, header, 0);
                sha.TransformFinalBlock(bytes, 0, bytes.Length);
                Need(BitConverter.ToString(sha.Hash).Replace("-", "").ToLowerInvariant() == id, "本地版本校验失败。");
            }
            return bytes;
        }
        internal void Eligible(Entry e) {
            Need(e.Candidate && Rev.Head != "" && Rev.Key == e.Key, "仅可回退未暂存的普通文本修改。");
            Join(Root, e.Name); // validates quotes, option separators, device names and aliases
            string path = " -- \"" + e.Name + "\"";
            string index = Utf8.GetString(Git("ls-files --stage -v -z" + path, 4096));
            string tree = Utf8.GetString(Git("ls-tree -z " + Rev.Head + path, 4096));
            Need(index == "H 100644 " + e.IndexId + " 0\t" + e.Name + "\0" &&
                 tree == "100644 blob " + e.IndexId + "\t" + e.Name + "\0", Changed);
            string[] attrs = Utf8.GetString(Git("check-attr -z text diff filter working-tree-encoding ident eol crlf" + path, 8192)).Split('\0');
            Need(attrs.Length == 22, "无法核对文件属性。");
            for (int n = 0; n < 21; n += 3)
                Need(attrs[n] == e.Name && attrs[n+2] == "unspecified", "文件有特殊差异、编码或换行设置，仅供审阅。");
            Idle(Meta);
        }
        internal string Diff(byte[] before, byte[] after) {
            File.WriteAllBytes(Path.Combine(Scratch, "before"), before);
            File.WriteAllBytes(Path.Combine(Scratch, "after"), after);
            string raw = Utf8.GetString(Git("diff --no-index --no-ext-diff --no-textconv --no-color --no-renames --text --unified=3 -- before after", 192 * 1024, true));
            if (raw.Length == 0) return "文件内容相同，可能仅属性发生变化。";
            int hunk = raw.IndexOf("\n@@ ", StringComparison.Ordinal);
            Need(hunk >= 0, "未能生成完整差异。");
            return raw.Substring(hunk + 1).Replace("\r\n", "\n").Replace("\n\\ No newline at end of file\n", "\n\\ 文件末尾没有换行\n");
        }
        public void Dispose() {
            pins.Dispose();
            if (!made) return;
            made = false;
            // Only remove our own fixed names. Never follow or recursively delete a path.
            try {
                if ((File.GetAttributes(Scratch) & FileAttributes.ReparsePoint) != 0) return;
                foreach (var leaf in new[] { "before", "after", "index", "index.lock", "HEAD", @"info\exclude" }) File.Delete(Path.Combine(Scratch, leaf));
                Directory.Delete(Path.Combine(Scratch, "info"));
                Directory.Delete(Path.Combine(Scratch, "refs"));
                Directory.Delete(Path.Combine(Scratch, "objects"));
                Directory.Delete(Scratch);
            } catch {}
        }
    }

    internal sealed class Entry {
        internal readonly string Row, Key, Name, Code, HeadId, IndexId, HeadMode, IndexMode, WorkMode;
        internal bool Staged { get { return Code[0] != '.' && Code[0] != '?'; } }
        internal bool Unstaged { get { return Code[1] != '.' && Code[1] != '?'; } }
        internal bool Candidate {
            get { return Code == ".M" && Row.StartsWith("1 .M N... ", StringComparison.Ordinal)
                && HeadMode == "100644" && IndexMode == HeadMode && WorkMode == HeadMode
                && ObjectId(HeadId) && HeadId == IndexId; }
        }
        internal Entry(string row, string key) {
            Row = row; Key = key;
            if (row.StartsWith("? ", StringComparison.Ordinal)) { Name = row.Substring(2); Code = "??"; return; }
            bool conflict = row.StartsWith("u ", StringComparison.Ordinal);
            int count = conflict ? 11 : 9;
            string[] cols = row.Split(new[] {' '}, count);
            Need((conflict || cols[0] == "1") && cols.Length == count && cols[1].Length == 2, "不支持此变更记录格式。");
            Name = cols[count-1]; Code = cols[1];
            if (conflict) return;
            HeadMode = cols[3]; IndexMode = cols[4]; WorkMode = cols[5]; HeadId = cols[6]; IndexId = cols[7];
        }
        static string Kind(char c) {
            switch (c) {
                case 'M': return "修改";
                case 'D': return "删除";
                case 'A': return "新增";
                case 'T': return "类型变化";
                default: return "变更";
            }
        }
        internal string Label {
            get {
                if (Code == "??") return "未跟踪 · 新文件";
                if (HeadMode == null) return "存在冲突";
                return (Staged ? "已暂存 · " + Kind(Code[0]) : "") + (Staged && Unstaged ? " / " : "") +
                       (Unstaged ? "未暂存 · " + Kind(Code[1]) : "");
            }
        }
        public string DisplayName { get { return Display(Name); } }
        public string DisplayState { get { return Label; } }
        public override string ToString() { return DisplayName + "，" + Label; }
    }
    internal sealed class Review {
        internal string Root, Backup, Stamp, Commit, Diff, Why;
        internal byte[] Original, Target;
        internal Entry Item;
        internal bool Allowed { get { return Original != null && Target != null && String.IsNullOrEmpty(Why); } }
    }
    internal static List<Entry> Scan(string workspace) {
        using (var repo = new Repo(workspace)) return repo.Status();
    }
    static void Idle(string meta) {
        foreach (string name in new[] {"index.lock", "HEAD.lock", "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD",
                                       "rebase-apply", "rebase-merge", "sequencer", "BISECT_LOG", @"info\attributes", @"info\sparse-checkout"}) {
            string file = Path.Combine(meta, name);
            Need(!File.Exists(file) && !Directory.Exists(file), "仓库正在处理其他操作或使用特殊属性，只能审阅。");
        }
    }
    static string BackupDirectory(string root, string value) {
        Need(!String.IsNullOrWhiteSpace(value), "没有指定独立的本机备份目录。");
        string backup = Local(value);
        foreach (string part in backup.Split('\\')) Need(!part.Equals(".git", StringComparison.OrdinalIgnoreCase), UnsafePath);
        string dir = Path.Combine(backup, "变更备份");
        Need(!Under(root, backup) && !Under(dir, root) && dir.Length < 178, "请使用工作区之外、路径较短的本机备份目录。");
        return dir;
    }
    static int TextStyle(byte[] data) {
        string text = Utf8.GetString(data);
        int style = 0;
        for (int i = 0; i < text.Length; ++i) {
            char c = text[i];
            if (c == '\n') { style |= i > 0 && text[i - 1] == '\r' ? 2 : 1; continue; }
            if (c == '\r' && i + 1 < text.Length && text[i+1] == '\n') continue;
            if (c == '\t' || (i == 0 && c == '\uFEFF')) continue;
            Need(!Char.IsControl(c) && Char.GetUnicodeCategory(c) != UnicodeCategory.Format && c != '\u2028' && c != '\u2029',
                 "含二进制数据或不可见控制符，只显示状态。");
        }
        return style;
    }
    static bool Plain(string mode) { return mode == "100644" || mode == "100755" || mode == "000000"; }
    static bool HasMark(byte[] bytes) {
        return bytes.Length >= 3 && bytes[0] == 239 && bytes[1] == 187 && bytes[2] == 191;
    }
    static void RequireCurrent(Repo repo, Entry item) {
        Need(repo.Rev.Key == item.Key && repo.Status().Exists(x => x.Row == item.Row), Changed);
    }
    internal static Review Preview(string workspace, string backupRoot, bool canRestore, Entry item, bool staged) {
        var review = new Review { Item = item };
        if (item.Code == "??") {
            review.Diff = "未跟踪的新文件。没有可比较的暂存版本，未读取文件内容。";
            review.Why = "未跟踪文件不能回退。";
            return review;
        }
        Need((staged ? item.Staged : item.Unstaged) && Plain(item.HeadMode) && Plain(item.IndexMode) && Plain(item.WorkMode),
             "冲突、链接或特殊文件仅显示状态。");
        using (var repo = new Repo(workspace)) {
            RequireCurrent(repo, item);
            review.Root = repo.Root; review.Commit = repo.Rev.Head;
            string file = Join(repo.Root, item.Name);
            byte[] prior = repo.Blob(staged ? item.HeadId : item.IndexId);
            byte[] current;
            bool writable = false;
            if (staged) current = repo.Blob(item.IndexId);
            else if (item.WorkMode == "000000") current = new byte[0];
            else using (var pins = new Pins()) {
                var input = pins.Read(file, false);
                var info = CheckHandle(input.SafeFileHandle, file, false);
                writable = (info.Attributes & 1) == 0;
                review.Stamp = info.Stamp;
                current = ReadAll(input, FileLimit);
            }
            int from = TextStyle(prior), to = TextStyle(current);
            review.Diff = repo.Diff(prior, current);
            string[] lines = review.Diff.Split('\n');
            Need(lines.Length <= 2500 && !Array.Exists(lines, line => line.Length > 8192), "差异过长，无法完整预览。已禁止回退。");
            if (!canRestore) review.Why = "当前权限仅允许审阅。";
            else if (staged || !item.Candidate) review.Why = "已暂存、新增、删除或特殊文件不能回退。";
            else if (!writable) review.Why = "文件为只读，不能回退。";
            else if ((from | to) == 3) review.Why = "换行格式不同或混用，只能审阅。";
            else if (HasMark(prior) != HasMark(current)) review.Why = "文件编码标记发生变化，只能审阅。";
            else if (Same(prior, current)) review.Why = "没有可回退的文本差异。";
            else try {
                review.Backup = BackupDirectory(repo.Root, backupRoot);
                repo.Eligible(item);
                review.Original = current;
                review.Target = prior;
            } catch (Exception e) { review.Why = Explain(e); }
            return review;
        }
    }

    static void ReplaceBytes(FileStream stream, byte[] data) {
        stream.Position = 0;
        stream.Write(data, 0, data.Length);
        stream.SetLength(data.Length);
        stream.Flush(true);
        Need(Same(ReadAll(stream, FileLimit), data), "写入后校验失败。");
    }
    // Only a selection already presented to the user can reach this method. Re-open
    // through non-following handles, check the exact index and compare every byte.
    internal static string Restore(Review review, string workspace, string backupRoot, bool canRestore, bool confirmed) {
        Need(canRestore && confirmed && review != null && review.Allowed && review.Item.Candidate, "未授权或没有明确确认回退。");
        Need(Local(workspace) == review.Root && BackupDirectory(review.Root, backupRoot) == review.Backup, Changed);
        string backup = null;
        try {
            using (var repo = new Repo(workspace))
            using (var pins = new Pins()) {
                Entry item = review.Item;
                RequireCurrent(repo, item);
                repo.Eligible(item);
                Need(repo.Rev.Head == review.Commit && Same(repo.Blob(item.IndexId), review.Target), Changed);
                string path = Join(repo.Root, item.Name);
                var file = pins.Read(path, true);
                Need(CheckHandle(file.SafeFileHandle, path, false).Stamp == review.Stamp &&
                     Same(ReadAll(file, FileLimit), review.Original), Changed);
                Need(new Revision(repo.Meta, pins).Key == item.Key, Changed);
                Idle(repo.Meta);
                pins.DirectoryPath(review.Backup, true);
                string name = DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture) +
                    "-" + Guid.NewGuid().ToString("N") + ".bak";
                string saved = Path.Combine(review.Backup, name);
                using (var output = new FileStream(saved, FileMode.CreateNew, FileAccess.ReadWrite, FileShare.Read, 4096, FileOptions.WriteThrough)) {
                    CheckHandle(output.SafeFileHandle, saved, false);
                    ReplaceBytes(output, review.Original);
                    using (var verify = new FileStream(saved, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) {
                        CheckHandle(verify.SafeFileHandle, saved, false);
                        Need(Same(ReadAll(verify, FileLimit), review.Original), "备份未通过逐字节核对，已取消。");
                    }
                    backup = saved;
                    string receipt = Path.ChangeExtension(saved, ".txt");
                    byte[] record = Utf8.GetBytes("原文件路径  " + path + "\r\n原文件备份  " + name +
                        "\r\n原文件校验值（256 位）  " + Digest(review.Original) + "\r\n目标提交  " + review.Commit +
                        "\r\n目标内容校验值（256 位）  " + Digest(review.Target) +
                        "\r\n此记录证明备份已核对。恢复前请另存当前文件，再把备份复制回原文件路径。\r\n");
                    using (var log = new FileStream(receipt, FileMode.CreateNew, FileAccess.ReadWrite, FileShare.Read, 4096, FileOptions.WriteThrough)) {
                        CheckHandle(log.SafeFileHandle, receipt, false);
                        ReplaceBytes(log, record);
                    }
                    using (var check = new Pins()) Need(new Revision(repo.Meta, check).Key == item.Key, Changed);
                    Idle(repo.Meta);
                    Need(CheckHandle(file.SafeFileHandle, path, false).Stamp == review.Stamp &&
                         Same(ReadAll(file, FileLimit), review.Original), Changed);
                    try { ReplaceBytes(file, review.Target); }
                    catch {
                        try { ReplaceBytes(file, review.Original); }
                        catch { throw new Refusal("写入中断，自动还原未能核实。请立即从备份恢复原文件。"); }
                        throw new Refusal("回退未完成，已还原并核对操作前内容。");
                    }
                }
            }
            return backup;
        } catch (Exception e) {
            if (backup != null) throw new Refusal(Explain(e) + "\n原文件备份位于 " + backup);
            throw;
        }
    }

    static string Display(string text) {
        var result = new StringBuilder();
        foreach (char c in text ?? "")
            result.Append(Char.IsControl(c) || Char.GetUnicodeCategory(c) == UnicodeCategory.Format ||
                          c == '\u2028' || c == '\u2029' ? '\uFFFD' : c);
        return result.ToString();
    }
    static Brush Paint(byte r, byte g, byte b) {
        var brush = new SolidColorBrush(Color.FromRgb(r, g, b));
        brush.Freeze(); return brush;
    }
    static readonly Brush Ink = Paint(31,32,34), Muted = Paint(99,92,85), Line = Paint(222,216,208),
        Warm = Paint(249,247,244), Clay = Paint(155,63,48), Added = Paint(31,92,62),
        Green = Paint(230,246,236), Red = Paint(253,236,230);
    static TextBlock Caption(string text, double size, Brush color) {
        return new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap, FontSize = size, Foreground = color,
            VerticalAlignment = VerticalAlignment.Center };
    }
    static Button ActionButton(string title, bool accent) {
        var b = new Button { Content = title, Padding = new Thickness(13,6,13,6), MinHeight = 33,
            Background = accent ? Clay : Brushes.White, Foreground = accent ? Brushes.White : Ink,
            BorderBrush = accent ? Clay : Line, Margin = new Thickness(8,0,0,0), VerticalAlignment = VerticalAlignment.Center };
        AutomationProperties.SetName(b, title);
        return b;
    }
    static StackPanel Row() { return new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center }; }
    static Grid Layout(params double[] heights) {
        var panel = new Grid();
        foreach (var n in heights) panel.RowDefinitions.Add(new RowDefinition { Height = n == 0 ? GridLength.Auto :
            (n < 0 ? new GridLength(1, GridUnitType.Star) : new GridLength(n)) });
        return panel;
    }
    static void Put(Grid panel, UIElement item, int row, int column = 0) {
        Grid.SetRow(item, row); Grid.SetColumn(item, column);
        panel.Children.Add(item);
    }
    static Window Surface(Window owner, string title, double width, double height) {
        var window = new Window { Title = title, Width = Math.Min(width, SystemParameters.WorkArea.Width),
            Height = Math.Min(height, SystemParameters.WorkArea.Height), ShowInTaskbar = owner == null,
            WindowStartupLocation = owner == null ? WindowStartupLocation.CenterScreen : WindowStartupLocation.CenterOwner,
            Background = Brushes.White, Foreground = Ink, FontFamily = new FontFamily("Microsoft YaHei UI, Segoe UI"),
            FontSize = 14, UseLayoutRounding = true };
        if (owner != null) window.Owner = owner;
        return window;
    }
    static Window Confirmation(Window owner, Review review) {
        var dialog = Surface(owner, "确认回退所选文件", 565, 395);
        var body = Layout(-1, 0, 14, 0);
        body.Margin = new Thickness(22);
        var info = new StackPanel();
        var title = Caption("回退整个文件的未暂存修改？", 19, Ink);
        title.FontWeight = FontWeights.SemiBold;
        info.Children.Add(title);
        var file = Caption(review.Item.DisplayName, 15, Clay);
        file.FontWeight = FontWeights.SemiBold;
        file.Margin = new Thickness(0,9,0,8);
        info.Children.Add(file);
        info.Children.Add(Caption("此操作会覆盖工作区内这份文件的全部未暂存修改，包括此前的手动编辑。无法自动区分本次任务和旧改动。", 14, Ink));
        var detail = Caption("目标提交  " + review.Commit.Substring(0,12) + "    原内容指纹  " + Digest(review.Original).Substring(0,12)
            + "\n写入前会再次核对原文件和暂存区，并在以下目录验证完整备份。\n" + review.Backup, 13, Muted);
        detail.Margin = new Thickness(0,10,0,6);
        info.Children.Add(detail);
        Put(body, new ScrollViewer { Content = info, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }, 0);
        const string ack = "我已核对整份差异，确认没有需要保留的旧改动。";
        var agree = new CheckBox { Content = Caption(ack, 14, Ink), VerticalContentAlignment = VerticalAlignment.Center,
            Margin = new Thickness(0,10,0,0), IsChecked = false };
        AutomationProperties.SetName(agree, ack);
        Put(body, agree, 1);
        var actions = Row();
        actions.HorizontalAlignment = HorizontalAlignment.Right;
        var cancel = ActionButton("取消", false);
        cancel.IsCancel = cancel.IsDefault = true;
        var confirm = ActionButton("备份并回退", true);
        confirm.IsEnabled = false;
        agree.Checked += delegate { confirm.IsEnabled = true; };
        agree.Unchecked += delegate { confirm.IsEnabled = false; };
        confirm.Click += delegate { if (agree.IsChecked == true) dialog.DialogResult = true; };
        cancel.Click += delegate { dialog.DialogResult = false; };
        actions.Children.Add(cancel); actions.Children.Add(confirm); Put(body, actions, 3);
        dialog.Content = body;
        dialog.Loaded += delegate { cancel.Focus(); };
        return dialog;
    }
    static void Render(RichTextBox box, string text, bool diff) {
        var doc = new FlowDocument { PagePadding = new Thickness(12,10,12,10), FontSize = 14,
            FontFamily = diff ? new FontFamily("Consolas, Microsoft YaHei UI") : new FontFamily("Microsoft YaHei UI"),
            Foreground = diff ? Ink : Muted, LineHeight = 22 };
        if (!diff) doc.Blocks.Add(new Paragraph(new Run(text)) { Margin = new Thickness(0) });
        else foreach (string line in text.Split('\n')) {
            var p = new Paragraph(new Run(line)) { Margin = new Thickness(0), Padding = new Thickness(4,0,3,0) };
            if (line.StartsWith("+", StringComparison.Ordinal)) { p.Foreground = Added; p.Background = Green; }
            else if (line.StartsWith("-", StringComparison.Ordinal)) { p.Foreground = Clay; p.Background = Red; }
            else if (line.StartsWith("@@", StringComparison.Ordinal)) { p.Foreground = Muted; p.Background = Warm; p.FontWeight = FontWeights.SemiBold; }
            doc.Blocks.Add(p);
        }
        box.Document = doc;
        box.ScrollToHome();
    }
    static DataTemplate NameTemplate() {
        var stack = new FrameworkElementFactory(typeof(StackPanel));
        stack.SetValue(FrameworkElement.MarginProperty, new Thickness(5,5,5,6));
        var file = new FrameworkElementFactory(typeof(TextBlock));
        file.SetBinding(TextBlock.TextProperty, new Binding("DisplayName"));
        file.SetValue(TextBlock.TextWrappingProperty, TextWrapping.Wrap);
        var label = new FrameworkElementFactory(typeof(TextBlock));
        label.SetBinding(TextBlock.TextProperty, new Binding("DisplayState"));
        label.SetValue(TextBlock.FontSizeProperty, 12.0);
        label.SetValue(TextBlock.TextWrappingProperty, TextWrapping.Wrap);
        label.SetValue(FrameworkElement.MarginProperty, new Thickness(0,3,0,0));
        stack.AppendChild(file); stack.AppendChild(label);
        return new DataTemplate { VisualTree = stack };
    }
    sealed class PanelView {
        readonly Window window;
        readonly string root, backup;
        readonly bool permission;
        readonly ListBox list = new ListBox { BorderBrush = Line, Background = Warm, IsSynchronizedWithCurrentItem = false,
            ItemTemplate = NameTemplate(), HorizontalContentAlignment = HorizontalAlignment.Stretch };
        readonly TextBox search = new TextBox { Padding = new Thickness(6,4,6,4), BorderBrush = Line };
        readonly TextBlock summary = Caption("", 14, Ink), title = Caption("文件差异", 15, Ink), note = Caption("", 13, Muted);
        readonly RadioButton work = new RadioButton { Content = "未暂存", IsChecked = true, VerticalContentAlignment = VerticalAlignment.Center };
        readonly RadioButton staged = new RadioButton { Content = "已暂存", Margin = new Thickness(18,0,0,0), VerticalContentAlignment = VerticalAlignment.Center };
        readonly RichTextBox details = new RichTextBox { IsReadOnly = true, IsReadOnlyCaretVisible = true, IsUndoEnabled = false,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto, BorderBrush = Line, Background = Brushes.White, AllowDrop = false };
        readonly TextBox receipt = new TextBox { IsReadOnly = true, Visibility = Visibility.Collapsed, BorderBrush = Line,
            Background = Warm, TextWrapping = TextWrapping.Wrap, Padding = new Thickness(8,5,8,5), MaxHeight = 83,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Margin = new Thickness(0,10,0,0) };
        readonly Button refresh = ActionButton("刷新", false), rollback = ActionButton("回退所选文件…", true), close = ActionButton("关闭", false);
        readonly SemaphoreSlim serial = new SemaphoreSlim(1,1);
        List<Entry> entries = new List<Entry>();
        Review preview;
        int version;
        bool writing, closed;
        internal PanelView(Window owner, string workspace, string backupRoot, bool canRestore) {
            root = workspace; backup = backupRoot; permission = canRestore;
            window = Surface(owner, "本地变更审阅", 985, 680);
            window.MinWidth = 700; window.MinHeight = 480;
            var body = Layout(0, 0, 12, 0, 10, -1, 0, 14, 0);
            body.Margin = new Thickness(22,18,22,18);
            var heading = Caption("本地变更", 22, Ink); heading.FontWeight = FontWeights.SemiBold;
            Put(body, heading, 0);
            var scope = Caption("整个工作区的当前变更，可能包含其他任务或手动编辑。按本机原始内容比较，跳过子模块。", 13, Muted);
            scope.Margin = new Thickness(0,4,0,0); Put(body, scope, 1);
            var location = Caption(Display(root), 13, Muted);
            location.TextWrapping = TextWrapping.NoWrap; location.TextTrimming = TextTrimming.CharacterEllipsis;
            location.MaxWidth = 520; location.ToolTip = Display(root);
            location.HorizontalAlignment = HorizontalAlignment.Right;
            Put(body, location, 0);
            var toolbar = new DockPanel();
            DockPanel.SetDock(refresh, Dock.Right); toolbar.Children.Add(refresh); toolbar.Children.Add(summary);
            Put(body, toolbar, 3);
            var split = new Grid();
            split.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(31, GridUnitType.Star), MinWidth = 195 });
            split.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(14) });
            split.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(69, GridUnitType.Star) });
            Put(body, split, 5);
            var left = Layout(0, 8, -1); Put(split, left, 0);
            var filter = new DockPanel();
            var label = Caption("筛选文件", 13, Muted); label.Margin = new Thickness(0,0,8,0);
            filter.Children.Add(label); filter.Children.Add(search);
            Put(left, filter, 0);
            ScrollViewer.SetHorizontalScrollBarVisibility(list, ScrollBarVisibility.Disabled);
            Put(left, list, 2);
            var right = Layout(0, 34, -1); Put(split, right, 0, 2);
            title.FontWeight = FontWeights.SemiBold;
            title.TextTrimming = TextTrimming.CharacterEllipsis;
            title.TextWrapping = TextWrapping.NoWrap;
            Put(right, title, 0);
            var modes = Row(); modes.Children.Add(work); modes.Children.Add(staged);
            var legend = Caption("＋ 新增行    − 删除行", 12, Muted);
            legend.Margin = new Thickness(22,0,0,0); modes.Children.Add(legend);
            Put(right, modes, 1); Put(right, details, 2);
            Put(body, receipt, 6);
            var footer = new DockPanel();
            var actions = Row();
            actions.Children.Add(rollback); actions.Children.Add(close);
            DockPanel.SetDock(actions, Dock.Right); footer.Children.Add(actions); footer.Children.Add(note);
            Put(body, footer, 8);
            AutomationProperties.SetName(search, "按文件路径筛选变更");
            AutomationProperties.SetName(list, "工作区变更文件");
            AutomationProperties.SetName(details, "所选文件差异，行首加号表示新增，减号表示删除");
            AutomationProperties.SetName(receipt, "回退结果和备份路径，可复制");
            AutomationProperties.SetHelpText(work, "比较暂存区与本地文件");
            AutomationProperties.SetHelpText(staged, "比较当前提交与暂存区");
            AutomationProperties.SetHelpText(rollback, "需另行确认，回退前先保存完整备份");
            close.IsCancel = true;
            close.Click += delegate { if (!writing) window.Close(); };
            refresh.Click += delegate { Reload(); };
            search.TextChanged += delegate { Filter(); };
            list.SelectionChanged += delegate { Choose(true); };
            work.Click += delegate { Choose(false); };
            staged.Click += delegate { Choose(false); };
            rollback.Click += delegate { RestoreSelected(); };
            window.Closing += delegate(object s, System.ComponentModel.CancelEventArgs e) { if (writing) e.Cancel = true; };
            window.Closed += delegate { closed = true; ++version; };
            window.PreviewKeyDown += delegate(object s, KeyEventArgs e) {
                if (writing) return;
                if (e.Key == Key.F5 && refresh.IsEnabled) { Reload(); e.Handled = true; }
                if (e.Key == Key.F && Keyboard.Modifiers == ModifierKeys.Control && search.IsEnabled) {
                    search.Focus(); search.SelectAll(); e.Handled = true;
                }
            };
            window.Content = body;
            window.Loaded += delegate { Reload(); };
            Reset("正在准备本地审阅。");
        }
        internal Window Window { get { return window; } }
        void Reset(string text) {
            ++version; preview = null;
            rollback.IsEnabled = work.IsEnabled = staged.IsEnabled = false;
            note.Text = permission ? "仅可回退未暂存的单个普通文本文件。" : "当前权限仅允许审阅。";
            title.Text = "文件差异"; title.ToolTip = null;
            Render(details, text, false);
        }
        void Filter() {
            list.SelectedIndex = -1;
            string term = search.Text.Trim();
            list.ItemsSource = entries.FindAll(x => x.Name.IndexOf(term, StringComparison.OrdinalIgnoreCase) >= 0);
            Reset(entries.Count == 0 ? "没有发现变更。" : list.Items.Count == 0 ? "没有符合条件的文件。" : "请选择左侧文件，查看对应差异。");
        }
        async void Reload() {
            if (writing || closed) return;
            list.ItemsSource = null; entries.Clear();
            refresh.IsEnabled = list.IsEnabled = search.IsEnabled = false;
            Reset("正在读取本地工作区…");
            summary.Text = "正在核对文件状态…";
            int ticket = version;
            await serial.WaitAsync();
            try {
                if (closed || ticket != version) return;
                var result = await Task.Run(() => Scan(root));
                if (closed || ticket != version) return;
                entries = result;
                summary.Text = "共 " + entries.Count + " 个文件     已暂存 " + entries.FindAll(e => e.Staged).Count +
                    "     未暂存 " + entries.FindAll(e => e.Unstaged).Count + "     未跟踪 " + entries.FindAll(e => e.Code == "??").Count;
                Filter(); list.IsEnabled = search.IsEnabled = true;
            } catch (Exception e) {
                if (!closed) { summary.Text = "无法读取本地变更"; Reset(Explain(e)); }
            } finally { serial.Release(); if (!closed) refresh.IsEnabled = true; }
        }
        async void Choose(bool resetTab) {
            if (closed || writing) return;
            var selected = list.SelectedItem as Entry;
            if (selected == null) { Reset("请选择左侧文件，查看对应差异。"); return; }
            int ticket = ++version;
            rollback.IsEnabled = false; preview = null;
            work.IsEnabled = selected.Unstaged; staged.IsEnabled = selected.Staged;
            if (resetTab) {
                work.IsChecked = selected.Unstaged;
                staged.IsChecked = !selected.Unstaged && selected.Staged;
            }
            bool cached = staged.IsChecked == true;
            title.Text = selected.DisplayName; title.ToolTip = selected.DisplayName;
            note.Text = "正在核对所选文件…";
            Render(details, "正在读取差异…", false);
            await Task.Delay(100);
            if (closed || ticket != version) return;
            await serial.WaitAsync();
            try {
                if (closed || ticket != version) return;
                var result = await Task.Run(() => Preview(root, backup, permission, selected, cached));
                if (closed || ticket != version) return;
                Render(details, result.Diff, selected.Code != "??");
                note.Text = result.Why ?? "回退会覆盖这份文件的全部未暂存修改，请先检查是否有旧改动。";
                preview = result;
                rollback.IsEnabled = result.Allowed;
            } catch (Exception e) {
                if (!closed && ticket == version) { Render(details, Explain(e), false); note.Text = "未能完整核对，不能回退。"; }
            } finally { serial.Release(); }
        }
        async void RestoreSelected() {
            var chosen = preview;
            if (writing || chosen == null || !chosen.Allowed || list.SelectedItem != chosen.Item || staged.IsChecked == true) return;
            if (Confirmation(window, chosen).ShowDialog() != true || preview != chosen || list.SelectedItem != chosen.Item) return;
            writing = true; ++version;
            ((UIElement)window.Content).IsEnabled = false;
            note.Text = "正在再次核对并备份原文件…";
            try {
                string saved = await Task.Run(() => Restore(chosen, root, backup, permission, true));
                receipt.Text = "已回退 " + chosen.Item.DisplayName + "。原文件的完整备份可复制回原路径。\n" + saved;
            } catch (Exception e) { receipt.Text = Explain(e); }
            finally {
                writing = false;
                ((UIElement)window.Content).IsEnabled = true; receipt.Visibility = Visibility.Visible;
                Reload();
            }
        }
    }
    internal static void Open(Window owner, string workspace, string backupRoot, bool canRestore) {
        new PanelView(owner, workspace, backupRoot, canRestore).Window.ShowDialog();
    }
}
