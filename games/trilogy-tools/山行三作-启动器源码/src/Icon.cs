using System;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.IO;

namespace ShanXing
{
    internal class IconBuilder
    {
        [STAThread]
        static void Main(string[] args)
        {
            int[] sizes={16,24,32,48,64,128,256};
            using(var writer = new BinaryWriter(File.Create(args[0])))
            {
                writer.Write((short)0);writer.Write((short)1);writer.Write((short)sizes.Length);
                int offset=6+16*sizes.Length;
                foreach(int size in sizes)
                {
                    var v=new DrawingVisual();
                    using(var dc=v.RenderOpen())
                    {
                        dc.PushTransform(new ScaleTransform(size/56.0,size/56.0));
                        dc.DrawRoundedRectangle(new SolidColorBrush(Color.FromRgb(14,35,54)),null,new Rect(0,0,56,56),12,12);
                        dc.PushTransform(new TranslateTransform(1,1));
                        Ink.DrawMark(dc);dc.Pop();dc.Pop();
                    }
                    var icon=new RenderTargetBitmap(size,size,96,96,PixelFormats.Pbgra32);icon.Render(v);
                    var png=new PngBitmapEncoder();png.Frames.Add(BitmapFrame.Create(icon));
                    using(var ms=new MemoryStream())
                    {
                        png.Save(ms);
                        writer.Write((byte)size);writer.Write((byte)size);writer.Write((short)0);
                        writer.Write((short)1);writer.Write((short)32);writer.Write((int)ms.Length);writer.Write(offset);
                        long next=writer.BaseStream.Position;
                        writer.BaseStream.Position=offset;writer.Write(ms.ToArray());offset+=(int)ms.Length;
                        writer.BaseStream.Position=next;
                    }
                }
            }
        }
    }
}