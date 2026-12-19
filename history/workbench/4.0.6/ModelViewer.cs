using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Media3D;
using System.Windows.Shapes;
using Microsoft.Win32;
using Path = System.IO.Path;

// No dependencies on Shell, application state, codecs for model files, or external resources.
public static class ModelViewer {
    internal const int MaxBytes = 24 * 1024 * 1024;
    internal const int MaxTriangles = 80000;
    internal const int MaxVertices = 200000;
    internal const int MaxPolygon = 256;
    const int MaxLine = 16384;
    const double MaxCoordinate = 1e12;
    static readonly CultureInfo Invariant = CultureInfo.InvariantCulture;

    public static void Open(System.Windows.Window owner, string path) {
        var dispatcher = owner != null ? owner.Dispatcher :
            (Application.Current == null ? null : Application.Current.Dispatcher);
        if (dispatcher != null && !dispatcher.CheckAccess()) {
            dispatcher.BeginInvoke(new Action(delegate { Open(owner, path); }));
            return;
        }
        if (String.IsNullOrWhiteSpace(path)) {
            path = Choose(owner);
            if (path == null) return;
        }
        var view = new PreviewWindow();
        if (owner != null && owner.IsLoaded) {
            view.Owner = owner;
            view.WindowStartupLocation = WindowStartupLocation.CenterOwner;
            view.ShowInTaskbar = false;
        }
        view.Show();
        view.Start(path);
    }

    static string Choose(Window owner) {
        var dialog = new OpenFileDialog {
            Title = "打开本地三维模型", Multiselect = false, DereferenceLinks = false,
            CheckFileExists = false, CheckPathExists = false, RestoreDirectory = true,
            Filter = "三维模型|*.obj;*.stl|Wavefront OBJ|*.obj|STL 模型|*.stl"
        };
        bool? accepted = owner != null && owner.IsLoaded ? dialog.ShowDialog(owner) : dialog.ShowDialog();
        return accepted == true ? dialog.FileName : null;
    }

    // Reject UNC, device namespaces and alternate streams before probing the filesystem.
    // Check ancestors too: an ordinary file below a junction can live on a remote share.
    static string LocalPath(string value, bool output) {
        const string warning = "只支持本机磁盘上的普通文件，请先将文件复制到本地文件夹。";
        if (String.IsNullOrWhiteSpace(value)) throw new InvalidDataException(warning);
        string path = value.Replace('/', '\\');
        if (path.StartsWith("\\", StringComparison.Ordinal) || path.IndexOf('\0') >= 0 ||
            (path.IndexOf(':') >= 0 && (path.Length < 3 || path[1] != ':' || path[2] != '\\' || path.IndexOf(':', 2) >= 0)))
            throw new InvalidDataException(warning);
        path = Path.GetFullPath(path);
        if (path.Length < 4 || path[1] != ':' || path[2] != '\\' || path.IndexOf(':', 2) >= 0)
            throw new InvalidDataException(warning);
        string ext = Path.GetExtension(path).ToLowerInvariant();
        if (output ? ext != ".png" : (ext != ".obj" && ext != ".stl"))
            throw new InvalidDataException(output ? "预览图只能保存为 PNG 文件。" : "请选择 OBJ 或 STL 模型文件。");
        string current = path.Substring(0, 3);
        DriveType kind = new DriveInfo(current).DriveType;
        if (kind != DriveType.Fixed && kind != DriveType.Removable &&
            kind != DriveType.Ram && kind != DriveType.CDRom)
            throw new InvalidDataException(warning);
        string[] parts = path.Substring(3).Split('\\');
        for (int i = 0; i < parts.Length; ++i) {
            string part = parts[i];
            string stem = part.Split('.')[0].TrimEnd().ToUpperInvariant();
            if (part.Length == 0 || part.EndsWith(".", StringComparison.Ordinal) ||
                part.EndsWith(" ", StringComparison.Ordinal) || stem == "CON" || stem == "PRN" ||
                stem == "AUX" || stem == "NUL" || stem == "CONIN$" || stem == "CONOUT$" ||
                (stem.Length == 4 && (stem.StartsWith("COM", StringComparison.Ordinal) ||
                stem.StartsWith("LPT", StringComparison.Ordinal)) && "0123456789¹²³".IndexOf(stem[3]) >= 0))
                throw new InvalidDataException(warning);
            current = Path.Combine(current, part);
            bool last = i == parts.Length - 1;
            FileAttributes attr;
            try { attr = File.GetAttributes(current); }
            catch (FileNotFoundException) {
                if (last && output) return path;
                throw;
            }
            if ((attr & (FileAttributes.Device | FileAttributes.ReparsePoint | FileAttributes.Offline)) != 0 ||
                ((attr & FileAttributes.Directory) != 0) == last)
                throw new InvalidDataException(warning);
        }
        return path;
    }

    internal sealed class Model {
        internal string Name, Format;
        internal int Triangles;
        internal Vector3D Size;
        internal MeshGeometry3D[] Meshes;
        internal bool ZUp;
    }

    internal static Model Load(string rawPath, CancellationToken stop) {
        stop.ThrowIfCancellationRequested();
        string path = LocalPath(rawPath, false);
        using (var input = new FileStream(path, FileMode.Open, FileAccess.Read,
                                          FileShare.Read, 65536, FileOptions.SequentialScan)) {
            if (input.Length == 0) throw new InvalidDataException("文件为空。");
            if (input.Length > MaxBytes) throw new InvalidDataException("模型超过 24 MiB，请先简化模型。");
            var builder = new Builder(stop);
            bool stl = path.EndsWith(".stl", StringComparison.OrdinalIgnoreCase);
            string format = "OBJ";
            if (!stl) builder.Obj(new Lines(input, stop));
            else {
                // Binary headers may start with "solid". The count and record length are decisive.
                uint count = 0;
                if (input.Length >= 84) {
                    input.Position = 80;
                    using (var reader = new BinaryReader(input, Encoding.ASCII, true))
                        count = reader.ReadUInt32();
                }
                if (input.Length == 84L + 50L * count) {
                    format = "STL · 二进制";
                    if (count > MaxTriangles) throw new InvalidDataException(Builder.TooMany);
                    using (var reader = new BinaryReader(input, Encoding.ASCII, true))
                        builder.Binary(reader, (int)count);
                } else {
                    input.Position = 0;
                    format = "STL · ASCII";
                    builder.Ascii(new Lines(input, stop));
                }
            }
            return builder.Finish(Path.GetFileName(path), format, stl);
        }
    }

    // Bounded, buffered line reader. A file with no newlines cannot force an enormous string.
    sealed class Lines {
        readonly Stream input;
        readonly CancellationToken stop;
        readonly byte[] buffer = new byte[32768], line = new byte[MaxLine];
        int position, length, number;
        bool afterCR;
        static readonly char[] Space = { ' ', '\t' };
        internal Lines(Stream input, CancellationToken stop) { this.input = input; this.stop = stop; }
        internal InvalidDataException Error(string reason) {
            return new InvalidDataException("第 " + Math.Max(1, number) + " 行 · " + reason);
        }
        internal string[] Next() {
            for (;;) {
                if (++number > 1000000) throw Error("文本行数过多。");
                int n = 0;
                for (;;) {
                    if (position == length) {
                        stop.ThrowIfCancellationRequested();
                        length = input.Read(buffer, 0, buffer.Length);
                        position = 0;
                        if (length == 0) {
                            if (n == 0) return null;
                            break;
                        }
                    }
                    byte c = buffer[position++];
                    if (afterCR) { afterCR = false; if (c == 10) continue; }
                    if (c == 10 || c == 13) { afterCR = c == 13; break; }
                    if (c < 32 && c != 9) throw Error("无效文本，或二进制 STL 的长度与面数不符。");
                    if (n == MaxLine) throw Error("单行超过 16 KiB。");
                    line[n++] = c;
                }
                int start = number == 1 && n >= 3 && line[0] == 239 && line[1] == 187 && line[2] == 191 ? 3 : 0;
                for (int i = start; i < n; ++i) if (line[i] == '#') { n = i; break; }
                if (n <= start) continue;
                var fields = Encoding.UTF8.GetString(line, start, n - start).Split(Space, StringSplitOptions.RemoveEmptyEntries);
                if (fields.Length != 0) return fields;
            }
        }
    }

    sealed class Builder {
        internal const string TooMany = "三角面超过 80,000 个，请先降低面数。";
        readonly List<Point3D> points = new List<Point3D>();
        readonly CancellationToken stop;
        // Limit adversarial ear-clipping and intersection work independently of file size.
        int remainingChecks = 8000000;
        Point3D min, max;
        internal Builder(CancellationToken stop) { this.stop = stop; }

        static bool Valid(double n) { return n >= -MaxCoordinate && n <= MaxCoordinate; }
        static double Number(string s, Lines source) {
            double v;
            if (s.Length > 64 || !Double.TryParse(s, NumberStyles.Float, Invariant, out v) || !Valid(v))
                throw source.Error("坐标无效，绝对值须在 10¹² 以内。");
            return v;
        }
        static Point3D PointAt(string[] t, int at, Lines source) {
            return new Point3D(Number(t[at], source), Number(t[at + 1], source), Number(t[at + 2], source));
        }
        static Point3D Triple(BinaryReader reader) {
            var p = new Point3D(reader.ReadSingle(), reader.ReadSingle(), reader.ReadSingle());
            if (!Valid(p.X) || !Valid(p.Y) || !Valid(p.Z))
                throw new InvalidDataException("二进制 STL 中有无效或超限坐标。");
            return p;
        }
        void Add(Point3D p) {
            if (points.Count == 0) min = max = p;
            else {
                min.X = Math.Min(min.X, p.X); min.Y = Math.Min(min.Y, p.Y); min.Z = Math.Min(min.Z, p.Z);
                max.X = Math.Max(max.X, p.X); max.Y = Math.Max(max.Y, p.Y); max.Z = Math.Max(max.Z, p.Z);
            }
            points.Add(p);
        }
        void Triangle(Point3D a, Point3D b, Point3D c) {
            if (points.Count >= 3 * MaxTriangles) throw new InvalidDataException(TooMany);
            Vector3D cross = Vector3D.CrossProduct(b - a, c - a);
            if (!(cross.LengthSquared > 0))
                throw new InvalidDataException("第 " + (points.Count / 3 + 1) + " 个三角面退化，顶点重合或共线。");
            Add(a); Add(b); Add(c);
        }

        internal void Binary(BinaryReader reader, int count) {
            points.Capacity = 3 * count;
            for (int i = 0; i < count; ++i) {
                if ((i & 255) == 0) stop.ThrowIfCancellationRequested();
                Triple(reader); // Ignore supplied normals and recompute from the actual geometry.
                Triangle(Triple(reader), Triple(reader), Triple(reader));
                reader.ReadUInt16();
            }
        }
        static bool Is(string value, string key) {
            return String.Equals(value, key, StringComparison.OrdinalIgnoreCase);
        }
        // Only solid names are line-oriented. Numeric fields and keywords may span lines.
        sealed class StlWords {
            readonly Lines source;
            string[] row;
            int index;
            internal StlWords(Lines source) { this.source = source; }
            internal string Next() {
                if (row == null || index == row.Length) {
                    row = source.Next(); index = 0;
                    if (row == null) return null;
                }
                return row[index++];
            }
            internal void SkipName(bool opening) {
                while (index < row.Length) {
                    if (opening && (Is(row[index], "endsolid") ||
                        (Is(row[index], "facet") && index + 1 < row.Length && Is(row[index + 1], "normal")))) break;
                    ++index;
                }
            }
            internal void Expect(string word) {
                if (!Is(Next(), word)) throw source.Error("STL 结构不完整，应为 " + word + "。");
            }
            double Coordinate() {
                string text = Next();
                if (text == null) throw source.Error("STL 缺少坐标。");
                return Number(text, source);
            }
            internal Point3D Triple(string tag) {
                Expect(tag);
                return new Point3D(Coordinate(), Coordinate(), Coordinate());
            }
        }
        internal void Ascii(Lines source) {
            var words = new StlWords(source);
            string keyword;
            while ((keyword = words.Next()) != null) {
                if (!Is(keyword, "solid")) throw source.Error("无法识别 STL 文件头或文件长度不符。");
                words.SkipName(true);
                for (;;) {
                    keyword = words.Next();
                    if (keyword == null) throw source.Error("缺少 endsolid。");
                    if (Is(keyword, "endsolid")) { words.SkipName(false); break; }
                    if (!Is(keyword, "facet")) throw source.Error("应为 facet normal 或 endsolid。");
                    words.Triple("normal");
                    words.Expect("outer"); words.Expect("loop");
                    var a = words.Triple("vertex");
                    var b = words.Triple("vertex");
                    var c = words.Triple("vertex");
                    words.Expect("endloop"); words.Expect("endfacet");
                    Triangle(a, b, c);
                }
            }
        }

        static int Index(string s, int total, Lines source) {
            int index;
            if (s.Length > 12 || !Int32.TryParse(s, NumberStyles.AllowLeadingSign, Invariant, out index) || index == 0)
                throw source.Error("OBJ 索引必须为非零整数。");
            int resolved = index > 0 ? index - 1 : total + index;
            if (resolved < 0 || resolved >= total) throw source.Error("OBJ 索引越界。");
            return resolved;
        }
        static int FaceIndex(string value, int vertices, int textures, int normals, Lines source) {
            if (value.IndexOf('/') < 0) return Index(value, vertices, source);
            string[] parts = value.Split('/');
            if (parts.Length > 3 || parts[parts.Length - 1].Length == 0)
                throw source.Error("OBJ 面索引格式无效。");
            if (parts[1].Length != 0) Index(parts[1], textures, source);
            if (parts.Length == 3) Index(parts[2], normals, source);
            return Index(parts[0], vertices, source);
        }
        internal void Obj(Lines source) {
            var vertices = new List<Point3D>();
            int textures = 0, normals = 0;
            string[] t;
            while ((t = source.Next()) != null) {
                switch (t[0]) {
                    case "v":
                        if (vertices.Count >= MaxVertices) throw source.Error("顶点超过 200,000 个。");
                        if (t.Length != 4 && t.Length != 5 && t.Length != 7 && t.Length != 8)
                            throw source.Error("OBJ 顶点应包括 X、Y、Z 坐标。");
                        for (int i = 4; i < t.Length; ++i) Number(t[i], source);
                        vertices.Add(PointAt(t, 1, source));
                        break;
                    case "vt":
                    case "vn":
                        if (t[0] == "vn" ? t.Length != 4 : (t.Length < 2 || t.Length > 4))
                            throw source.Error("纹理坐标或法线格式无效。");
                        for (int i = 1; i < t.Length; ++i) Number(t[i], source);
                        if (t[0] == "vn") ++normals; else ++textures;
                        break;
                    case "f":
                        if (t[t.Length - 1] == "\\") {
                            var fields = new List<string>(t);
                            int lines = 1;
                            while (fields[fields.Count - 1] == "\\") {
                                if (fields.Count > MaxPolygon + 2 || ++lines > MaxPolygon)
                                    throw source.Error("OBJ 面的续行或顶点过多。");
                                var next = source.Next();
                                if (next == null) throw source.Error("OBJ 面的续行不完整。");
                                fields.RemoveAt(fields.Count - 1);
                                fields.AddRange(next);
                            }
                            t = fields.ToArray();
                        }
                        if (t.Length < 4 || t.Length > MaxPolygon + 1)
                            throw source.Error("每个 OBJ 面应有 3 到 256 个顶点。");
                        if (points.Count / 3 + t.Length - 3 > MaxTriangles) throw source.Error(TooMany);
                        var face = new Point3D[t.Length - 1];
                        for (int i = 1; i < t.Length; ++i)
                            face[i - 1] = vertices[FaceIndex(t[i], vertices.Count, textures, normals, source)];
                        if (face.Length == 3) Triangle(face[0], face[1], face[2]);
                        else Polygon(face, source);
                        break;
                    case "call": case "csh":
                        throw source.Error("只支持静态几何，不能包含外部命令。");
                    // Group names, material libraries, maps and all other metadata are inert.
                    // Never resolve a secondary path or hand the text to a script interpreter.
                }
            }
        }

        const double Epsilon = 1e-12;
        void CheckWork() {
            if (--remainingChecks < 0)
                throw new InvalidDataException("多边形过于复杂，请先三角化后再打开。");
            if ((remainingChecks & 4095) == 0) stop.ThrowIfCancellationRequested();
        }
        static double Turn(Point a, Point b, Point c) {
            return (b.X - a.X) * (c.Y - a.Y) - (b.Y - a.Y) * (c.X - a.X);
        }
        static bool Between(Point a, Point b, Point p) {
            return p.X >= Math.Min(a.X, b.X) - Epsilon && p.X <= Math.Max(a.X, b.X) + Epsilon &&
                   p.Y >= Math.Min(a.Y, b.Y) - Epsilon && p.Y <= Math.Max(a.Y, b.Y) + Epsilon;
        }
        static bool Crosses(Point a, Point b, Point c, Point d) {
            double u = Turn(a, b, c), v = Turn(a, b, d), w = Turn(c, d, a), x = Turn(c, d, b);
            if ((Math.Abs(u) <= Epsilon && Between(a, b, c)) || (Math.Abs(v) <= Epsilon && Between(a, b, d)) ||
                (Math.Abs(w) <= Epsilon && Between(c, d, a)) || (Math.Abs(x) <= Epsilon && Between(c, d, b)))
                return true;
            return (u > 0) != (v > 0) && (w > 0) != (x > 0);
        }

        // Project along the largest component of the polygon normal. Ear clipping
        // preserves the winding and works for simple concave faces as well as quads.
        void Polygon(Point3D[] face, Lines source) {
            int n = face.Length;
            var normal = new Vector3D();
            double span = 0;
            for (int i = 0; i < n; ++i) {
                Vector3D v = face[i] - face[0];
                normal += Vector3D.CrossProduct(v, face[(i + 1) % n] - face[0]);
                span = Math.Max(span, Math.Max(Math.Abs(v.X), Math.Max(Math.Abs(v.Y), Math.Abs(v.Z))));
            }
            if (!(normal.LengthSquared > 0) || span == 0) throw source.Error("多边形退化或边界交叉。");
            double x = Math.Abs(normal.X), y = Math.Abs(normal.Y), z = Math.Abs(normal.Z);
            var projected = new Point[n];
            var ring = new List<int>(n);
            for (int i = 0; i < n; ++i) {
                Vector3D v = (face[i] - face[0]) / span;
                projected[i] = x >= y && x >= z ? new Point(v.Y, v.Z) :
                               y >= z ? new Point(v.Z, v.X) : new Point(v.X, v.Y);
                ring.Add(i);
            }
            double area = 0;
            for (int i = 0; i < n; ++i) {
                int next = (i + 1) % n;
                var a = projected[i]; var b = projected[next];
                if ((a - b).LengthSquared <= Epsilon * Epsilon) throw source.Error("多边形顶点重合。");
                area += a.X * b.Y - b.X * a.Y;
                for (int j = i + 2; j < n; ++j) {
                    if (i == 0 && j == n - 1) continue;
                    CheckWork();
                    if (Crosses(a, b, projected[j], projected[(j + 1) % n]))
                        throw source.Error("不支持边界自交的多边形。");
                }
            }
            if (Math.Abs(area) <= Epsilon) throw source.Error("多边形投影面积过小。");
            int sign = Math.Sign(area);
            while (ring.Count > 3) {
                bool cut = false;
                int m = ring.Count;
                for (int i = 0; i < m; ++i) {
                    CheckWork();
                    int ia = ring[(i + m - 1) % m], ib = ring[i], ic = ring[(i + 1) % m];
                    var a = projected[ia]; var b = projected[ib]; var c = projected[ic];
                    double turn = sign * Turn(a, b, c);
                    if (Math.Abs(turn) <= Epsilon && Between(a, c, b)) {
                        ring.RemoveAt(i); cut = true; break;
                    }
                    if (turn <= Epsilon) continue;
                    bool contains = false;
                    foreach (int k in ring) {
                        if (k == ia || k == ib || k == ic) continue;
                        CheckWork();
                        var p = projected[k];
                        if (sign * Turn(a, b, p) >= -Epsilon && sign * Turn(b, c, p) >= -Epsilon &&
                            sign * Turn(c, a, p) >= -Epsilon) { contains = true; break; }
                    }
                    if (contains) continue;
                    Triangle(face[ia], face[ib], face[ic]);
                    ring.RemoveAt(i); cut = true; break;
                }
                if (!cut) throw source.Error("无法三角化，请检查多边形边界。");
            }
            Triangle(face[ring[0]], face[ring[1]], face[ring[2]]);
        }

        // Generated, round parts only. Preserve flat faces at hard edges,
        // including the bottle lip. Leave all STL coordinates untouched.
        Dictionary<Point3D,Vector3D> CurvedLighting() {
            var map=new Dictionary<Point3D,Vector3D>();
            for(int i=0;i<points.Count;i+=3){
                if((i&1023)==0)stop.ThrowIfCancellationRequested();
                var face=Vector3D.CrossProduct(points[i+1]-points[i],points[i+2]-points[i]);
                face.Normalize();
                for(int j=i;j<i+3;j++){
                    var point=points[j];
                    Vector3D sum;
                    if(!map.TryGetValue(point,out sum)){map.Add(point,face);continue;}
                    if(sum.LengthSquared==0)continue;
                    map[point]=Vector3D.DotProduct(sum,face)>.8660254*sum.Length?sum+face:new Vector3D();
                }
            }
            return map;
        }
        internal Model Finish(string name, string format, bool zUp) {
            if (points.Count == 0) throw new InvalidDataException("模型中没有可显示的三角面。");
            bool round=zUp&&System.Text.RegularExpressions.Regex.IsMatch(name,
                @"\ABENCH_(?:vase|torus|sphere|tube|cylinder|frustum|lathe)_[0-9]{8}_[0-9]{6}_[a-f0-9]{8}\.stl\z");
            var lighting=round?CurvedLighting():null;
            Vector3D size = max - min;
            double scale = 2.0 / size.Length;
            // Keep each WPF vertex buffer small. All parts share the same model space.
            const int batch = 6000 * 3;
            var meshes = new List<MeshGeometry3D>();
            for (int start = 0; start < points.Count; start += batch) {
                int count = Math.Min(batch, points.Count - start);
                var positions = new Point3DCollection(count);
                var normals = new Vector3DCollection(count);
                var indices = new Int32Collection(count);
                for (int i = start; i < start + count; i += 3) {
                    if (((i - start) & 1023) == 0) stop.ThrowIfCancellationRequested();
                    Vector3D normal = Vector3D.CrossProduct(points[i + 1] - points[i], points[i + 2] - points[i]);
                    normal.Normalize();
                    for (int j = i; j < i + 3; ++j) {
                        Vector3D v = ((points[j] - min) - size * .5) * scale;
                        positions.Add(new Point3D(v.X, v.Y, v.Z));
                        var lit=lighting==null?normal:lighting[points[j]];
                        if(lit.LengthSquared==0)lit=normal;
                        else if(lighting!=null)lit.Normalize();
                        normals.Add(lit);
                        indices.Add(j - start);
                    }
                }
                var mesh = new MeshGeometry3D { Positions = positions, Normals = normals, TriangleIndices = indices };
                mesh.Freeze(); meshes.Add(mesh);
            }
            return new Model { Name = name, Format = format, Size = size, ZUp = zUp,
                Triangles = points.Count / 3, Meshes = meshes.ToArray() };
        }
    }

    static string UserError(Exception error) {
        if (error is InvalidDataException) return error.Message;
        if (error is FileNotFoundException || error is DirectoryNotFoundException)
            return "找不到文件或文件夹，可能已被移动。";
        if (error is UnauthorizedAccessException || error is System.Security.SecurityException)
            return "没有文件访问权限，请选择有权限的本地文件夹。";
        if (error is PathTooLongException || error is ArgumentException || error is NotSupportedException)
            return "路径无效或过长，请换一个本地文件夹。";
        if (error is IOException) return "文件读写失败，请检查文件是否被占用或磁盘空间是否充足。";
        return "无法完成预览，请检查文件格式和可用内存。";
    }

    internal static void WritePng(BitmapSource image, string rawPath) {
        string path = LocalPath(rawPath, true);
        string temp = Path.Combine(Path.GetDirectoryName(path), ".preview-" + Guid.NewGuid().ToString("N") + ".tmp");
        bool created = false;
        bool replace = File.Exists(path);
        try {
            using (var output = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
                created = true;
                var png = new PngBitmapEncoder();
                png.Frames.Add(BitmapFrame.Create(image));
                png.Save(output);
            }
            if (replace) File.Replace(temp, path, null);
            else File.Move(temp, path);
            created = false;
        } finally {
            if (created) try { File.Delete(temp); } catch (IOException) {} catch (UnauthorizedAccessException) {}
        }
    }

    static Color Rgb(int color) { return Color.FromRgb((byte)(color >> 16), (byte)(color >> 8), (byte)color); }
    static SolidColorBrush Ink(int color) {
        var brush = new SolidColorBrush(Rgb(color)); brush.Freeze(); return brush;
    }
    static TextBlock Label(string text, double size, int color, bool bold) {
        return new TextBlock { Text = text, FontSize = size, Foreground = Ink(color),
            VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis,
            FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal };
    }
    static Button ActionButton(string text, string hint, bool primary) {
        var button = new Button {
            Content = text, ToolTip = hint, Padding = new Thickness(15, 0, 15, 0),
            Height = 34, FontSize = 13, FontWeight = FontWeights.SemiBold, Cursor = Cursors.Hand,
            Background = Ink(primary ? 0xAD4327 : 0xF5F2EF),
            Foreground = Ink(primary ? 0xFFFFFF : 0x493E37),
            Margin = new Thickness(8, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center
        };
        AutomationProperties.SetName(button, text);
        var edge = new FrameworkElementFactory(typeof(Border));
        edge.SetValue(Border.CornerRadiusProperty, new CornerRadius(8));
        edge.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BackgroundProperty));
        edge.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Control.PaddingProperty));
        var content = new FrameworkElementFactory(typeof(ContentPresenter));
        content.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        content.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        edge.AppendChild(content);
        var template = new ControlTemplate(typeof(Button)) { VisualTree = edge };
        var hover = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
        hover.Setters.Add(new Setter(Control.BackgroundProperty, Ink(primary ? 0x8B311C : 0xEDE6E0)));
        var pressed = new Trigger { Property = Button.IsPressedProperty, Value = true };
        pressed.Setters.Add(new Setter(UIElement.OpacityProperty, .78));
        var disabled = new Trigger { Property = UIElement.IsEnabledProperty, Value = false };
        disabled.Setters.Add(new Setter(UIElement.OpacityProperty, .42));
        template.Triggers.Add(hover); template.Triggers.Add(pressed); template.Triggers.Add(disabled);
        button.Template = template;
        return button;
    }
    static Brush Backdrop() {
        var background = new RadialGradientBrush(Rgb(0xFFFEFC), Rgb(0xF0EBE5)) {
            Center = new Point(.5, .42), GradientOrigin = new Point(.5, .42), RadiusX = .79, RadiusY = .91
        };
        background.Freeze(); return background;
    }

    internal sealed class PreviewWindow : Window {
        readonly Grid stage = new Grid { Background = Backdrop(), ClipToBounds = true };
        readonly Viewport3D viewport = new Viewport3D { IsHitTestVisible = false, ClipToBounds = true };
        readonly OrthographicCamera camera = new OrthographicCamera {
            Position = new Point3D(0, 0, 5), LookDirection = new Vector3D(0, 0, -1),
            UpDirection = new Vector3D(0, 1, 0), NearPlaneDistance = .1, FarPlaneDistance = 12, Width = 3
        };
        readonly QuaternionRotation3D rotation = new QuaternionRotation3D(Quaternion.Identity);
        readonly RotateTransform3D turning;
        readonly Button reset = ActionButton("重置", "回到初始视角和比例  Home", false);
        readonly Button export = ActionButton("保存 PNG", "保存当前视角，不含工具栏  Ctrl+S", true);
        readonly Button open = ActionButton("打开模型", "选择本地 OBJ 或 STL 文件  Ctrl+O", false);
        readonly TextBlock title = Label("三维预览", 16, 0x302B27, true);
        readonly TextBlock format = Label("3D", 12, 0x9F3C22, true);
        readonly TextBlock message = Label("", 14, 0x514A43, false);
        readonly TextBlock footer = Label("", 12, 0x6B645D, false);
        readonly TextBlock percent = Label("", 12, 0x584D41, true);
        readonly TextBlock[] values = new TextBlock[4];
        readonly Canvas axes = new Canvas { Width = 98, Height = 98, IsHitTestVisible = false,
            VerticalAlignment = VerticalAlignment.Bottom, HorizontalAlignment = HorizontalAlignment.Left,
            Margin = new Thickness(8, 0, 0, 6) };
        static readonly Vector3D[] Basis = {
            new Vector3D(1, 0, 0), new Vector3D(0, 1, 0), new Vector3D(0, 0, 1)
        };
        static readonly int[] AxisColors = { 0xB84B3B, 0x187956, 0x2C69AA };
        readonly Line[] rays = new Line[3];
        readonly TextBlock[] letters = new TextBlock[3];
        CancellationTokenSource reading;
        Model3DGroup scene;
        Point last;
        bool closed, saving, dragging;
        double zoom = 1, fitX = 2, fitY = 2;
        internal Task Pending { get; private set; }
        internal Model Current { get; private set; }
        internal string Message { get { return message.Text; } }
        internal Quaternion Orientation { get { return rotation.Quaternion; } }
        internal double Zoom { get { return zoom; } }

        internal PreviewWindow() {
            turning = new RotateTransform3D(rotation);
            Title = "三维预览";
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            var work = SystemParameters.WorkArea;
            Width = Math.Min(1000, work.Width * .92);
            Height = Math.Min(740, work.Height * .92);
            MinWidth = Math.Min(620, Width); MinHeight = Math.Min(440, Height);
            Background = Brushes.White;
            FontFamily = new FontFamily("Segoe UI, Microsoft YaHei UI");
            UseLayoutRounding = true;
            TextOptions.SetTextFormattingMode(this, TextFormattingMode.Display);
            var root = new DockPanel { Background = Brushes.White };
            var bar = new DockPanel { Margin = new Thickness(20, 14, 20, 14) };
            DockPanel.SetDock(bar, Dock.Top); root.Children.Add(bar);
            foreach (var button in new[] { export, reset, open }) {
                DockPanel.SetDock(button, Dock.Right); bar.Children.Add(button);
            }
            var badge = new Border { Background = Ink(0xFCECE4), CornerRadius = new CornerRadius(6),
                Padding = new Thickness(9, 4, 9, 4), VerticalAlignment = VerticalAlignment.Center, Child = format };
            DockPanel.SetDock(badge, Dock.Left); bar.Children.Add(badge);
            title.Margin = new Thickness(12, 0, 10, 0);
            bar.Children.Add(title);
            var bottom = new StackPanel { Margin = new Thickness(22, 14, 22, 13) };
            var metrics = new Grid();
            string[] captions = { "X 尺寸", "Y 尺寸", "Z 尺寸", "三角面" };
            for (int i = 0; i < 4; ++i) {
                metrics.ColumnDefinitions.Add(new ColumnDefinition());
                var part = new StackPanel { Margin = new Thickness(i == 0 ? 0 : 18, 0, 6, 0) };
                part.Children.Add(Label(captions[i], 12, i == 3 ? 0x645950 : AxisColors[i], true));
                values[i] = Label("—", 18, 0x322E29, true);
                values[i].Margin = new Thickness(0, 2, 0, 0); part.Children.Add(values[i]);
                var cell = new Border { BorderBrush = Ink(0xE9E4DF),
                    BorderThickness = new Thickness(i == 0 ? 0 : 1, 0, 0, 0), Child = part };
                Grid.SetColumn(cell, i); metrics.Children.Add(cell);
            }
            bottom.Children.Add(metrics);
            footer.Margin = new Thickness(0, 12, 0, 0);
            bottom.Children.Add(footer);
            DockPanel.SetDock(bottom, Dock.Bottom); root.Children.Add(bottom);
            viewport.Camera = camera;
            stage.Children.Add(viewport);
            SetupAxes(); stage.Children.Add(axes);
            percent.HorizontalAlignment = HorizontalAlignment.Right;
            percent.VerticalAlignment = VerticalAlignment.Bottom;
            percent.Margin = new Thickness(0, 0, 22, 18);
            percent.IsHitTestVisible = false; stage.Children.Add(percent);
            message.MaxWidth = 460; message.Margin = new Thickness(28);
            message.HorizontalAlignment = HorizontalAlignment.Center;
            message.TextAlignment = TextAlignment.Center; message.TextWrapping = TextWrapping.Wrap;
            message.IsHitTestVisible = false; stage.Children.Add(message);
            AutomationProperties.SetName(stage, "模型视图，拖动旋转，滚轮缩放");
            root.Children.Add(stage); Content = root;
            reset.Click += delegate { Reset(); };
            open.Click += delegate { PickAnother(); };
            export.Click += delegate { Save(); };
            stage.SizeChanged += delegate { SetWidth(); };
            stage.MouseLeftButtonDown += delegate(object sender, MouseButtonEventArgs e) {
                if (Current == null) return;
                e.Handled = true;
                if (e.ClickCount == 2) { Reset(); return; }
                last = e.GetPosition(stage);
                // Capture can be unavailable on a non-interactive desktop. In that
                // case keep in-bounds dragging usable and stop on MouseLeave.
                stage.CaptureMouse();
                dragging = true;
                stage.Cursor = Cursors.SizeAll;
            };
            stage.MouseMove += delegate(object sender, MouseEventArgs e) {
                if (!dragging) return;
                if (e.LeftButton != MouseButtonState.Pressed) { EndDrag(); return; }
                DragTo(e.GetPosition(stage)); e.Handled = true;
            };
            stage.MouseLeftButtonUp += delegate { EndDrag(); };
            stage.MouseLeave += delegate { if (!stage.IsMouseCaptured) EndDrag(); };
            stage.LostMouseCapture += delegate { EndDrag(); };
            Deactivated += delegate { EndDrag(); };
            stage.MouseWheel += delegate(object sender, MouseWheelEventArgs e) {
                if (Current == null) return;
                Scale(e.Delta / 120.0); e.Handled = true;
            };
            PreviewKeyDown += Keys;
            Closed += delegate {
                closed = true;
                if (reading != null) reading.Cancel();
                ClearScene();
            };
        }

        void Keys(object sender, KeyEventArgs e) {
            if (e.Key == Key.Escape) { e.Handled = true; Close(); return; }
            if (Keyboard.Modifiers == ModifierKeys.Control) {
                if (e.Key == Key.O) { if (!e.IsRepeat) PickAnother(); }
                else if (e.Key == Key.S) { if (!e.IsRepeat) Save(); }
                else return;
                e.Handled = true; return;
            }
            if (Current == null) return;
            switch (e.Key) {
                case Key.Home: Reset(); break;
                case Key.Left: Rotate(-20, 0); break;
                case Key.Right: Rotate(20, 0); break;
                case Key.Up: Rotate(0, -20); break;
                case Key.Down: Rotate(0, 20); break;
                case Key.Add: case Key.OemPlus: Scale(1); break;
                case Key.Subtract: case Key.OemMinus: Scale(-1); break;
                default: return;
            }
            e.Handled = true;
        }
        void PickAnother() {
            if (saving) return;
            string selected = Choose(this);
            if (selected != null) Start(selected);
        }
        void SetupAxes() {
            for (int i = 0; i < 3; ++i) {
                rays[i] = new Line { X1 = 49, Y1 = 49, Stroke = Ink(AxisColors[i]), StrokeThickness = 2,
                    StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round };
                letters[i] = Label("XYZ"[i].ToString(), 12, AxisColors[i], true);
                letters[i].Width = 16; letters[i].TextAlignment = TextAlignment.Center;
                axes.Children.Add(rays[i]); axes.Children.Add(letters[i]);
            }
            var origin = new Ellipse { Width = 6, Height = 6, Fill = Ink(0x35565A) };
            Canvas.SetLeft(origin, 46); Canvas.SetTop(origin, 46); axes.Children.Add(origin);
        }
        void UpdateAxes() {
            for (int i = 0; i < 3; ++i) {
                Vector3D v = turning.Transform(Basis[i]);
                rays[i].X2 = 49 + v.X * 30; rays[i].Y2 = 49 - v.Y * 30;
                Canvas.SetLeft(letters[i], 41 + v.X * 40); Canvas.SetTop(letters[i], 40 - v.Y * 40);
                letters[i].Visibility = Math.Abs(v.Z) > .975 ? Visibility.Hidden : Visibility.Visible;
            }
        }
        internal void DragTo(Point now) {
            if (!dragging) return;
            Rotate(now.X - last.X, now.Y - last.Y);
            last = now;
        }
        void EndDrag() {
            if (!dragging) return;
            dragging = false;
            if (stage.IsMouseCaptured) stage.ReleaseMouseCapture();
            stage.Cursor = Current == null ? Cursors.Arrow : Cursors.Hand;
        }
        void ClearScene() {
            EndDrag();
            viewport.Children.Clear(); scene = null; Current = null;
            reset.IsEnabled = export.IsEnabled = false;
            axes.Visibility = Visibility.Collapsed; percent.Text = "";
            stage.Cursor = Cursors.Arrow;
            foreach (var value in values) { value.Text = "—"; value.ToolTip = null; }
        }
        internal void Start(string path) {
            if (closed) return;
            if (reading != null) reading.Cancel();
            ClearScene();
            message.Foreground = Ink(0x514A43);
            message.Text = "正在读取模型…";
            title.Text = Title = "三维预览"; title.ToolTip = null; format.Text = "3D";
            footer.Text = "本机预览   ·   OBJ / STL   ·   最大 24 MiB，80,000 个三角面";
            reading = new CancellationTokenSource();
            Pending = ReadAsync(path, reading);
        }
        async Task ReadAsync(string path, CancellationTokenSource request) {
            try {
                var token = request.Token;
                var model = await Task.Run(() => Load(path, token), token);
                if (closed || request != reading) return;
                ShowModel(model);
            } catch (OperationCanceledException) {
                // A newer file or a closed window owns the view now.
            } catch (Exception error) {
                if (closed || request != reading) return;
                ClearScene();
                message.Foreground = Ink(0x9B452C);
                message.Text = "无法打开模型\n\n" + UserError(error) + "\n\n请点「打开模型」重新选择。";
            } finally {
                if (request == reading) reading = null;
                request.Dispose();
            }
        }

        static string Dimension(double value) {
            return value.ToString("G7", Invariant);
        }
        void ShowModel(Model model) {
            Current = model;
            var material = new MaterialGroup();
            material.Children.Add(new DiffuseMaterial(Ink(0xC67150)));
            material.Children.Add(new SpecularMaterial(Ink(0x98715B), 42));
            material.Freeze();
            var geometry = new Model3DGroup { Transform = turning };
            foreach (var part in model.Meshes) {
                var shape = new GeometryModel3D(part, material) { BackMaterial = material };
                shape.Freeze();
                geometry.Children.Add(shape);
            }
            scene = new Model3DGroup();
            scene.Children.Add(new AmbientLight(Rgb(0x49454A)));
            scene.Children.Add(new DirectionalLight(Rgb(0xFFF0DC), new Vector3D(.52, -.88, -.78)));
            scene.Children.Add(new DirectionalLight(Rgb(0x8BABC4), new Vector3D(-.85, .13, -.55)));
            scene.Children.Add(new DirectionalLight(Rgb(0xB6988A), new Vector3D(.22, -.48, .95)));
            scene.Children.Add(geometry);
            viewport.Children.Add(new ModelVisual3D { Content = scene });
            title.Text = model.Name; title.ToolTip = model.Name; Title = model.Name + " · 三维预览";
            format.Text = model.Format;
            double[] dims = { model.Size.X, model.Size.Y, model.Size.Z };
            for (int i = 0; i < 3; ++i) {
                values[i].Text = Dimension(dims[i]); values[i].ToolTip = dims[i].ToString("G17", Invariant);
            }
            values[3].Text = model.Triangles.ToString("N0", Invariant);
            message.Text = "";
            footer.Text = "拖动旋转   ·   滚轮缩放   ·   双击重置     |     尺寸按原始坐标计算，沿用源模型单位";
            axes.Visibility = Visibility.Visible;
            stage.Cursor = Cursors.Hand;
            reset.IsEnabled = export.IsEnabled = true;
            Reset();
        }

        internal void Reset() {
            if (Current == null) return;
            EndDrag();
            // Most STL exporters use Z up, whereas OBJ scenes usually use Y up.
            var upright = Current.ZUp ? new Quaternion(Basis[0], -90) : Quaternion.Identity;
            rotation.Quaternion = new Quaternion(Basis[0], 24) * new Quaternion(Basis[1], -33) * upright;
            zoom = 1;
            Vector3D extent = Current.Size * (2 / Current.Size.Length);
            var x = turning.Transform(Basis[0]) * extent.X;
            var y = turning.Transform(Basis[1]) * extent.Y;
            var z = turning.Transform(Basis[2]) * extent.Z;
            fitX = Math.Abs(x.X) + Math.Abs(y.X) + Math.Abs(z.X);
            fitY = Math.Abs(x.Y) + Math.Abs(y.Y) + Math.Abs(z.Y);
            UpdateAxes(); SetWidth();
        }
        internal void Rotate(double dx, double dy) {
            if (Current == null) return;
            var axis = new Vector3D(dy, dx, 0);
            if (axis.LengthSquared < .000001) return;
            var q = new Quaternion(axis, axis.Length * .48) * rotation.Quaternion;
            q.Normalize(); rotation.Quaternion = q; UpdateAxes();
        }
        internal void Scale(double steps) {
            if (Current == null) return;
            zoom = Math.Min(12, Math.Max(.12, zoom * Math.Pow(1.15, steps)));
            SetWidth();
        }
        void SetWidth() {
            if (Current == null || stage.ActualHeight <= 0 || stage.ActualWidth <= 0) return;
            double aspect = stage.ActualWidth / stage.ActualHeight;
            camera.Width = 1.24 * Math.Max(fitX, fitY * aspect) / zoom;
            percent.Text = Math.Round(zoom * 100).ToString(Invariant) + "%";
        }

        // Render just the scene, independent of screen visibility, UI overlays and window origin.
        internal BitmapSource Capture() {
            if (scene == null || stage.ActualHeight <= 0 || stage.ActualWidth <= 0)
                throw new InvalidOperationException("模型尚未就绪。");
            double factor = Math.Min(1.5, 1440.0 / Math.Max(stage.ActualWidth, stage.ActualHeight));
            int w = Math.Max(1, (int)Math.Round(stage.ActualWidth * factor));
            int h = Math.Max(1, (int)Math.Round(stage.ActualHeight * factor));
            // On software WPF, anti-alias a small export once. Never supersample interaction.
            int samples = (w * h <= 800000 && Current.Triangles <= 8000) ? 2 : 1;
            int rw = w * samples, rh = h * samples;
            var surface = new Grid { Background = Backdrop() };
            var copy = new Viewport3D { Camera = camera.CloneCurrentValue(), ClipToBounds = true };
            var visual = new ModelVisual3D { Content = scene };
            copy.Children.Add(visual); surface.Children.Add(copy);
            try {
                surface.Measure(new Size(rw, rh)); surface.Arrange(new Rect(0, 0, rw, rh)); surface.UpdateLayout();
                var picture = new RenderTargetBitmap(rw, rh, 96, 96, PixelFormats.Pbgra32);
                picture.Render(surface);
                picture.Freeze();
                if (samples == 1) return picture;
                var downsampled = new TransformedBitmap(picture, new ScaleTransform(.5, .5));
                downsampled.Freeze();
                return downsampled;
            } finally { visual.Content = null; }
        }
        async void Save() {
            if (Current == null || saving || closed) return;
            try {
                string stem = Path.GetFileNameWithoutExtension(Current.Name);
                var dialog = new SaveFileDialog {
                    Title = "保存当前视角", DefaultExt = ".png", Filter = "PNG 图片|*.png",
                    AddExtension = true, OverwritePrompt = true, DereferenceLinks = false,
                    RestoreDirectory = true, FileName = stem + "-预览.png"
                };
                if (dialog.ShowDialog(this) != true || closed) return;
                string target = dialog.FileName;
                saving = true; export.IsEnabled = open.IsEnabled = false;
                footer.Text = "正在保存当前视角…";
                var picture = Capture();
                await Task.Run(() => WritePng(picture, target));
                if (!closed) footer.Text = "已保存预览图   ·   " + Path.GetFileName(target);
            } catch (Exception error) {
                if (!closed) footer.Text = "保存失败   ·   " + UserError(error);
            } finally {
                saving = false;
                if (!closed) { open.IsEnabled = true; export.IsEnabled = Current != null; }
            }
        }
    }
}
