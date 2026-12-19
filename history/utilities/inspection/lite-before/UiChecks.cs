using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using TubaWinUi3.Services;

namespace InspectionLite;

internal static class UiChecks
{
    internal static int Run(string folderA, string folderB, string output)
    {
        var checks = new List<string>(); string failure = null;
        var a = RecordStore.ReadOne(Path.Combine(folderA, "result.json")); var b = RecordStore.ReadOne(Path.Combine(folderB, "result.json"));
        using var main = new MainForm(false, "", b);
        using var ready = new Timer { Interval = 150 };
        DateTime deadline = DateTime.Now.AddSeconds(40);
        void Check(string name, bool ok) { if (!ok) throw new Exception(name); checks.Add(name); }
        T Find<T>(Control parent, string name) where T : Control => (T)parent.Controls.Find(name, true).Single();
        string directory = Path.GetDirectoryName(Path.GetFullPath(output)); Directory.CreateDirectory(directory);
        void Picture(Form form, string name)
        {
            using var image = new Bitmap(form.Width, form.Height);
            form.DrawToBitmap(image, new Rectangle(0, 0, image.Width, image.Height)); image.Save(Path.Combine(directory, name), ImageFormat.Png);
        }
        ready.Tick += (_, _) =>
        {
            try
            {
                var status = Find<Label>(main, "LiteStatus");
                if (status.Text != "已载入真实测试记录") { if (DateTime.Now < deadline) return; throw new Exception("Main form did not load real record: " + status.Text); }
                ready.Stop();
                double?[] metrics = { b.Cpu.SingleCoreIterations, b.Cpu.MultiCoreIterations, b.Gpu.AvgFps, b.Gpu.AverageTemperatureC, b.Gpu.AveragePowerW };
                string[] units = { "分", "分", "FPS", "℃", "W" };
                for (int i = 0; i < 5; i++)
                {
                    var label = Find<Label>(main, "LiteMetric" + i);
                    Check("main real metric " + i, label.Text == InspectionMeasurements.Metric(metrics[i], units[i]));
                    var text = TextRenderer.MeasureText(label.Text, label.Font);
                    Check("main metric fits " + i, text.Width <= label.Width && text.Height <= label.Height);
                }
                Check("main start available without load", Find<Button>(main, "LiteStart").Enabled && !Find<Button>(main, "LiteStop").Enabled);
                foreach (string id in new[] { "LiteStart", "LiteStop", "LiteSave", "LiteOpen", "LiteCleaning", "LiteMachines" })
                {
                    var button = Find<Button>(main, id);
                    var size = TextRenderer.MeasureText(button.Text, button.Font);
                    Check(id + " complete text fits", button.ClientSize.Width >= size.Width + 4 && button.ClientSize.Height >= size.Height + 4);
                }
                IEnumerable<Control> Descendants(Control parent) { foreach (Control child in parent.Controls) { yield return child; foreach (var nested in Descendants(child)) yield return nested; } }
                foreach (string text in new[] { "验机软件", "显卡", b.TotalDuration.ToString(@"mm\:ss") })
                {
                    var label = Descendants(main).OfType<Label>().First(c => c.Text == text);
                    var size = TextRenderer.MeasureText(label.Text, label.Font);
                    Check("main complete label fits: " + text, label.ClientSize.Width >= size.Width && label.ClientSize.Height >= size.Height);
                }
                Picture(main, "主界面验证.png");
                var initialSize = main.Size;
                foreach (var size in new[] { new Size(main.Width + 180, main.Height + 80), main.MinimumSize })
                {
                    main.Size = size; main.PerformLayout(); Application.DoEvents();
                    Check("resized metric cards keep complete values " + size, Enumerable.Range(0, 5).All(i => {
                        var label = Find<Label>(main, "LiteMetric" + i); var textSize = TextRenderer.MeasureText(label.Text, label.Font);
                        return label.Width >= textSize.Width && label.Height >= textSize.Height;
                    }));
                }
                main.Size = initialSize;
                foreach (string entry in new[] { "LiteCleaning", "LiteMachines" })
                {
                    bool opened = false; Exception dialogFailure = null;
                    using var close = new Timer { Interval = 100 };
                    close.Tick += (s, e) => {
                        var dialog = Application.OpenForms.OfType<ComparisonForm>().FirstOrDefault();
                        if (dialog == null) return;
                        close.Stop();
                        try { opened = true; Check(entry + " correct mode", Find<ComboBox>(dialog, "CompareMode").SelectedIndex == (entry == "LiteCleaning" ? 0 : 1)); }
                        catch (Exception ex) { dialogFailure = ex; }
                        finally { dialog.Close(); }
                    };
                    close.Start(); Find<Button>(main, entry).PerformClick();
                    if (dialogFailure != null) throw dialogFailure;
                    Check(entry + " opens comparison dialog", opened);
                }
                using var compare = new ComparisonForm(true, null, new[] { a, b }); compare.Show(main); compare.PerformLayout(); Application.DoEvents();
                var table = Find<DataGridView>(compare, "CompareTable"); var mode = Find<ComboBox>(compare, "CompareMode");
                Check("cleaning rows match engine", table.Rows.Count == Comparison.Compare(a, b, true).Rows.Count + 1);
                Check("power reference row present", table.Rows.Cast<DataGridViewRow>().Any(r => (string)r.Tag == "gpu-power"));
                Check("report save enabled for valid comparison", Find<Button>(compare, "CompareExport").Enabled);
                Check("comparison table within window", table.Bounds.Width > 600 && table.Height > 100);
                foreach (string id in new[] { "CompareImport", "CompareSwap", "CompareExport", "CompareExportHtml" }) { var button = Find<Button>(compare, id); var text = TextRenderer.MeasureText(button.Text, button.Font); Check(id + " text fits", button.Width >= text.Width && button.Height >= text.Height); }
                Check("JPG one-click entry and HTML both available", Find<Button>(compare, "CompareExport").Text == "保存对比图片" && Find<Button>(compare, "CompareExportHtml").Enabled);
                var hardware = Find<Label>(compare, "CompareHardware");
                var infoSize = TextRenderer.MeasureText(hardware.Text, hardware.Font, new Size(hardware.Width - 8, int.MaxValue), TextFormatFlags.WordBreak | TextFormatFlags.TextBoxControl);
                Check("both device headers fit", hardware.Height >= infoSize.Height + hardware.Padding.Vertical);
                Picture(compare, "清灰对比窗口.png");
                mode.SelectedIndex = 1; Application.DoEvents();
                Check("machine mode shows all five metrics", table.Rows.Count == 5);
                Check("machine mode shows real temperature", table.Rows.Cast<DataGridViewRow>().Any(r => (string)r.Tag == "gpu-temperature"));
                Check("all five comparison rows visible", table.GetRowDisplayRectangle(4, false).Bottom <= table.ClientSize.Height);
                Picture(compare, "机型对比窗口.png");
                var details = Find<CheckBox>(compare, "CompareDetails");
                details.Checked = true; Application.DoEvents();
                Check("expanded test parameters include tool and resolution", hardware.Text.Contains("FurMark") && hardware.Text.Contains(a.Gpu.Width.ToString()));
                Check("expanded parameters preserve all comparison values", table.Rows.Count == 5);
                Picture(compare, "对比参数展开.png");
                details.Checked = false; Application.DoEvents();
                Check("collapsed parameters keep device names", hardware.Text.Contains(a.CpuName) && hardware.Text.Contains(a.GpuName) && !hardware.Text.Contains("FurMark"));
                Find<Button>(compare, "CompareSwap").PerformClick();
                Check("machine mode accepts swapped records", table.Rows.Count == 5);
                mode.SelectedIndex = 0;
                Check("cleaning swapped time rejected and save disabled", table.Rows.Count == 0 && !Find<Button>(compare, "CompareExport").Enabled);
                Check("invalid comparison also disables HTML", !Find<Button>(compare, "CompareExportHtml").Enabled);
                Find<Button>(compare, "CompareSwap").PerformClick();
                Check("swap back restores valid cleaning comparison", Find<Button>(compare, "CompareExport").Enabled);
                compare.Close(); main.Close();
            }
            catch (Exception ex) { ready.Stop(); failure = ex.ToString(); foreach (Form form in Application.OpenForms.Cast<Form>().ToArray()) form.Close(); }
        };
        main.Shown += (_, _) => ready.Start(); Application.Run(main);
        File.WriteAllText(output, new JavaScriptSerializer().Serialize(new { success = failure == null, passed = checks.Count, checks, error = failure, loadStarted = false }));
        return failure == null ? 0 : 1;
    }
}
