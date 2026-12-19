using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Media3D;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public sealed partial class Shell {
    const string MeshTool="bench_mesh";
    static readonly SemaphoreSlim MeshReaders=new SemaphoreSlim(2);
    static readonly Dictionary<string,string> Shapes=new Dictionary<string,string>{
        {"box","长方体"},{"cylinder","圆柱"},{"tube","圆管"},{"vase","花瓶"},
        {"sphere","球体"},{"torus","圆环"},{"frustum","圆台"},{"lathe","旋转体"}
    };
    static object MeshDefinition(){
        return new {type="function",name=MeshTool,deferLoading=false,
            description="Create a real 3D STL file in the current working directory. 用户要求实际三维模型时使用。只询问、看图、渲染效果图或明确不要本地制作时不调用。按给定尺寸换算毫米，不能用无关几何体或 SVG 冒充成品。不支持的复杂形体请用其他真实建模工具。成功时会显示可打开的模型卡片。 "+MeshMaker.Help,
            inputSchema=new {type="object",additionalProperties=false,
                properties=new {kind=new {type="string",@enum=Shapes.Keys.ToArray()},
                                dimensions=new {type="array",items=new {type="number"},minItems=1,maxItems=256}},
                required=new[]{"kind","dimensions"}}};
    }

    static double[] MeshDimensions(Obj args){
        var a=Json.Items(args,"dimensions");
        if(a.Length<1||a.Length>256)throw new ArgumentException("请提供有效的毫米尺寸。");
        var result=new double[a.Length];
        for(int i=0;i<a.Length;i++){
            var v=a[i];
            if(!(v is int||v is long||v is decimal||v is double||v is float))
                throw new ArgumentException("尺寸只接受数值。");
            result[i]=Convert.ToDouble(v,CultureInfo.InvariantCulture);
            if(double.IsInfinity(result[i])||double.IsNaN(result[i]))throw new ArgumentException("尺寸不合法。");
        }
        return result;
    }

    async void MeshRequest(Rpc owner,Job j,Obj data,object id){
        bool ok=false;
        string answer="当前会话无法写入三维模型，未生成文件。";
        string turnId=Json.Str(data,"turnId");
        string call=Json.Str(data,"callId");
        string tmp=null;
        bool staged=false;
        try{
            if(j==null||owner==null||owner!=rpc||closing||offline||turnId==""||j.Turn!=turnId||j.Stopping||
               permission<1||IsDevelopment||Launcher.route.Chat||j.Drawing||j.MakingVideo||
               call.Length==0||call.Length>256||!j.PictureCalls.Add(call))return;
            var args=Json.Get(data,"arguments") as Obj;
            string kind=Json.Str(args,"kind");
            if(args==null||args.Count!=2||!Shapes.ContainsKey(kind))throw new ArgumentException("请指定支持的形体和尺寸，不接受文件路径。");
            double[] values=MeshDimensions(args);
            string leaf="BENCH_"+kind+"_"+DateTime.Now.ToString("yyyyMMdd_HHmmss",CultureInfo.InvariantCulture)+
                "_"+Guid.NewGuid().ToString("N").Substring(0,8)+".stl";
            string path=Path.Combine(folder,leaf);
            tmp=Path.Combine(folder,".bench-stage-"+Guid.NewGuid().ToString("N")+".stl");
            Phase(j,"正在构建三维网格…");
            int triangles=await Task.Run(()=>MeshMaker.Save(tmp,kind,values));
            staged=true;
            if(!MeshCurrent(owner,j,turnId)){answer="建模已停止。";return;}
            Phase(j,"正在检查三维文件…");
            var model=await Task.Run(()=>ModelViewer.Load(tmp,CancellationToken.None));
            if(model.Triangles!=triangles||model.Size.X<=0||model.Size.Y<=0||model.Size.Z<=0)
                throw new InvalidDataException();
            if(!MeshCurrent(owner,j,turnId)){answer="建模已停止。";return;}
            // Only publish the exact file that passed the viewer's own reader.
            // Never take a path or an overwrite flag from tool input.
            File.Move(tmp,path);
            staged=false;
            ok=true;
            answer="已生成三维模型 · "+leaf+" · "+kind+" · "+triangles.ToString(CultureInfo.InvariantCulture);
        }catch(ArgumentException e){answer="建模未完成。"+Cut(Json.Clean(e.Message),150);}
        catch(Exception){answer="三维文件未通过保存或回读检查，请核对尺寸和工作目录权限。";}
        finally{
            if(staged)try{File.Delete(tmp);}catch{}
            if(owner!=null&&owner==rpc&&!closing&&!offline){
                try{owner.Write(new {id=id,result=ToolReceipt(ok,answer)});}catch{}
                if(j!=null&&j.Turn==turnId&&!j.Stopping){
                    j.MeshIncomplete=!ok;
                    Phase(j,ok?"三维模型已验证，正在整理回复…":"建模未完成，正在整理回复…");
                }
            }
        }
    }
    bool MeshCurrent(Rpc owner,Job j,string tid){
        return !closing&&!offline&&rpc==owner&&j.Turn==tid&&!j.Stopping&&permission>0;
    }

    void MeshResult(Job j,object item){
        var status=Json.Str(item,"status");
        if(status=="inProgress")return;
        string id=Json.Str(item,"id");
        if(id!=""&&!j.ShownPictures.Add("mesh/"+id))return;
        string message=Json.Items(item,"contentItems").Select(x=>Json.Str(x,"text")).FirstOrDefault()??"";
        if(status!="completed"||object.Equals(Json.Get(item,"success"),false)){
            Bubble(j,"提示",message==""?"三维模型未生成。":Cut(Json.Clean(message),200));return;
        }
        var match=Regex.Match(message,@"\A已生成三维模型 · (BENCH_[a-z]{3,10}_[0-9]{8}_[0-9]{6}_[a-f0-9]{8}\.stl) · ([a-z]{3,10}) · ([0-9]{1,6})\z");
        if(!match.Success||!Shapes.ContainsKey(match.Groups[2].Value)||!match.Groups[1].Value.StartsWith("BENCH_"+match.Groups[2].Value+"_",StringComparison.Ordinal))return;
        string leaf=match.Groups[1].Value,kind=match.Groups[2].Value;
        string path=Path.Combine(folder,leaf);
        string title=Shapes[kind]+"   ·   STL";
        int count=int.Parse(match.Groups[3].Value,CultureInfo.InvariantCulture);
        j.Group="";j.Details=null;j.Summary=null;
        var card=new StackPanel{Tag="generated-mesh",Margin=new Thickness(0,6,0,12),MaxWidth=420,HorizontalAlignment=HorizontalAlignment.Left};
        var box=new Border{BorderThickness=new Thickness(1),BorderBrush=ColorOf("#E9E5E0"),
            CornerRadius=new CornerRadius(14),Padding=new Thickness(12),Child=card,HorizontalAlignment=HorizontalAlignment.Left,Margin=new Thickness(0,4,0,12)};
        var body=new StackPanel{VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(12,2,3,0)};
        body.Children.Add(new TextBlock{Text=title,FontSize=15,FontWeight=FontWeights.SemiBold,Foreground=ColorOf("#322E29")});
        var details=new TextBlock{Text=count.ToString("N0")+" 个三角面",FontSize=12,Foreground=ColorOf("#6D6762"),Margin=new Thickness(0,5,0,6)};
        body.Children.Add(details);
        var row=new StackPanel{Orientation=Orientation.Horizontal};
        var preview=new Button{Content="旋转查看",ToolTip="打开三维视图，拖动旋转、滚轮缩放",FontSize=13,Padding=new Thickness(10,5,10,5),
            Background=ColorOf("#FDF0ED"),Foreground=ColorOf("#AC3927")};
        var locate=new Button{Content="打开文件夹",ToolTip=path,Margin=new Thickness(5,0,0,0),FontSize=13,Padding=new Thickness(8,5,8,5)};
        row.Children.Add(preview);row.Children.Add(locate);body.Children.Add(row);
        var thumb=new Button{Width=114,Height=102,Padding=new Thickness(0),Background=ColorOf("#F8F6F3"),Content="STL",ToolTip="预览三维模型"};
        System.Windows.Automation.AutomationProperties.SetName(thumb,"预览"+title);
        var content=new WrapPanel();content.Children.Add(thumb);content.Children.Add(body);
        card.Children.Add(content);
        RoutedEventHandler open=delegate{try{ModelViewer.Open(Window,path);}catch{Status("无法打开模型，请核对文件位置。");}};
        thumb.Click+=open;preview.Click+=open;
        locate.Click+=delegate{
            try{if(!File.Exists(path))throw new FileNotFoundException();Process.Start("explorer.exe","/select,\""+path+"\"");}
            catch{Status("工作目录中没有找到该模型。");}
        };
        j.Spoken.Add(new Spoken{From="炸酱面",Body="[已生成三维模型] "+title+"  "+leaf});
        j.Messages.Children.Add(box);
        // Render only on demand for history, and retain only a small bitmap.
        RoutedEventHandler load=null;
        load=async delegate{
            thumb.Loaded-=load;
            await MeshReaders.WaitAsync();
            try{
                if(closing)return;
                var m=await Task.Run(()=>ModelViewer.Load(path,CancellationToken.None));
                if(closing)return;
                details.Text=String.Format(CultureInfo.InvariantCulture,"{0:0.##} × {1:0.##} × {2:0.##} mm",m.Size.X,m.Size.Y,m.Size.Z);
                thumb.Content=MeshThumb(m);
            }catch{details.Text="文件已移动或无法读取";}
            finally{MeshReaders.Release();}
        };
        thumb.Loaded+=load;
        if(j==visible){Layout();Scroll(j);}
    }

    Image MeshThumb(ModelViewer.Model data){
        var viewport=new Viewport3D{Width=222,Height=198,Camera=new OrthographicCamera(
            new Point3D(3,-4,2.6),new Vector3D(-3,4,-2.6),new Vector3D(0,0,1),2.45)};
        var scene=new Model3DGroup();
        scene.Children.Add(new AmbientLight(Color.FromRgb(82,71,71)));
        scene.Children.Add(new DirectionalLight(Color.FromRgb(255,245,227),new Vector3D(.6,.55,-.65)));
        scene.Children.Add(new DirectionalLight(Color.FromRgb(118,148,172),new Vector3D(-.6,.25,-.45)));
        var material=new DiffuseMaterial(ColorOf("#D77C5A"));
        foreach(var part in data.Meshes)scene.Children.Add(new GeometryModel3D(part,material){BackMaterial=material});
        viewport.Children.Add(new ModelVisual3D{Content=scene});
        viewport.Measure(new Size(222,198));viewport.Arrange(new Rect(0,0,222,198));viewport.UpdateLayout();
        var bitmap=new System.Windows.Media.Imaging.RenderTargetBitmap(222,198,96,96,PixelFormats.Pbgra32);
        bitmap.Render(viewport);bitmap.Freeze();
        return new Image{Width=111,Height=99,Source=bitmap};
    }
}
