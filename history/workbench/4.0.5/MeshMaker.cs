using System;
using System.Collections.Generic;
using System.IO;
using System.Windows;
using System.Windows.Media.Media3D;

// Stateless, synchronous STL generation. The caller owns the output directory.
internal static class MeshMaker {
    internal const string Help =
        "Closed triangle mesh, STL in mm, Z up. Use kind and a flat dimensions array. " +
        "All dimensions 0.1..5000 except the zeros allowed for lathe. " +
        "box [length,width,height], cylinder [diameter,height], tube [outerDiameter,innerDiameter,height] " +
        "(outer-inner >= 0.2), vase [bodyDiameter,height,mouthOuterDiameter,wall] " +
        "(mouth <= body, height >= 3*wall, 2*wall+0.1 <= min(0.62*body,0.87*mouth)), " +
        "sphere [diameter], torus [majorRadius,tubeRadius] (axis to tube center, then tube radius, major-tube >= 0.1), " +
        "frustum [bottomDiameter,topDiameter,height], lathe [radius0,z0,radius1,z1,...] " +
        "(2..128 pairs, z0=0, z increases by at least 0.1, only end radii may be zero, at least one positive radius). " +
        "Lathe revolves straight profile segments about Z and caps both ends. Example [12,0,18,8,6,30,0,40].";

    const int Sides = 160, MaxPairs = 128;

    internal static int Save(string path, string kind, double[] dimensions) {
        if (dimensions == null || dimensions.Length == 0 || dimensions.Length > MaxPairs*2)
            throw new ArgumentException("请提供形体所需的毫米尺寸，最多 128 对剖面坐标。");
        // Validate and build from the same snapshot, including on worker threads.
        var mesh = Make((kind ?? "").Trim().ToLowerInvariant(), (double[])dimensions.Clone());
        int count = CheckSolid(mesh);
        try {
            // LocalStl checks the drive and each ancestor. File.Move refuses a racing writer.
            ShapeStudio.SaveStl(path, mesh, false);
        } catch (ArgumentException ex) {
            throw new ArgumentException("请指定有效的本机 .stl 文件路径。", ex);
        } catch (NotSupportedException ex) {
            throw new ArgumentException("请指定有效的本机 .stl 文件路径。", ex);
        } catch (IOException ex) {
            throw new ArgumentException("无法保存模型，请在本机已有目录中指定尚不存在的 .stl 文件并检查磁盘空间。", ex);
        }
        return count;
    }

    static void Size(double value) {
        if (!(value >= .1 && value <= 5000))
            throw new ArgumentException("尺寸须为 0.1 到 5000 毫米之间的有限数值。");
    }

    static void Require(double[] d, int count, string order) {
        if (d.Length != count) throw new ArgumentException("请按顺序提供" + order + "（毫米）。");
        foreach (double value in d) Size(value);
    }

    static MeshGeometry3D Make(string kind, double[] d) {
        var profile = new List<Point>(); // (radius, z), traversed upwards on the outside
        switch (kind) {
            // ShapeStudio.Make calls ShapeStudio.Validate before building.
            case "box": return ShapeStudio.Make(ShapeStudio.Shape.Box, d);
            case "cylinder": return ShapeStudio.Make(ShapeStudio.Shape.Cylinder, d);
            case "tube": return ShapeStudio.Make(ShapeStudio.Shape.Tube, d);
            case "vase": return ShapeStudio.Make(ShapeStudio.Shape.Vase, d);
            case "sphere":
                Require(d, 1, "球的直径");
                double radius = d[0]/2;
                profile.Add(new Point(0, 0));
                for (int i = 1; i < Sides/2; i++) {
                    double angle = i*(2*Math.PI/Sides);
                    profile.Add(new Point(radius*Math.Sin(angle), radius*(1-Math.Cos(angle))));
                }
                profile.Add(new Point(0, d[0]));
                break;
            case "torus":
                Require(d, 2, "圆环主半径、管半径");
                if (d[0]-d[1] < .1-1e-10)
                    throw new ArgumentException("主半径须比管半径至少大 0.1 毫米，避免圆环自交或闭孔。");
                const int sections = 96;
                for (int i = 0; i < sections; i++) {
                    double angle = i*(2*Math.PI/sections);
                    profile.Add(new Point(d[0]+d[1]*Math.Cos(angle), d[1]*(1+Math.Sin(angle))));
                }
                return Revolve(profile, true);
            case "frustum":
                Require(d, 3, "圆台底面直径、顶面直径、高度");
                profile.Add(new Point(d[0]/2, 0));
                profile.Add(new Point(d[1]/2, d[2]));
                break;
            case "lathe":
                if (d.Length < 4 || d.Length % 2 != 0 || d[1] != 0)
                    throw new ArgumentException("旋转体须提供 2 到 128 对半径和高度，首个高度须为 0。");
                for (int i = 0; i < d.Length; i += 2) {
                    if (d[i] == 0 && i != 0 && i != d.Length-2)
                        throw new ArgumentException("只有首尾剖面点的半径可以为 0，中间收尖会造成非流形顶点。");
                    if (d[i] != 0) Size(d[i]);
                    if (i > 0) {
                        Size(d[i+1]);
                        if (d[i+1]-d[i-1] < .1-1e-10)
                            throw new ArgumentException("剖面高度须严格递增，相邻高度至少相差 0.1 毫米。");
                    }
                    profile.Add(new Point(d[i], d[i+1]));
                }
                if (d.Length == 4 && d[0] == 0 && d[2] == 0)
                    throw new ArgumentException("旋转体至少需要一个正半径。");
                break;
            default: throw new ArgumentException("不支持该三维形体，请使用帮助中列出的英文类型。");
        }
        return Revolve(profile, false);
    }

    static MeshGeometry3D Revolve(List<Point> profile, bool loop) {
        if (!loop) {
            Point first = profile[0], last = profile[profile.Count-1];
            if (first.X > 0) profile.Insert(0, new Point(0, first.Y));
            if (last.X > 0) profile.Add(new Point(0, last.Y));
        }
        var mesh = new MeshGeometry3D();
        var points = mesh.Positions;
        var faces = mesh.TriangleIndices;
        var rings = new List<int[]>();
        foreach (Point p in profile) {
            // A pole or cap center is one vertex. Never emit a collapsed quad there.
            int[] row = new int[p.X == 0 ? 1 : Sides];
            for (int j = 0; j < row.Length; j++) {
                double a = j*(2*Math.PI/Sides);
                double x = j % (Sides/2) == Sides/4 ? 0 : Math.Cos(a);
                double y = j % (Sides/2) == 0 ? 0 : Math.Sin(a);
                row[j] = points.Count;
                points.Add(new Point3D(p.X*x, p.X*y, p.Y));
            }
            rings.Add(row);
        }
        // Wrap indices at both seams. STL facet normals come from the winding in WriteStl.
        for (int i = 1; i < rings.Count + (loop ? 1 : 0); i++) {
            int[] a = rings[i-1], b = rings[i % rings.Count];
            for (int j = 0; j < Sides; j++) {
                int u = a[j % a.Length], v = a[(j+1) % a.Length];
                int w = b[(j+1) % b.Length], t = b[j % b.Length];
                if (u != v) { faces.Add(u); faces.Add(v); faces.Add(w); }
                if (w != t) { faces.Add(u); faces.Add(w); faces.Add(t); }
            }
        }
        mesh.Freeze();
        return mesh;
    }

    static int CheckSolid(MeshGeometry3D mesh) {
        var p = mesh.Positions;
        var f = mesh.TriangleIndices;
        // ShapeStudio duplicates vertices at shading creases. Weld by exact STL position.
        var ids = new Dictionary<Point3D, int>();
        var vertex = new int[p.Count];
        for (int i = 0; i < p.Count; i++) {
            if (!ids.TryGetValue(p[i], out vertex[i])) {
                vertex[i] = ids.Count;
                ids.Add(p[i], vertex[i]);
            }
        }
        var edges = new Dictionary<long, int>();
        double volume6 = 0;
        for (int i = 0; i < f.Count; i += 3) {
            Point3D a = p[f[i]];
            Vector3D n = Vector3D.CrossProduct(p[f[i+1]]-a, p[f[i+2]]-a);
            if (!(n.LengthSquared > 0 && n.LengthSquared < Double.PositiveInfinity))
                throw new ArgumentException("模型存在退化三角面，请调整尺寸。");
            volume6 += Vector3D.DotProduct((Vector3D)a, n);
            for (int j = 0; j < 3; j++) {
                int u = vertex[f[i+j]], v = vertex[f[i+(j+1)%3]];
                long key = Math.Min(u,v)*(long)ids.Count + Math.Max(u,v);
                int mask, direction = u < v ? 1 : 2;
                edges.TryGetValue(key, out mask);
                if ((mask & direction) != 0)
                    throw new ArgumentException("模型存在重复边或相邻三角面方向不一致。");
                edges[key] = mask | direction;
            }
        }
        // With no repeated direction, exactly two uses per edge imply opposite winding.
        if (edges.Count*2 != f.Count || !(volume6 > 0 && volume6 < Double.PositiveInfinity))
            throw new ArgumentException("模型未闭合、法线反向或没有有效体积。");
        return f.Count/3;
    }
}
