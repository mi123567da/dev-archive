using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;
using TubaWinUi3.Services;

namespace InspectionLite;

internal sealed class ComparisonForm : Form
{
    private readonly ComboBox _mode = new ComboBox(), _before = new ComboBox(), _after = new ComboBox();
    private readonly Label _first = new Label(), _second = new Label(), _notice = new Label(), _hardware = new Label(), _hardwareAfter = new Label();
    private readonly Button _import = new Button(), _export = new Button(), _html = new Button(), _swap = new Button();
    private readonly CheckBox _details = new CheckBox();
    private readonly DataGridView _table = new DataGridView();
    private readonly ToolTip _tips = new ToolTip();
    private List<LiteRecord> _records;
    private bool _ready, _fitting;
    private TableLayoutPanel _layout;
    private bool Cleaning => _mode.SelectedIndex == 0;
    private LiteRecord Before => (_before.SelectedItem as RecordChoice)?.Record;
    private LiteRecord After => (_after.SelectedItem as RecordChoice)?.Record;
    private sealed class RecordChoice
    {
        internal LiteRecord Record;
        public override string ToString() => Record.TestTime.ToString("yyyy-MM-dd HH:mm:ss") + " · " + Record.CpuName + " · " + Record.GpuName + " · " + Record.RecordId;
    }
    internal ComparisonForm(bool cleaning, LiteRecord current = null, IEnumerable<LiteRecord> supplied = null, List<string> warnings = null)
    {
        Text = "验机数据对比"; Name = "LiteComparisonWindow";
        Font = new Font("Microsoft YaHei UI", 10); BackColor = Color.FromArgb(239, 245, 249);
        ForeColor = Color.FromArgb(20, 43, 62);
        AutoScaleDimensions = new SizeF(96, 96); AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(1100, 730); MinimumSize = new Size(850, 680); StartPosition = FormStartPosition.CenterParent;
        var root = new TableLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(22), ColumnCount = 1, RowCount = 7 };
        _layout = root;
        foreach (float height in new[] { 60f, 50f, 50f, 180f, 68f }) root.RowStyles.Add(new RowStyle(SizeType.Absolute, height));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100)); root.RowStyles.Add(new RowStyle(SizeType.Absolute, 54)); Controls.Add(root);
        var top = new FlowLayoutPanel { Dock = DockStyle.Fill, WrapContents = false };
        _mode.Name = "CompareMode"; _mode.AccessibleName = "对比方式"; _mode.DropDownStyle = ComboBoxStyle.DropDownList; _mode.Width = 220;
        _mode.Items.AddRange(new object[] { "清灰前后对比", "不同机型对比" }); _mode.SelectedIndex = cleaning ? 0 : 1;
        SetupButton(_import, "导入记录…", "CompareImport", 130); SetupButton(_swap, "交换记录", "CompareSwap", 120);
        _details.Text = "展开测试参数"; _details.Name = "CompareDetails"; _details.AccessibleName = "展开测试参数";
        _details.AutoSize = true; _details.Margin = new Padding(18, 7, 0, 0);
        top.Controls.AddRange(new Control[] { _mode, _import, _swap, _details }); root.Controls.Add(top, 0, 0);
        AddPicker(root, _first, _before, 1, "CompareBefore"); AddPicker(root, _second, _after, 2, "CompareAfter");
        var deviceInfo = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2 };
        deviceInfo.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50)); deviceInfo.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50));
        _hardware.Name = "CompareHardware"; _hardwareAfter.Name = "CompareHardwareAfter";
        foreach (var label in new[] { _hardware, _hardwareAfter }) { label.Dock = DockStyle.Fill; label.AutoEllipsis = false; label.Padding = new Padding(2, 8, 6, 0); }
        deviceInfo.Controls.Add(_hardware, 0, 0); deviceInfo.Controls.Add(_hardwareAfter, 1, 0); root.Controls.Add(deviceInfo, 0, 3);
        _notice.Name = "CompareNotice"; _notice.Dock = DockStyle.Fill; _notice.TextAlign = ContentAlignment.MiddleLeft; _notice.ForeColor = Color.FromArgb(69, 96, 78);
        root.Controls.Add(_notice, 0, 4);
        _table.Name = "CompareTable"; _table.AccessibleName = "验机结果对比"; _table.Dock = DockStyle.Fill; _table.ReadOnly = true;
        _table.AllowUserToAddRows = _table.AllowUserToDeleteRows = _table.AllowUserToResizeRows = false;
        _table.RowHeadersVisible = false; _table.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;
        _table.AutoSizeRowsMode = DataGridViewAutoSizeRowsMode.AllCells; _table.BackgroundColor = Color.White;
        _table.BorderStyle = BorderStyle.None; _table.CellBorderStyle = DataGridViewCellBorderStyle.SingleHorizontal;
        _table.GridColor = Color.FromArgb(218, 228, 238); _table.EnableHeadersVisualStyles = false;
        _table.ColumnHeadersDefaultCellStyle.BackColor = Color.FromArgb(29, 54, 80);
        _table.ColumnHeadersDefaultCellStyle.ForeColor = Color.White;
        _table.ColumnHeadersDefaultCellStyle.Font = new Font(Font.FontFamily, 11, FontStyle.Bold);
        _table.ColumnHeadersDefaultCellStyle.Padding = new Padding(8); _table.ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.AutoSize;
        _table.DefaultCellStyle.Font = new Font(Font.FontFamily, 14, FontStyle.Bold);
        _table.DefaultCellStyle.ForeColor = ForeColor;
        _table.DefaultCellStyle.Padding = new Padding(8, 5, 8, 5); _table.DefaultCellStyle.WrapMode = DataGridViewTriState.True;
        _table.AlternatingRowsDefaultCellStyle.BackColor = Color.FromArgb(243, 248, 252);
        _table.DefaultCellStyle.SelectionBackColor = Color.FromArgb(224, 239, 252); _table.DefaultCellStyle.SelectionForeColor = ForeColor;
        foreach (string column in new[] { "项目", "前", "后", "实测变化" }) _table.Columns.Add(column, column);
        _table.Columns[0].FillWeight = 115; _table.Columns[3].FillWeight = 145;
        foreach (DataGridViewColumn col in _table.Columns) col.SortMode = DataGridViewColumnSortMode.NotSortable;
        root.Controls.Add(_table, 0, 5);
        var bottom = new FlowLayoutPanel { Dock = DockStyle.Fill, FlowDirection = FlowDirection.RightToLeft, Padding = new Padding(0, 12, 0, 0) };
        SetupButton(_export, "保存对比图片", "CompareExport", 175); SetupButton(_html, "另存网页…", "CompareExportHtml", 135);
        bottom.Controls.AddRange(new Control[] { _export, _html }); root.Controls.Add(bottom, 0, 6);
        warnings = warnings ?? new List<string>();
        _records = supplied != null ? RecordStore.Distinct(supplied) : RecordStore.Available(current, warnings);
        RefreshChoices(null, null);
        if (warnings.Count > 0) _tips.SetToolTip(_import, "部分记录未导入：\n" + string.Join("\n", warnings.Take(12)));
        _ready = true; Render();
        Shown += (_, _) => FitLayout(); Resize += (_, _) => FitLayout();
        _mode.SelectedIndexChanged += (_, _) => Render(); _before.SelectedIndexChanged += (_, _) => Render(); _after.SelectedIndexChanged += (_, _) => Render();
        _details.CheckedChanged += (_, _) => Render();
        _swap.Click += (_, _) => { int a = _before.SelectedIndex; _ready = false; _before.SelectedIndex = _after.SelectedIndex; _after.SelectedIndex = a; _ready = true; Render(); };
        _import.Click += async (_, _) => await Import(); _export.Click += (_, _) => SaveJpeg(); _html.Click += (_, _) => Export();
    }
    internal void SelectMode(bool cleaning) => _mode.SelectedIndex = cleaning ? 0 : 1;

    private static void SetupButton(Button button, string label, string name, int width)
    {
        button.Text = label; button.Name = name; button.AccessibleName = label; button.Size = new Size(width, 36);
        button.AutoSize = true; button.AutoSizeMode = AutoSizeMode.GrowAndShrink; button.Padding = new Padding(10, 5, 10, 5);
        button.FlatStyle = FlatStyle.Flat; button.BackColor = Color.White; button.ForeColor = Color.FromArgb(40, 91, 58); button.Margin = new Padding(8, 0, 0, 0);
    }
    private void AddPicker(TableLayoutPanel root, Label label, ComboBox box, int row, string name)
    {
        var panel = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2 };
        panel.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize)); panel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        label.AutoSize = true; label.Anchor = AnchorStyles.Left; label.Margin = new Padding(0, 0, 14, 0); label.TextAlign = ContentAlignment.TopLeft; label.Padding = new Padding(0, 5, 0, 0);
        box.Name = name; box.AccessibleName = row == 1 ? "第一份记录" : "第二份记录"; box.DropDownStyle = ComboBoxStyle.DropDownList;
        box.Dock = DockStyle.Fill; box.DropDownWidth = 1400; box.MaxDropDownItems = 14;
        panel.Controls.Add(label, 0, 0); panel.Controls.Add(box, 1, 0); root.Controls.Add(panel, 0, row);
    }
    private void RefreshChoices(string beforeId, string afterId)
    {
        _ready = false; _before.Items.Clear(); _after.Items.Clear();
        foreach (var record in _records) { _before.Items.Add(new RecordChoice { Record = record }); _after.Items.Add(new RecordChoice { Record = record }); }
        if (_records.Count > 0)
        {
            int a = _records.FindIndex(r => r.RecordId == beforeId), b = _records.FindIndex(r => r.RecordId == afterId);
            _before.SelectedIndex = a >= 0 ? a : Math.Max(0, _records.Count - 2); _after.SelectedIndex = b >= 0 ? b : _records.Count - 1;
        }
    }
    private void Render()
    {
        if (!_ready) return;
        _first.Text = Cleaning ? "清灰前" : "记录 A"; _second.Text = Cleaning ? "清灰后" : "记录 B";
        _table.Columns[1].HeaderText = _first.Text; _table.Columns[2].HeaderText = _second.Text;
        _table.Rows.Clear(); _export.Enabled = _html.Enabled = false; _hardware.Text = _hardwareAfter.Text = "";
        if (Before == null || After == null) { _notice.Text = "请导入两次完整的验机记录。可选择“数据”文件夹或某一次记录文件夹。"; return; }
        string Info(LiteRecord r) => r.CpuName + " / " + r.GpuName + "\n" + r.TestTime.ToString("yyyy-MM-dd HH:mm:ss") + " · " + r.Gpu.Width + " × " + r.Gpu.Height + " · " + r.Gpu.Demo + " · " + r.Gpu.RequestedSeconds + " 秒 · CPU-Z " + r.Cpu.ToolVersion + " / FurMark " + r.Gpu.ToolVersion;
        _hardware.Text = _details.Checked ? Info(Before) : Before.CpuName + "\n" + Before.GpuName;
        _hardwareAfter.Text = _details.Checked ? Info(After) : After.CpuName + "\n" + After.GpuName;
        FitLayout();
        _tips.SetToolTip(_hardware, Info(Before) + "\n" + Before.RecordDirectory); _tips.SetToolTip(_hardwareAfter, Info(After) + "\n" + After.RecordDirectory);
        var result = Comparison.Compare(Before, After, Cleaning); _notice.Text = result.Message;
        if (!result.Allowed) return;
        foreach (var r in result.Rows) AddRow(r);
        if (result.Rows.Count == 0) _notice.Text = "这两次记录暂无可列出的变化。功耗仅供参考。";
        AddRow(result.Power); _export.Enabled = _html.Enabled = true; FitLayout();
    }
    private void FitLayout()
    {
        if (_fitting || _layout == null || _hardware.Width < 50) return;
        _fitting = true;
        try
        {
        int topHeight = Math.Max(_mode.PreferredSize.Height, Math.Max(_import.PreferredSize.Height, _swap.PreferredSize.Height)) + 14;
        _layout.RowStyles[0].Height = topHeight;
        int info = new[] { _hardware, _hardwareAfter }.Max(label => TextRenderer.MeasureText(label.Text, label.Font, new Size(Math.Max(100, label.ClientSize.Width - label.Padding.Horizontal), int.MaxValue), TextFormatFlags.WordBreak | TextFormatFlags.TextBoxControl).Height + label.Padding.Vertical + 14);
        _layout.RowStyles[3].Height = Math.Max(info, Font.Height * 3 + 22);
        _layout.RowStyles[6].Height = _export.PreferredSize.Height + 28;
        int tableHeight = _table.ColumnHeadersHeight + _table.Rows.Cast<DataGridViewRow>().Sum(row => row.Height) + 22;
        int minHeight = (int)_layout.RowStyles[0].Height + 100 + (int)_layout.RowStyles[3].Height + 68 + (int)_layout.RowStyles[6].Height + _layout.Padding.Vertical + Math.Max(230, tableHeight) + Height - ClientSize.Height;
        minHeight = Math.Min(minHeight, Screen.FromControl(this).WorkingArea.Height - 24);
        if (MinimumSize.Height != minHeight) MinimumSize = new Size(MinimumSize.Width, minHeight);
        }
        finally { _fitting = false; }
    }
    private void AddRow(Difference row)
    {
        int index = _table.Rows.Add(row.Label, InspectionMeasurements.Metric(row.Before, row.Unit), InspectionMeasurements.Metric(row.After, row.Unit), row.Change.Replace("（", "\n（"));
        _table.Rows[index].Tag = row.Key;
        if (row.Improved == true) _table.Rows[index].Cells[3].Style.ForeColor = Color.FromArgb(13, 116, 68);
        else if (row.Improved == false && row.Delta != 0) _table.Rows[index].Cells[3].Style.ForeColor = Color.FromArgb(162, 54, 51);
    }
    private async Task Import()
    {
        using var picker = new FolderBrowserDialog { Description = "选择“数据”文件夹或包含 result.json 的单次记录文件夹", SelectedPath = Engine.DefaultDestination() };
        if (picker.ShowDialog(this) != DialogResult.OK) return;
        _import.Enabled = _export.Enabled = _html.Enabled = _swap.Enabled = _mode.Enabled = _before.Enabled = _after.Enabled = false;
        try
        {
            var warnings = new List<string>(); var imported = await Task.Run(() => RecordStore.ReadFolder(picker.SelectedPath, warnings));
            string a = Before?.RecordId, b = After?.RecordId;
            _records = RecordStore.Distinct(_records.Concat(imported)); RefreshChoices(a, b); _ready = true; Render();
            string message = "已读取 " + imported.Count + " 份完整记录，合并后共 " + _records.Count + " 份。";
            if (warnings.Count > 0) message += "\n另有 " + warnings.Count + " 份记录未采用：\n" + string.Join("\n", warnings.Take(8));
            MessageBox.Show(this, message, "导入记录", MessageBoxButtons.OK, imported.Count > 0 ? MessageBoxIcon.Information : MessageBoxIcon.Warning);
        }
        catch (Exception ex) { MessageBox.Show(this, ex.Message, "导入失败", MessageBoxButtons.OK, MessageBoxIcon.Warning); }
        finally { _import.Enabled = _swap.Enabled = _mode.Enabled = _before.Enabled = _after.Enabled = true; Render(); }
    }
    private void SaveJpeg()
    {
        try
        {
            string folder = Engine.EnsureDefaultDestination();
            string file = Path.Combine(folder, (Cleaning ? "清灰前后对比" : "不同机型对比") + "-" + DateTime.Now.ToString("yyyyMMdd_HHmmss_fff") + ".jpg");
            ComparisonImage.SaveJpeg(file, Before, After, Cleaning);
            _notice.Text = "对比图片已保存到 U 盘：" + Path.GetFileName(file); _tips.SetToolTip(_notice, file);
        }
        catch (Exception ex) { MessageBox.Show(this, ex.Message, "图片保存失败", MessageBoxButtons.OK, MessageBoxIcon.Warning); }
    }
    private void Export()
    {
        try
        {
            string folder = Engine.EnsureDefaultDestination();
            string filename = (Cleaning ? "清灰前后对比" : "不同机型对比") + "-" + DateTime.Now.ToString("yyyyMMdd_HHmmss") + ".html";
            using var picker = new SaveFileDialog {
                Title = "保存对比报告", Filter = "网页报告 (*.html)|*.html", FileName = filename,
                InitialDirectory = folder, AddExtension = true, DefaultExt = "html", RestoreDirectory = true
            };
            if (picker.ShowDialog(this) != DialogResult.OK) return;
            Comparison.Export(picker.FileName, Before, After, Cleaning);
            _notice.Text = "对比报告已保存：" + picker.FileName;
            _tips.SetToolTip(_notice, picker.FileName);
        }
        catch (Exception ex) { MessageBox.Show(this, ex.Message, "报告保存失败", MessageBoxButtons.OK, MessageBoxIcon.Warning); }
    }
}
