using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;
using System.Linq;
using TubaWinUi3.Services;

namespace InspectionLite;

internal static class ComparisonImage
{
    internal static void SaveJpeg(string file, LiteRecord before, LiteRecord after, bool cleaning)
    {
        var result = Comparison.Compare(before, after, cleaning);
        if (!result.Allowed) throw new InvalidDataException(result.Message);
        string final = Comparison.ReportPath(file, before, after);
        if (File.Exists(final)) throw new IOException("该文件已存在，请使用新的文件名。");
        const int width = 1600, margin = 64, gap = 24, padding = 24;
        int content = width - margin * 2, cardWidth = (content - gap) / 2;
        using var title = new Font("Microsoft YaHei UI", 46, FontStyle.Bold, GraphicsUnit.Pixel);
        using var heading = new Font("Microsoft YaHei UI", 28, FontStyle.Bold, GraphicsUnit.Pixel);
        using var body = new Font("Microsoft YaHei UI", 25, FontStyle.Regular, GraphicsUnit.Pixel);
        using var valueFont = new Font("Microsoft YaHei UI", 29, FontStyle.Bold, GraphicsUnit.Pixel);
        using var small = new Font("Microsoft YaHei UI", 22, FontStyle.Regular, GraphicsUnit.Pixel);
        using var format = new StringFormat { Trimming = StringTrimming.None };
        using var measuring = new Bitmap(1, 1);
        using var measure = Graphics.FromImage(measuring);
        measure.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        int Height(string text, Font font, int available) => Math.Max(font.Height, (int)Math.Ceiling(measure.MeasureString(text, font, available, format).Height)) + 10;
        string Device(LiteRecord r) => r.TestTime.ToString("yyyy-MM-dd HH:mm:ss") + "\n\n" + r.CpuName + "\n" + r.GpuName
            + "\n\nCPU-Z " + r.Cpu.ToolVersion + " · FurMark " + r.Gpu.ToolVersion + "\n"
            + r.Gpu.Width + " × " + r.Gpu.Height + " · " + r.Gpu.Demo + " · " + r.Gpu.RequestedSeconds + " 秒";
        var rows = new List<Difference>(result.Rows) { result.Power };
        string[] headers = { "项目", cleaning ? "清灰前" : "记录 A", cleaning ? "清灰后" : "记录 B", "实测变化" };
        int[] columns = { 370, 280, 280, content - 930 };
        string[] Cells(Difference row) => new[] { row.Label, InspectionMeasurements.Metric(row.Before, row.Unit), InspectionMeasurements.Metric(row.After, row.Unit), row.Change.Replace("（", "\n（") };
        int[] rowHeights = rows.Select(row => Cells(row).Select((text, i) => Height(text, i == 0 ? body : valueFont, columns[i] - 36)).Max() + 30).ToArray();
        int cardHeight = Math.Max(Height(Device(before), body, cardWidth - padding * 2), Height(Device(after), body, cardWidth - padding * 2)) + heading.Height + padding * 2 + 12;
        string note = result.Rows.Count == 0 && cleaning ? "这两次记录暂无可列出的变化。功耗仅供参考。" : result.Message;
        string footer = "CPU-Z 单核 / 多核均为三轮平均；GPU 为正式测试时段平均。\n功耗仅供参考；原始验机记录另行保留。";
        int noticeHeight = Height(note, small, content), footerHeight = Height(footer, small, content);
        int height = margin * 2 + 110 + cardHeight + 26 + noticeHeight + 24 + 76 + rowHeights.Sum() + 36 + footerHeight;
        if (height > 20000) throw new InvalidDataException("记录文字过长，无法生成完整图片，请另存网页报告。");
        using var image = new Bitmap(width, height, PixelFormat.Format24bppRgb);
        image.SetResolution(144, 144);
        using var g = Graphics.FromImage(image);
        g.Clear(Color.White); g.SmoothingMode = SmoothingMode.HighQuality; g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        using var ink = new SolidBrush(Color.FromArgb(30, 49, 39));
        using var muted = new SolidBrush(Color.FromArgb(83, 105, 91));
        using var green = new SolidBrush(Color.FromArgb(34, 123, 68));
        using var light = new SolidBrush(Color.FromArgb(245, 248, 246));
        using var header = new SolidBrush(Color.FromArgb(233, 241, 235));
        using var line = new Pen(Color.FromArgb(218, 230, 222));
        string reportTitle = cleaning ? "清灰前后对比" : "不同机型对比";
        g.DrawString(reportTitle, title, ink, margin, margin, format);
        g.DrawString("验机软件 · 实测数据对比", small, muted, margin, margin + 68, format);
        int y = margin + 110;
        void Card(LiteRecord record, string label, int x)
        {
            g.FillRectangle(light, x, y, cardWidth, cardHeight);
            g.DrawRectangle(line, x, y, cardWidth, cardHeight);
            g.DrawString(label, heading, ink, x + padding, y + padding, format);
            g.DrawString(Device(record), body, ink, new RectangleF(x + padding, y + padding + heading.Height + 12, cardWidth - padding * 2, cardHeight - padding * 2 - heading.Height - 12), format);
        }
        Card(before, headers[1], margin); Card(after, headers[2], margin + cardWidth + gap);
        y += cardHeight + 26;
        g.DrawString(note, small, muted, new RectangleF(margin, y, content, noticeHeight), format);
        y += noticeHeight + 24;
        g.FillRectangle(header, margin, y, content, 76);
        int x = margin;
        for (int i = 0; i < 4; i++) { g.DrawString(headers[i], heading, ink, x + 18, y + 20, format); x += columns[i]; }
        y += 76;
        for (int r = 0; r < rows.Count; r++)
        {
            if (r % 2 == 0) g.FillRectangle(light, margin, y, content, rowHeights[r]);
            x = margin; string[] cells = Cells(rows[r]);
            for (int c = 0; c < 4; c++)
            {
                g.DrawString(cells[c], c == 0 ? body : valueFont, c == 3 && rows[r].Improved == true ? green : ink,
                    new RectangleF(x + 18, y + 15, columns[c] - 36, rowHeights[r] - 20), format);
                x += columns[c];
            }
            y += rowHeights[r]; g.DrawLine(line, margin, y, width - margin, y);
        }
        g.DrawString(footer, small, muted, new RectangleF(margin, y + 36, content, footerHeight), format);
        string directory = Path.GetDirectoryName(final);
        Directory.CreateDirectory(directory);
        string temporary = Path.Combine(directory, ".comparison-" + Guid.NewGuid().ToString("N") + ".tmp");
        try
        {
            using (var stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            using (var quality = new EncoderParameters(1))
            {
                quality.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 94L);
                image.Save(stream, ImageCodecInfo.GetImageEncoders().Single(codec => codec.FormatID == ImageFormat.Jpeg.Guid), quality);
                stream.Flush(true);
            }
            File.Move(temporary, final);
        }
        finally { if (File.Exists(temporary)) File.Delete(temporary); }
    }
}
