using System;
using System.Windows;
using System.Windows.Media;

namespace ShanXing
{
    internal sealed class Ink : FrameworkElement
    {
        readonly bool crest;
        internal Ink(bool mark) { crest = mark; IsHitTestVisible = false; }
        static SolidColorBrush ColorOf(string hex)
        {
            var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex));
            brush.Freeze();
            return brush;
        }
        internal static void DrawMark(DrawingContext dc)
        {
            Brush gold = ColorOf("#F5D99D");
            dc.DrawEllipse(null,new Pen(gold,1.55),new Point(27,27),24.2,24.2);
            dc.DrawEllipse(gold,null,new Point(32.5,16.5),5.1,5.1);
            dc.DrawGeometry(gold,null,Geometry.Parse("M0 37 L10 30 16 29 26 16 34 27 38 25 53 37 39 32 36 35 26 23 19 34 16 32 10 36Z"));
            dc.DrawGeometry(gold,null,Geometry.Parse("M10 40 Q25 35 41 40 Q25 38 10 40Z M20 44 Q27 41 34 44Z"));
        }
        protected override void OnRender(DrawingContext dc)
        {
            if (crest) { DrawMark(dc); return; }
            // A static, seeded ink wash. All coordinates are in the design frame.
            var veil = new LinearGradientBrush(Colors.White,Colors.Transparent,0);
            veil.GradientStops.Insert(1,new GradientStop(Colors.White,.47));
            dc.PushOpacityMask(veil);
            var rand = new Random(151);
            var mist = new RadialGradientBrush(Color.FromArgb(79,135,191,206),Color.FromArgb(0,80,150,181));
            dc.DrawEllipse(mist,null,new Point(174,510),315,172);
            for(int i=0;i<52;i++)
                dc.DrawEllipse(ColorOf("#5CC3DCEE"),null,new Point(rand.Next(1,352),rand.Next(38,505)),.75,.75);
            for(int i=0;i<4;i++)
            {
                var ridge = new StreamGeometry();
                using(var path = ridge.Open())
                {
                    path.BeginFigure(new Point(0,682),true,true);
                    double variation=0;
                    for(int x=0;x<=590;x+=2)
                    {
                        double t=x/30.0;
                        variation=variation*.8+(rand.NextDouble()-.5)*6;
                        double y=476+i*42+43*Math.Sin(t*.86+i*.7)+18*Math.Sin(t*2.16-i*.48)+variation;
                        if(x>310)y+=(x-310)*1.15;
                        path.LineTo(new Point(x,y),true,false);
                    }
                    path.LineTo(new Point(590,682),true,false);
                }
                dc.DrawGeometry(ColorOf(new[]{"#334C718A","#50425F75","#8234566A","#CA0F2538"}[i]),null,ridge);
            }
            dc.DrawGeometry(ColorOf("#DA0A192B"),null,Geometry.Parse("M0 572 L26 584 39 592 65 594 91 628 122 633 139 657 225 677 H0 Z"));
            Pine(dc,18,578,84); Pine(dc,48,591,60); Pine(dc,75,596,40);
            dc.Pop();
            dc.DrawGeometry(null,new Pen(ColorOf("#75C8DBE3"),1.5),Geometry.Parse("M191 472 Q197 470 201 475 Q203 469 211 468 M210 482 Q214 480 217 483 Q221 480 226 480 M236 471 Q240 469 243 472 Q247 468 251 469"));
        }
        static void Pine(DrawingContext c,double x,double y,double h)
        {
            c.PushTransform(new TranslateTransform(x,y));c.PushTransform(new ScaleTransform(h/64,h/64));
            var shade=ColorOf("#ED0A1D2E");
            c.DrawGeometry(shade,null,Geometry.Parse("M-1 2 L-2 -21 -13 -18 -9 -21 -24 -18 -6 -33 -15 -30 -4 -42 -11 -40 0 -64 7 -46 3 -47 14 -32 6 -34 22 -22 4 -26 24 -13 11 -15 3 -19 2 2Z"));
            c.Pop(); c.Pop();
        }
    }
}
