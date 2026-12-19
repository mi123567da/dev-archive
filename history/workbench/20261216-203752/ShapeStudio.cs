using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Media3D;
using Microsoft.Win32;

public static class ShapeStudio {
    public static void Open(System.Windows.Window owner) {
        var ui = owner!=null ? owner.Dispatcher : Application.Current!=null ? Application.Current.Dispatcher : null;
        if (ui!=null && !ui.CheckAccess()) {
            ui.BeginInvoke(new Action(delegate { Open(owner); }));
            return;
        }
        if (owner!=null && !owner.IsLoaded) owner=null;
        if (owner != null) {
            foreach (Window w in owner.OwnedWindows) {
                if (!(w.Tag is Editor)) continue;
                if (w.WindowState == WindowState.Minimized) w.WindowState = WindowState.Normal;
                w.Activate();
                return;
            }
        }
        new Editor(owner).View.Show();
    }

    internal enum Shape { Box, Cylinder, Tube, Vase }
    static readonly string[] Names = { "长方体", "圆柱", "圆管", "花瓶" };
    static readonly string[][] Labels = {
        new[] { "长度", "宽度", "高度" }, new[] { "直径", "高度" },
        new[] { "外径", "内径", "高度" }, new[] { "瓶身直径", "总高度", "瓶口外径", "壁厚" }
    };
    static readonly double[][] Defaults = {
        new double[] { 80, 55, 36 }, new double[] { 60, 80 },
        new double[] { 64, 44, 78 }, new double[] { 86, 132, 42, 3 }
    };
    static readonly string[] Units = { "mm", "cm", "in" };
    static readonly double[] Factors = { 1, 10, 25.4 };
    static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
    internal const int Sides = 64;

    // All geometry, constraints and file coordinates use mm. Z=0 is the base.
    internal static string Validate(Shape shape, double[] d) {
        if ((uint)shape >= Names.Length || d == null || d.Length != Labels[(int)shape].Length)
            return "请检查形体和尺寸。";
        for (int i = 0; i < d.Length; i++)
            if (!(d[i] >= .1 && d[i] <= 5000))
                return Labels[(int)shape][i] + "应在 0.1 到 5000 mm 之间。";
        if (shape == Shape.Tube && d[0] - d[1] < .2 - 1e-10)
            return "内径须比外径小至少 0.2 mm。";
        if (shape == Shape.Vase) {
            if (d[2] > d[0]) return "瓶口外径不能大于瓶身直径。";
            if (d[3] * 2 + .1 > Math.Min(.62 * d[0], .87 * d[2]) + 1e-10)
                return "壁厚过大，请减小壁厚或增大瓶口和瓶身。";
            if (d[3] * 3 > d[1] + 1e-10) return "瓶底与瓶壁等厚，总高度至少为壁厚的 3 倍。";
        }
        return null;
    }

    // A smooth strip shares its rings. Creases duplicate only the shading normals.
    sealed class Builder {
        readonly MeshGeometry3D mesh = new MeshGeometry3D();
        int Vertex(Point3D p, Vector3D n) {
            mesh.Positions.Add(p);
            mesh.Normals.Add(n);
            return mesh.Positions.Count - 1;
        }
        void Tri(int a, int b, int c) {
            mesh.TriangleIndices.Add(a);
            mesh.TriangleIndices.Add(b);
            mesh.TriangleIndices.Add(c);
        }
        void Quad(int a, int b, int c, int d) {
            Tri(a, b, c);
            Tri(a, c, d);
        }
        void Face(Point3D a, Point3D b, Point3D c, Point3D d) {
            Vector3D n = Vector3D.CrossProduct(b - a, c - a);
            n.Normalize();
            Quad(Vertex(a,n), Vertex(b,n), Vertex(c,n), Vertex(d,n));
        }
        void Box(double x, double y, double h) {
            x /= 2; y /= 2;
            var p = new[] { new Point3D(-x,-y,0), new Point3D(x,-y,0),
                            new Point3D(x,y,0), new Point3D(-x,y,0) };
            var up = new Vector3D(0,0,h);
            Face(p[3], p[2], p[1], p[0]);
            Face(p[0]+up, p[1]+up, p[2]+up, p[3]+up);
            for (int i=0; i<4; i++) {
                int j = (i+1)%4;
                Face(p[i], p[j], p[j]+up, p[i]+up);
            }
        }
        int Ring(double r, double z, double radial, double vertical) {
            int start = mesh.Positions.Count;
            for (int i=0; i<Sides; i++) {
                double a = i * (2*Math.PI/Sides);
                double x = (i % (Sides/2) == Sides/4) ? 0 : Math.Cos(a);
                double y = (i % (Sides/2) == 0) ? 0 : Math.Sin(a);
                Vertex(new Point3D(r*x,r*y,z), new Vector3D(radial*x,radial*y,vertical));
            }
            return start;
        }
        void Join(int a, int b) {
            for (int i=0; i<Sides; i++) {
                int j = (i+1)%Sides;
                Quad(a+i, a+j, b+j, b+i);
            }
        }
        void Cap(double inner, double outer, double z, bool top) {
            double sign = top ? 1 : -1;
            int rim = Ring(outer,z,0,sign);
            if (inner > 0) {
                int hole = Ring(inner,z,0,sign);
                if (top) Join(rim,hole); else Join(hole,rim);
            } else {
                int center = Vertex(new Point3D(0,0,z), new Vector3D(0,0,sign));
                for (int i=0; i<Sides; i++) {
                    int a = rim+i, b = rim+(i+1)%Sides;
                    if (top) Tri(center,a,b); else Tri(center,b,a);
                }
            }
        }
        // The profile runs up the exterior, then down the interior.
        void Wall(List<Point> profile) {
            int last = 0;
            for (int i=0; i<profile.Count; i++) {
                Vector tangent = profile[Math.Min(i+1,profile.Count-1)] - profile[Math.Max(0,i-1)];
                tangent.Normalize();
                int row = Ring(profile[i].X,profile[i].Y,tangent.Y,-tangent.X);
                if (i>0) Join(last,row);
                last = row;
            }
        }
        void Round(double r, double hole, double h) {
            Wall(new List<Point> { new Point(r,0), new Point(r,h) });
            if (hole>0) Wall(new List<Point> { new Point(hole,h), new Point(hole,0) });
            Cap(hole,r,0,false);
            Cap(hole,r,h,true);
        }
        void Vase(double r, double h, double mouth, double t) {
            // Matching levels keep the radial wall thickness constant, including the neck.
            double foot = .62*r, neck = .87*mouth;
            var outside = new List<Point> { new Point(foot,0) };
            var inside = new List<Point>();
            for (int i=0; i<=24; i++) {
                double z = i==24 ? h : t + (h-t)*i/24;
                double radius;
                if (i<=8) {
                    double u = 1-i/8.0;
                    radius = i==0 ? foot : r-(r-foot)*u*u;
                } else if (i<20) {
                    double u = (i-8)/12.0;
                    radius = r+(neck-r)*u*u*(3-2*u);
                } else {
                    double u = (i-20)/4.0;
                    radius = i==24 ? mouth : neck+(mouth-neck)*u*u;
                }
                outside.Add(new Point(radius,z));
                inside.Add(new Point(radius-t,z));
            }
            inside.Reverse();
            Wall(outside);
            Wall(inside);
            Cap(0,foot,0,false);
            Cap(0,foot-t,t,true);
            Cap(mouth-t,mouth,h,true);
        }
        internal MeshGeometry3D Build(Shape shape, double[] d) {
            switch (shape) {
                case Shape.Box: Box(d[0],d[1],d[2]); break;
                case Shape.Cylinder: Round(d[0]/2,0,d[1]); break;
                case Shape.Tube: Round(d[0]/2,d[1]/2,d[2]); break;
                case Shape.Vase: Vase(d[0]/2,d[1],d[2]/2,d[3]); break;
            }
            mesh.Freeze();
            return mesh;
        }
    }
    internal static MeshGeometry3D Make(Shape shape, params double[] d) {
        string error = Validate(shape,d);
        if (error != null) throw new ArgumentException(error);
        return new Builder().Build(shape,d);
    }

    static string XYZ(double x, double y, double z) {
        return x.ToString("R",Inv)+" "+y.ToString("R",Inv)+" "+z.ToString("R",Inv);
    }
    internal static void WriteStl(TextWriter writer, MeshGeometry3D mesh) {
        var points = mesh.Positions;
        var faces = mesh.TriangleIndices;
        var vertices = new string[points.Count];
        for (int i=0; i<points.Count; i++) {
            Point3D p = points[i];
            vertices[i] = "      vertex "+XYZ(p.X,p.Y,p.Z);
        }
        writer.WriteLine("solid ShapeStudio_mm");
        for (int i=0; i<faces.Count; i+=3) {
            int a = faces[i], b = faces[i+1], c = faces[i+2];
            Vector3D n = Vector3D.CrossProduct(points[b]-points[a],points[c]-points[a]);
            if (!(n.LengthSquared>0)) throw new InvalidDataException("存在无效三角面。");
            n.Normalize();
            writer.WriteLine("  facet normal "+XYZ(n.X,n.Y,n.Z));
            writer.WriteLine("    outer loop");
            writer.WriteLine(vertices[a]);
            writer.WriteLine(vertices[b]);
            writer.WriteLine(vertices[c]);
            writer.WriteLine("    endloop");
            writer.WriteLine("  endfacet");
        }
        writer.WriteLine("endsolid ShapeStudio_mm");
    }
    static string LocalStl(string path) {
        if (String.IsNullOrEmpty(path) || path.Length<4 || path[1]!=':' ||
            (path[2]!='\\' && path[2]!='/') || path.IndexOf(':',2)>=0 ||
            !String.Equals(Path.GetExtension(path),".stl",StringComparison.OrdinalIgnoreCase))
            throw new IOException("请选择本机上的 .stl 文件。");
        path = Path.GetFullPath(path);
        string root = Path.GetPathRoot(path);
        DriveType drive = new DriveInfo(root).DriveType;
        if (drive!=DriveType.Fixed && drive!=DriveType.Removable && drive!=DriveType.Ram)
            throw new IOException("请使用本机磁盘。");
        string current = root;
        foreach (string part in path.Substring(root.Length).Split('\\')) {
            if (System.Text.RegularExpressions.Regex.IsMatch(part,
                @"(?i)^(con|prn|aux|nul|com[0-9¹²³]|lpt[0-9¹²³]|conin\$|conout\$) *(?:\.|$)|[. ]$"))
                throw new IOException("请使用普通文件名。");
            current = Path.Combine(current,part);
            FileAttributes attrs;
            try { attrs=File.GetAttributes(current); }
            catch (FileNotFoundException) { if (current==path) break; throw; }
            if ((attrs & (FileAttributes.ReparsePoint|FileAttributes.Offline|FileAttributes.Device))!=0 ||
                (current==path && (attrs & FileAttributes.Directory)!=0))
                throw new IOException("请选择本机普通文件夹。");
        }
        return path;
    }
    internal static void SaveStl(string path, MeshGeometry3D mesh, bool replace) {
        path = LocalStl(path);
        string temp = Path.Combine(Path.GetDirectoryName(path),".shape-"+Guid.NewGuid().ToString("N")+".tmp");
        bool created = false;
        try {
            using (var stream = new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
                created = true;
                using (var output = new StreamWriter(stream,Encoding.ASCII)) WriteStl(output,mesh);
            }
            if (replace) File.Replace(temp,path,null);
            else File.Move(temp,path);
            created = false;
        } finally {
            if (created) try { File.Delete(temp); } catch (IOException) {} catch (UnauthorizedAccessException) {}
        }
    }

    const string Layout = @"
<Window xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'
    Title='基础建模' Background='White' Foreground='#302D2A' FontFamily='Segoe UI, Microsoft YaHei UI'
    FontSize='14' UseLayoutRounding='True' TextOptions.TextFormattingMode='Display' WindowStartupLocation='CenterOwner'>
  <Window.Resources>
    <Style TargetType='Button'>
      <Setter Property='Cursor' Value='Hand'/><Setter Property='Background' Value='White'/>
      <Setter Property='Padding' Value='12,8'/><Setter Property='Foreground' Value='#514C47'/>
      <Setter Property='Template'><Setter.Value><ControlTemplate TargetType='Button'>
        <Border x:Name='b' Background='{TemplateBinding Background}' CornerRadius='9' Padding='{TemplateBinding Padding}'>
          <ContentPresenter HorizontalAlignment='Center' VerticalAlignment='Center'/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Opacity' Value='.76'/></Trigger>
          <Trigger Property='IsPressed' Value='True'><Setter TargetName='b' Property='Opacity' Value='.6'/></Trigger>
          <Trigger Property='IsEnabled' Value='False'><Setter TargetName='b' Property='Opacity' Value='.45'/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType='RadioButton'>
      <Setter Property='Cursor' Value='Hand'/><Setter Property='Foreground' Value='#5B5652'/>
      <Setter Property='FontSize' Value='13'/><Setter Property='Padding' Value='11,6'/>
      <Setter Property='Template'><Setter.Value><ControlTemplate TargetType='RadioButton'>
        <Border x:Name='chip' Background='Transparent' CornerRadius='7' BorderBrush='Transparent'
                BorderThickness='1' Padding='{TemplateBinding Padding}'>
          <ContentPresenter HorizontalAlignment='Center' VerticalAlignment='Center'/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='chip' Property='Background' Value='#F3F0EC'/></Trigger>
          <Trigger Property='IsChecked' Value='True'>
            <Setter TargetName='chip' Property='Background' Value='#FCEEEA'/>
            <Setter Property='Foreground' Value='#B03322'/><Setter Property='FontWeight' Value='SemiBold'/>
          </Trigger>
          <Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='chip' Property='BorderBrush' Value='#CA7667'/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key='symbol' TargetType='Path'>
      <Setter Property='Stroke' Value='{Binding Foreground,RelativeSource={RelativeSource AncestorType=RadioButton}}'/>
      <Setter Property='Width' Value='28'/><Setter Property='Height' Value='28'/>
      <Setter Property='HorizontalAlignment' Value='Center'/><Setter Property='Margin' Value='0,0,0,5'/>
      <Setter Property='StrokeLineJoin' Value='Round'/><Setter Property='StrokeThickness' Value='1.5'/>
    </Style>
    <Style x:Key='entry' TargetType='Border'>
      <Setter Property='CornerRadius' Value='8'/><Setter Property='BorderThickness' Value='1'/>
      <Setter Property='BorderBrush' Value='#DDD9D4'/><Setter Property='Padding' Value='10,7'/>
      <Style.Triggers><Trigger Property='IsKeyboardFocusWithin' Value='True'>
          <Setter Property='BorderBrush' Value='#B03322'/>
      </Trigger></Style.Triggers>
    </Style>
  </Window.Resources>
  <Grid Background='White'>
    <Grid.RowDefinitions><RowDefinition Height='68'/><RowDefinition/></Grid.RowDefinitions>
    <Border BorderBrush='#EDEAE6' BorderThickness='0,0,0,1' Padding='22,0'>
      <DockPanel LastChildFill='True'>
        <Button DockPanel.Dock='Right' x:Name='Export' Background='#B03322' Foreground='White'
            FontWeight='SemiBold' Padding='16,10' VerticalAlignment='Center' ToolTip='另存为 ASCII STL，坐标单位为毫米'>
          <StackPanel Orientation='Horizontal'>
            <Path Stroke='White' StrokeThickness='1.6' StrokeLineJoin='Round' StrokeStartLineCap='Round' StrokeEndLineCap='Round'
                  Data='M8,1 V11 M4,7 L8,11 L12,7 M1,11 V15 H15 V11' VerticalAlignment='Center' Margin='0,0,9,0'/>
            <TextBlock Text='另存为 STL…'/>
          </StackPanel>
        </Button>
        <Button x:Name='OpenFile' DockPanel.Dock='Right' Visibility='Collapsed' Foreground='#B03322'
            VerticalAlignment='Center' Margin='0,0,10,0' Content='预览文件'/>
        <StackPanel Orientation='Horizontal' VerticalAlignment='Center' DockPanel.Dock='Left'>
          <Path Stroke='#B03322' StrokeThickness='1.8' StrokeLineJoin='Round' Fill='#FFF3EF'
                Data='M13,1 L24,7 V20 L13,26 L2,20 V7 Z M2,7 L13,13 L24,7 M13,13 V26 M7.5,4 L18.5,10'
                VerticalAlignment='Center' Margin='0,0,11,0'/>
          <TextBlock Text='基础建模' FontSize='19' FontWeight='SemiBold'/>
        </StackPanel>
        <TextBlock x:Name='Saved' VerticalAlignment='Center' TextAlignment='Right' Margin='18,0,10,0' Text='STL 按毫米导出'
                   FontSize='12' TextTrimming='CharacterEllipsis' Foreground='#6F6A65'/>
      </DockPanel>
    </Border>
    <Grid Grid.Row='1'>
      <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width='298'/></Grid.ColumnDefinitions>
      <Grid ClipToBounds='True'>
        <Grid.Background>
          <LinearGradientBrush StartPoint='0,0' EndPoint='.2,1'>
            <GradientStop Color='#F8F7F5' Offset='0'/><GradientStop Color='#F0EDE9' Offset='1'/>
          </LinearGradientBrush>
        </Grid.Background>
        <Grid x:Name='Stage' Background='Transparent' Cursor='Hand' Focusable='True' AutomationProperties.Name='三维预览'
              AutomationProperties.HelpText='拖动或使用方向键旋转，滚轮缩放，双击或按 Home 复位。'>
          <Viewport3D x:Name='Viewport' IsHitTestVisible='False' ClipToBounds='True'/>
        </Grid>
        <Border Background='White' CornerRadius='10' Padding='3' HorizontalAlignment='Left' VerticalAlignment='Top' Margin='18'>
          <StackPanel Orientation='Horizontal' x:Name='Angles'>
            <RadioButton Content='立体' IsChecked='True'/><RadioButton Content='正视'/><RadioButton Content='俯视'/>
          </StackPanel>
        </Border>
        <Button x:Name='Fit' HorizontalAlignment='Right' VerticalAlignment='Top' Margin='18' ToolTip='恢复立体视角与缩放'>
          <StackPanel Orientation='Horizontal'>
            <Path Stroke='#625F5B' StrokeThickness='1.5' StrokeLineJoin='Round' StrokeStartLineCap='Round' StrokeEndLineCap='Round'
                  Data='M2,5 A6,6 0 1 1 2,11 M2,1 V5 H6' Margin='0,0,6,0' VerticalAlignment='Center'/>
            <TextBlock Text='复位' FontSize='13'/>
          </StackPanel>
        </Button>
        <StackPanel VerticalAlignment='Bottom' HorizontalAlignment='Left' Margin='23,0,12,19' IsHitTestVisible='False'>
          <TextBlock x:Name='Measure' FontWeight='SemiBold' FontSize='14' Foreground='#48433E'/>
          <TextBlock x:Name='Faces' Margin='0,4,0,0' FontSize='12' Foreground='#706B66'/>
        </StackPanel>
        <TextBlock x:Name='Tips' VerticalAlignment='Bottom' HorizontalAlignment='Right' Margin='0,0,22,19'
            Foreground='#706B66' FontSize='12' Text='拖动旋转  ·  滚轮缩放' IsHitTestVisible='False'/>
      </Grid>
      <Border Grid.Column='1' BorderBrush='#EAE6E2' BorderThickness='1,0,0,0'>
        <ScrollViewer VerticalScrollBarVisibility='Auto' HorizontalScrollBarVisibility='Disabled'>
          <StackPanel Margin='21,22,21,20'>
            <TextBlock Text='基础体' FontSize='15' FontWeight='SemiBold'/>
            <UniformGrid x:Name='Shapes' Rows='1' Margin='-2,12,-2,0'>
              <UniformGrid.Resources><Style TargetType='RadioButton' BasedOn='{StaticResource {x:Type RadioButton}}'>
                <Setter Property='Padding' Value='1,9'/><Setter Property='Margin' Value='1,0'/>
              </Style></UniformGrid.Resources>
              <RadioButton AutomationProperties.Name='长方体'><StackPanel>
                <Path Style='{StaticResource symbol}' Data='M2,9 L12,4 L26,10 L16,15 Z M2,9 V19 L16,25 L26,20 V10 M16,15 V25'/>
                <TextBlock HorizontalAlignment='Center' Text='长方体'/>
              </StackPanel></RadioButton>
              <RadioButton AutomationProperties.Name='圆柱'><StackPanel>
                <Path Style='{StaticResource symbol}' Data='M5,7 A9,4 0 1 0 23,7 A9,4 0 1 0 5,7 M5,7 V21 A9,4 0 0 0 23,21 V7'/>
                <TextBlock HorizontalAlignment='Center' Text='圆柱'/>
              </StackPanel></RadioButton>
              <RadioButton AutomationProperties.Name='圆管'><StackPanel>
                <Path Style='{StaticResource symbol}' Data='M3,9 A11,5 0 1 0 25,9 A11,5 0 1 0 3,9 M3,9 V19 A11,5 0 0 0 25,19 V9 M8,9 A6,2.3 0 1 0 20,9 A6,2.3 0 1 0 8,9'/>
                <TextBlock HorizontalAlignment='Center' Text='圆管'/>
              </StackPanel></RadioButton>
              <RadioButton AutomationProperties.Name='花瓶' IsChecked='True'><StackPanel>
                <Path Style='{StaticResource symbol}' Data='M9,4 A5,1.8 0 1 0 19,4 A5,1.8 0 1 0 9,4 M9,4 C13,12 2,12 6,21 Q7,24 9,25 Q14,27 19,25 Q21,24 22,21 C26,12 15,12 19,4'/>
                <TextBlock HorizontalAlignment='Center' Text='花瓶'/>
              </StackPanel></RadioButton>
            </UniformGrid>
            <Border Height='1' Background='#EDEAE6' Margin='0,20,0,18'/>
            <DockPanel>
              <StackPanel x:Name='Units' DockPanel.Dock='Right' Orientation='Horizontal'>
                <RadioButton Content='mm' ToolTip='毫米' IsChecked='True'/>
                <RadioButton Content='cm' ToolTip='厘米'/><RadioButton Content='in' ToolTip='英寸'/>
              </StackPanel>
              <TextBlock Text='尺寸' FontSize='15' VerticalAlignment='Center' FontWeight='SemiBold'/>
            </DockPanel>
            <StackPanel x:Name='Fields' Margin='0,11,0,0'/>
            <TextBlock x:Name='Note' Margin='0,10,0,0' TextWrapping='Wrap' LineHeight='20' FontSize='12.5'/>
            <Button x:Name='Reset' Content='恢复默认尺寸' Margin='-7,8,0,5' HorizontalAlignment='Left'
                    Padding='7,6' Foreground='#B03322' FontSize='13'/>
          </StackPanel>
        </ScrollViewer>
      </Border>
    </Grid>
  </Grid>
</Window>";

    static SolidColorBrush Paint(string rgb) {
        var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(rgb));
        brush.Freeze();
        return brush;
    }

    // A single textured quad gives the model a ground reference without a render loop.
    static GeometryModel3D Ground(double span, double width, double depth) {
        double edge = span*2.4, z = -span*.0002;
        var plane = new MeshGeometry3D {
            Positions = new Point3DCollection { new Point3D(-edge,-edge,z), new Point3D(edge,-edge,z),
                                               new Point3D(edge,edge,z), new Point3D(-edge,edge,z) },
            TriangleIndices = new Int32Collection { 0,1,2,0,2,3 },
            TextureCoordinates = new PointCollection { new Point(0,0),new Point(1,0),new Point(1,1),new Point(0,1) }
        };
        var drawing = new DrawingGroup();
        using (var dc = drawing.Open()) {
            dc.DrawRectangle(Brushes.Transparent,null,new Rect(0,0,1024,1024));
            var pen = new Pen(Paint("#AFA396"),1.2);
            dc.PushOpacityMask(new RadialGradientBrush(Color.FromArgb(125,0,0,0),Colors.Transparent));
            for (int i=0; i<=1024; i+=32) {
                dc.DrawLine(pen,new Point(i,0),new Point(i,1024));
                dc.DrawLine(pen,new Point(0,i),new Point(1024,i));
            }
            dc.Pop();
            var shade = new RadialGradientBrush();
            shade.GradientStops.Add(new GradientStop(Color.FromArgb(94,64,44,33),0));
            shade.GradientStops.Add(new GradientStop(Color.FromArgb(52,64,44,33),.55));
            shade.GradientStops.Add(new GradientStop(Color.FromArgb(0,64,44,33),1));
            dc.DrawEllipse(shade,null,new Point(516,517),width*440/edge,depth*440/edge);
        }
        var texture = new DrawingBrush(drawing);
        RenderOptions.SetCachingHint(texture,CachingHint.Cache);
        var floor = new GeometryModel3D(plane,new DiffuseMaterial(texture));
        floor.Freeze();
        return floor;
    }

    internal sealed class Editor {
        internal readonly Window View;
        internal MeshGeometry3D Mesh { get; private set; }
        readonly double[][] sizes = new double[4][];
        readonly List<TextBox> entries = new List<TextBox>();
        readonly OrthographicCamera camera = new OrthographicCamera();
        readonly GeometryModel3D model = new GeometryModel3D();
        readonly ModelVisual3D ground = new ModelVisual3D();
        readonly Grid stage;
        readonly Viewport3D viewport;
        Shape shape = Shape.Vase;
        int unit;
        bool valid;
        string saved;
        double yaw, pitch, zoom;
        Point mouse;

        T Find<T>(string name) where T : class { return (T)View.FindName(name); }
        Panel Group(string name) { return Find<Panel>(name); }
        Button ButtonFor(string name) { return Find<Button>(name); }
        TextBlock Label(string name) { return Find<TextBlock>(name); }
        void Choices(string name, Action<int> select) {
            var group = Group(name);
            for (int i=0; i<group.Children.Count; i++) {
                int index = i;
                ((RadioButton)group.Children[i]).Checked += delegate { select(index); };
            }
        }
        internal Editor(Window owner) {
            View = (Window)XamlReader.Parse(Layout);
            View.Tag = this;
            if (owner!=null) { View.Owner=owner; View.Icon=owner.Icon; View.ShowInTaskbar=false; }
            else View.WindowStartupLocation=WindowStartupLocation.CenterScreen;
            var work = SystemParameters.WorkArea;
            View.MinWidth = Math.Min(700,work.Width*.96);
            View.MinHeight = Math.Min(460,work.Height*.94);
            View.Width = Math.Min(970,work.Width*.96);
            View.Height = Math.Min(650,work.Height*.94);
            for (int i=0; i<sizes.Length; i++) sizes[i]=(double[])Defaults[i].Clone();
            stage = Find<Grid>("Stage");
            viewport = Find<Viewport3D>("Viewport");
            SetupScene();
            Choices("Shapes", delegate(int i) { shape=(Shape)i; LoadFields(); SetAngle(0); });
            Choices("Units", delegate(int i) { unit=i; LoadFields(); });
            Choices("Angles",SetAngle);
            ButtonFor("Fit").Click += delegate { SetAngle(0); };
            ButtonFor("Reset").Click += delegate {
                sizes[(int)shape]=(double[])Defaults[(int)shape].Clone();
                LoadFields();
            };
            ButtonFor("Export").Click += delegate { SaveAs(); };
            ButtonFor("OpenFile").Click += delegate { PreviewSaved(); };
            View.PreviewKeyDown += delegate(object sender, KeyEventArgs e) {
                if (e.Key==Key.S && Keyboard.Modifiers==ModifierKeys.Control) {
                    e.Handled=true;
                    if (!e.IsRepeat && valid) SaveAs();
                }
            };
            LoadFields();
            SetAngle(0);
        }

        void SetupScene() {
            var lights = new Model3DGroup();
            lights.Children.Add(new AmbientLight(Color.FromRgb(100,95,93)));
            lights.Children.Add(new DirectionalLight(Color.FromRgb(222,218,211),new Vector3D(.7,1,-1.35)));
            lights.Children.Add(new DirectionalLight(Color.FromRgb(128,129,142),new Vector3D(-1,-.55,-.35)));
            var clay = new MaterialGroup();
            clay.Children.Add(new DiffuseMaterial(Paint("#CD7352")));
            clay.Children.Add(new SpecularMaterial(Paint("#42342C"),36));
            clay.Freeze();
            model.Material=clay;
            viewport.Camera=camera;
            viewport.Children.Add(new ModelVisual3D { Content=lights });
            viewport.Children.Add(ground);
            viewport.Children.Add(new ModelVisual3D { Content=model });
            stage.SizeChanged += delegate { CameraPosition(); };
            stage.MouseLeftButtonDown += delegate(object sender, MouseButtonEventArgs e) {
                stage.Focus();
                if (e.ClickCount==2) { SetAngle(0); return; }
                mouse=e.GetPosition(stage);
                stage.CaptureMouse();
            };
            stage.MouseLeftButtonUp += delegate { stage.ReleaseMouseCapture(); };
            stage.MouseMove += delegate(object sender, MouseEventArgs e) {
                if (!stage.IsMouseCaptured || e.LeftButton!=MouseButtonState.Pressed) return;
                Point next=e.GetPosition(stage);
                Rotate((mouse.X-next.X)*.009,(next.Y-mouse.Y)*.009);
                mouse=next;
            };
            stage.MouseWheel += delegate(object sender, MouseWheelEventArgs e) {
                zoom=Math.Max(.35,Math.Min(5,zoom*Math.Pow(1.12,e.Delta/120.0)));
                CameraPosition();
                e.Handled=true;
            };
            stage.KeyDown += delegate(object sender, KeyEventArgs e) {
                switch (e.Key) {
                    case Key.Left: Rotate(.12,0); break;
                    case Key.Right: Rotate(-.12,0); break;
                    case Key.Up: Rotate(0,.12); break;
                    case Key.Down: Rotate(0,-.12); break;
                    case Key.Home: SetAngle(0); break;
                    default: return;
                }
                e.Handled=true;
            };
        }
        void Rotate(double x, double y) {
            foreach (RadioButton b in Group("Angles").Children) b.IsChecked=false;
            yaw=(yaw+x)%(2*Math.PI);
            pitch=Math.Max(-Math.PI/2,Math.Min(Math.PI/2,pitch+y));
            CameraPosition();
        }
        void SetAngle(int index) {
            var radio=(RadioButton)Group("Angles").Children[index];
            if (radio.IsChecked!=true) { radio.IsChecked=true; return; }
            yaw=index==0 ? .56 : 0;
            pitch=index==0 ? .36 : index==1 ? 0 : Math.PI/2;
            zoom=1;
            CameraPosition();
        }
        void CameraPosition() {
            Label("Tips").Visibility=stage.ActualWidth<322 ? Visibility.Collapsed : Visibility.Visible;
            if (Mesh==null || stage.ActualHeight<=0 || stage.ActualWidth<=0 || zoom<=0) return;
            Rect3D b=Mesh.Bounds;
            double span=Math.Max(b.SizeX,Math.Max(b.SizeY,b.SizeZ));
            double x=Math.Sin(yaw), y=-Math.Cos(yaw), s=Math.Sin(pitch), c=Math.Cos(pitch);
            var dir=new Vector3D(x*c,y*c,s);
            var center=new Point3D(0,0,b.SizeZ/2);
            camera.Position=center+dir*(4*span);
            camera.LookDirection=-dir;
            camera.UpDirection=new Vector3D(-x*s,-y*s,c);
            camera.NearPlaneDistance=span*.01;
            camera.FarPlaneDistance=span*10;
            double across=shape==Shape.Box ? Math.Abs(y)*b.SizeX+Math.Abs(x)*b.SizeY : b.SizeX;
            double depth=shape==Shape.Box ? Math.Abs(x)*b.SizeX+Math.Abs(y)*b.SizeY : b.SizeY;
            double high=depth*Math.Abs(s)+b.SizeZ*c;
            double aspect=stage.ActualWidth/stage.ActualHeight;
            camera.Width=Math.Max(across*1.35,high*aspect*1.48)/zoom;
        }

        void LoadFields() {
            var stack=Group("Fields");
            stack.Children.Clear();
            entries.Clear();
            double[] dims=sizes[(int)shape];
            for (int i=0; i<dims.Length; i++) {
                string caption=Labels[(int)shape][i];
                var row=new DockPanel { Margin=new Thickness(0,5,0,5) };
                row.Children.Add(new TextBlock { Text=caption, Width=86, VerticalAlignment=VerticalAlignment.Center });
                var field=new Border { Style=(Style)View.FindResource("entry") };
                var panel=new DockPanel();
                var suffix=new TextBlock { Text=Units[unit], FontSize=12, Foreground=Paint("#736D67"),
                    Margin=new Thickness(7,0,0,0), VerticalAlignment=VerticalAlignment.Center };
                DockPanel.SetDock(suffix,Dock.Right);
                panel.Children.Add(suffix);
                var box=new TextBox { Text=Format(dims[i]), MaxLength=18, FontSize=15, BorderThickness=new Thickness(0),
                    Foreground=Paint("#282521"), Background=Brushes.Transparent, Padding=new Thickness(0) };
                System.Windows.Automation.AutomationProperties.SetName(box,caption+" "+Units[unit]);
                box.ToolTip="输入尺寸，按 ↑ 或 ↓ 微调。按住 Shift 可加大步长。";
                box.GotKeyboardFocus += delegate { box.SelectAll(); };
                box.PreviewKeyDown += Nudge;
                box.TextChanged += delegate { Redraw(); };
                panel.Children.Add(box);
                entries.Add(box);
                field.Child=panel;
                row.Children.Add(field);
                stack.Children.Add(row);
            }
            Redraw();
        }
        string Format(double mm) { return (mm/Factors[unit]).ToString("0.########",Inv); }
        string Short(double mm) { return (mm/Factors[unit]).ToString("0.####",Inv); }
        void Nudge(object sender, KeyEventArgs e) {
            if (e.Key!=Key.Up && e.Key!=Key.Down) return;
            var box=(TextBox)sender;
            double value;
            if (!Double.TryParse(box.Text.Trim(),NumberStyles.AllowDecimalPoint,Inv,out value)) return;
            double step=unit==0 ? 1 : unit==1 ? .1 : .01;
            if ((Keyboard.Modifiers & ModifierKeys.Shift)!=0) step*=10;
            value+=(e.Key==Key.Up ? step : -step);
            if (value>0 && value*Factors[unit]<=5000.00000001) {
                box.Text=value.ToString("0.########",Inv);
                box.SelectAll();
            }
            e.Handled=true;
        }
        string Detail(double[] d) {
            string suffix=" "+Units[unit];
            switch (shape) {
                case Shape.Cylinder: return "半径 "+Short(d[0]/2)+suffix+"，圆周由 "+Sides+" 段构成。";
                case Shape.Tube: return "管壁厚 "+Short((d[0]-d[1])/2)+suffix+"，中心孔贯通两端。";
                case Shape.Vase: return "瓶口内径 "+Short(d[2]-2*d[3])+suffix+"，底厚 "+Short(d[3])+suffix+"。\n壁厚沿半径计算。";
                default: return "长度、宽度和高度分别对应 X、Y、Z 轴。";
            }
        }
        void Redraw() {
            var d=(double[])sizes[(int)shape].Clone();
            string error=null;
            for (int i=0; i<d.Length; i++) {
                string text=entries[i].Text.Trim();
                if (text==Format(d[i])) continue; // Keep full precision on a unit switch.
                double value;
                if (!Double.TryParse(text,NumberStyles.AllowDecimalPoint,Inv,out value)) {
                    error="请输入有效的"+Labels[(int)shape][i]+"，小数请用点号。";
                    break;
                }
                d[i]=value*Factors[unit];
            }
            if (error==null) error=Validate(shape,d);
            valid=error==null;
            ButtonFor("Export").IsEnabled=Group("Units").IsEnabled=valid;
            Label("Note").Text=error ?? Detail(d);
            Label("Note").Foreground=Paint(valid ? "#716B66" : "#B03322");
            viewport.Opacity=valid ? 1 : .45;
            if (!valid) {
                Label("Measure").Text="尺寸待修正";
                Label("Faces").Text="当前预览保留上次有效尺寸";
                return;
            }
            sizes[(int)shape]=d;
            Mesh=Make(shape,d);
            model.Geometry=Mesh;
            var b=Mesh.Bounds;
            double span=Math.Max(b.SizeX,Math.Max(b.SizeY,b.SizeZ));
            double foot=shape==Shape.Vase ? .62 : 1;
            ground.Content=Ground(span,b.SizeX*foot,b.SizeY*foot);
            string dimensions=shape==Shape.Box ? Short(d[0])+" × "+Short(d[1])+" × "+Short(d[2]) :
                "Ø"+Short(d[0])+" × "+Short(b.SizeZ);
            Label("Measure").Text=dimensions+" "+Units[unit];
            Label("Faces").Text=Names[(int)shape]+"  ·  "+(Mesh.TriangleIndices.Count/3).ToString("N0",Inv)+" 个三角面";
            CameraPosition();
        }

        internal SaveFileDialog CreateSaveDialog() {
            return new SaveFileDialog {
                Title="另存为 STL", DefaultExt=".stl", Filter="ASCII STL (*.stl)|*.stl",
                FileName=Names[(int)shape]+".stl", AddExtension=true, OverwritePrompt=true,
                CheckPathExists=true, ValidateNames=true, RestoreDirectory=true, DereferenceLinks=false
            };
        }
        void SaveAs() {
            if (!valid) return;
            try {
                var dialog=CreateSaveDialog();
                if (dialog.ShowDialog(View)!=true) return;
                string path=LocalStl(dialog.FileName);
                SaveTo(path,File.Exists(path));
            } catch (Exception e) {
                MessageBox.Show(View,"未能保存模型。\n"+e.Message,"基础建模",MessageBoxButton.OK,MessageBoxImage.Warning);
            }
        }
        internal void SaveTo(string path, bool replace) {
            if (!valid) throw new InvalidOperationException("请先修正尺寸。");
            SaveStl(path,Mesh,replace);
            saved=path;
            Label("Saved").Text="上次保存  "+Path.GetFileName(path);
            Label("Saved").ToolTip=path;
            ButtonFor("OpenFile").ToolTip="预览已保存的文件\n"+path;
            ButtonFor("OpenFile").Visibility=Visibility.Visible;
        }
        void PreviewSaved() {
            try {
                string path=LocalStl(saved);
                if (!File.Exists(path)) throw new FileNotFoundException("文件已移动或删除。");
                ModelViewer.Open(View,path);
            } catch (Exception e) {
                MessageBox.Show(View,"无法预览已保存的文件。\n"+e.Message,"基础建模",MessageBoxButton.OK,MessageBoxImage.Information);
            }
        }
    }
}
