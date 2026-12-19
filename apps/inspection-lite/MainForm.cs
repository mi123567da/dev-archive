using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using TubaWinUi3.Services;

namespace InspectionLite;

internal sealed class Card : Panel
{
    private readonly Color _accent;
    internal Card(Color accent)
    {
        _accent = accent;
        DoubleBuffered = true;
        Padding = new Padding(16, 14, 16, 12);
        BackColor = Color.White;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        using var border = new Pen(Color.FromArgb(211, 224, 233));
        using var accent = new SolidBrush(_accent);
        e.Graphics.DrawRectangle(border, 0, 0, Math.Max(0, Width - 1), Math.Max(0, Height - 1));
        e.Graphics.FillRectangle(accent, 0, 0, Width, 3);
    }
}
internal sealed class MainForm : Form
{
    private readonly Label[] _values = new Label[5];
    private readonly Label _status = new Label(), _note = new Label(), _elapsed = new Label();
    private readonly ComboBox _gpu = new ComboBox();
    private readonly Button _start = new Button(), _stop = new Button(), _save = new Button(), _open = new Button(), _cleaning = new Button(), _machines = new Button();
    private readonly ProgressBar _bar = new ProgressBar();
    private readonly System.Windows.Forms.Timer _timer = new System.Windows.Forms.Timer();
    private readonly Stopwatch _clock = new Stopwatch();
    private readonly ToolTip _tips = new ToolTip();
    private readonly TableLayoutPanel _cards;
    private readonly TableLayoutPanel _layout, _choose, _statusLayout;
    private readonly FlowLayoutPanel _comparisons, _buttons;
    private readonly Label _title, _gpuLabel;
    private readonly LiteRecord _initialRecord;
    private CancellationTokenSource _cts;
    private LiteRecord _result;
    private string _saved = "";
    private bool _running, _closeAfterStop, _fitting, _openingComparison, _saving;
    private ComparisonForm _comparison;
    private readonly ToolTip _toolStatus = new ToolTip();
    private readonly bool _autoRun;
    private readonly string _diagnostic;

    internal MainForm(bool autoRun, string diagnostic, LiteRecord initialRecord = null)
    {
        _autoRun = autoRun; _diagnostic = diagnostic; _initialRecord = initialRecord;
        Text = "精简验机"; Name = "InspectionLiteWindow";
        Font = new Font("Microsoft YaHei UI", 10); BackColor = Color.FromArgb(239, 245, 249);
        ForeColor = Color.FromArgb(20, 43, 62);
        AutoScaleDimensions = new SizeF(96, 96); AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(1120, 690); MinimumSize = new Size(900, 620); StartPosition = FormStartPosition.CenterScreen;
        var root = new TableLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(26), ColumnCount = 1, RowCount = 6 };
        _layout = root;
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 64));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 48));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 90));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 58));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 52));
        Controls.Add(root);
        var title = new Label { Text = "精简验机", Font = new Font(Font.FontFamily, 27, FontStyle.Bold), Dock = DockStyle.Fill };
        _title = title;
        var titleBar = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2 };
        titleBar.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100)); titleBar.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        titleBar.Controls.Add(title, 0, 0);
        var comparisons = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, FlowDirection = FlowDirection.RightToLeft, Padding = new Padding(0, 10, 0, 0), WrapContents = false };
        _comparisons = comparisons;
        InitButton(_cleaning, "清灰前后对比", "LiteCleaning", false); InitButton(_machines, "不同机型对比", "LiteMachines", false);
        comparisons.Controls.AddRange(new Control[] { _machines, _cleaning }); titleBar.Controls.Add(comparisons, 1, 0); root.Controls.Add(titleBar, 0, 0);
        _cleaning.Click += async (_, _) => await OpenComparison(true);
        _machines.Click += async (_, _) => await OpenComparison(false);
        var choose = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2 };
        _choose = choose;
        choose.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 62)); choose.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        _gpuLabel = new Label { Text = "显卡", Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft };
        choose.Controls.Add(_gpuLabel, 0, 0);
        _gpu.Name = "LiteGpuChoice"; _gpu.AccessibleName = "测试显卡"; _gpu.DropDownStyle = ComboBoxStyle.DropDownList; _gpu.Dock = DockStyle.Fill;
        choose.Controls.Add(_gpu, 1, 0); root.Controls.Add(choose, 0, 1);
        var status = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 2 };
        _statusLayout = status;
        status.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100)); status.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 110));
        status.RowStyles.Add(new RowStyle(SizeType.Percent, 100)); status.RowStyles.Add(new RowStyle(SizeType.Absolute, 18));
        _status.Text = "正在识别显卡…"; _status.Name = "LiteStatus"; _status.Dock = DockStyle.Fill; _status.Font = new Font(Font.FontFamily, 20, FontStyle.Bold); _status.TextAlign = ContentAlignment.MiddleLeft;
        _elapsed.Text = "00:00"; _elapsed.Dock = DockStyle.Fill; _elapsed.TextAlign = ContentAlignment.MiddleRight; _elapsed.Font = new Font("Consolas", 14);
        _bar.Name = "LiteProgress"; _bar.Dock = DockStyle.Fill; _bar.Style = ProgressBarStyle.Continuous; _bar.Maximum = 100;
        status.Controls.Add(_status, 0, 0); status.Controls.Add(_elapsed, 1, 0); status.Controls.Add(_bar, 0, 1); status.SetColumnSpan(_bar, 2);
        root.Controls.Add(status, 0, 2);
        var cards = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 6, RowCount = 2, Margin = new Padding(0, 12, 0, 4) };
        _cards = cards;
        for (int i = 0; i < 6; i++) cards.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f / 6));
        cards.RowStyles.Add(new RowStyle(SizeType.Percent, 50)); cards.RowStyles.Add(new RowStyle(SizeType.Percent, 50));
        string[] labels = { "CPU-Z 单核均分", "CPU-Z 多核均分", "GPU 平均帧率", "GPU 平均温度", "GPU 平均功耗" };
        for (int i = 0; i < 5; i++)
        {
            var accent = i < 2 ? Color.FromArgb(35, 103, 197) : Color.FromArgb(9, 125, 118);
            var card = new Card(accent) { Dock = DockStyle.Fill, Margin = new Padding(5) };
            var value = new Label { Text = "未测量", Name = "LiteMetric" + i, Dock = DockStyle.Fill, Font = new Font(Font.FontFamily, 28, FontStyle.Bold), ForeColor = Color.FromArgb(18, 42, 65), TextAlign = ContentAlignment.MiddleLeft };
            var caption = new Label { Text = labels[i], Dock = DockStyle.Top, AutoSize = true, Padding = new Padding(0, 0, 0, 6), ForeColor = accent };
            card.Controls.Add(value); card.Controls.Add(caption); _values[i] = value;
            cards.Controls.Add(card, i < 2 ? i * 3 : (i - 2) * 2, i < 2 ? 0 : 1); cards.SetColumnSpan(card, i < 2 ? 3 : 2);
        }
        root.Controls.Add(cards, 0, 3);
        var buttons = new FlowLayoutPanel { Dock = DockStyle.Fill, FlowDirection = FlowDirection.LeftToRight, Padding = new Padding(0, 10, 0, 0) };
        _buttons = buttons;
        InitButton(_start, "开始验机", "LiteStart", true); InitButton(_stop, "停止", "LiteStop", false);
        InitButton(_save, "保存数据…", "LiteSave", false); InitButton(_open, "打开数据", "LiteOpen", false);
        buttons.Controls.AddRange(new Control[] { _start, _stop, _save, _open }); root.Controls.Add(buttons, 0, 4);
        _start.Enabled = _stop.Enabled = _save.Enabled = _open.Enabled = false;
        _note.Text = "CPU-Z 三轮平均，随后 GPU 正式 60 秒。只记录真实结果，缺失项显示未获取。";
        _note.Dock = DockStyle.Fill; _note.ForeColor = Color.FromArgb(84, 103, 128); _note.AutoEllipsis = true; _note.TextAlign = ContentAlignment.MiddleLeft;
        root.Controls.Add(_note, 0, 5);
        _start.Click += async (_, _) => await StartRun();
        _stop.Click += (_, _) => { if (_cts != null) _cts.Cancel(); _stop.Enabled = false; _status.Text = "正在停止…"; };
        _save.Click += async (_, _) => await SaveAgain();
        _open.Click += (_, _) =>
        {
            string saved = _saved;
            try { if (Directory.Exists(saved)) Process.Start("explorer.exe", "\"" + saved + "\""); }
            catch (Exception ex) { _note.Text = "打开数据失败：" + ex.Message; }
        };
        _timer.Interval = 500; _timer.Tick += (_, _) => _elapsed.Text = _clock.Elapsed.ToString(@"mm\:ss");
        Shown += async (_, _) => await Initialize();
        if (!_autoRun && _initialRecord == null && string.IsNullOrEmpty(_diagnostic))
        {
            Shown += async (_, _) =>
            {
                string status = await Task.Run(CompanionTools.Open);
                if (!IsDisposed) _toolStatus.SetToolTip(_title, status);
            };
        }
        FormClosing += (_, e) => { if (_running) { e.Cancel = true; _closeAfterStop = true; _cts.Cancel(); } };
        Shown += (_, _) => FitCards();
        Resize += (_, _) => FitCards();
    }
    private void FitCards()
    {
        if (_fitting || _cards == null || _buttons == null) return;
        _fitting = true;
        try
        {
        foreach (var button in new[] { _start, _stop, _save, _open, _cleaning, _machines })
        {
            var text = TextRenderer.MeasureText(button.Text, button.Font);
            button.MinimumSize = new Size(text.Width + button.Padding.Horizontal + 14, text.Height + button.Padding.Vertical + 10);
        }
        int comparisonsWidth = _cleaning.PreferredSize.Width + _machines.PreferredSize.Width + _cleaning.Margin.Horizontal + _machines.Margin.Horizontal + 12;
        _comparisons.MinimumSize = new Size(comparisonsWidth, 0);
        var titleSize = TextRenderer.MeasureText(_title.Text, _title.Font);
        int titleHeight = Math.Max(titleSize.Height + 10, Math.Max(_cleaning.PreferredSize.Height, _machines.PreferredSize.Height) + _comparisons.Padding.Vertical + 8);
        _layout.RowStyles[0].Height = titleHeight;
        var gpuLabelSize = TextRenderer.MeasureText(_gpuLabel.Text, _gpuLabel.Font);
        _choose.ColumnStyles[0].Width = gpuLabelSize.Width + _gpuLabel.Margin.Horizontal + 12;
        _layout.RowStyles[1].Height = Math.Max(gpuLabelSize.Height, _gpu.PreferredSize.Height) + 16;
        var elapsedSize = TextRenderer.MeasureText("00:00", _elapsed.Font);
        _statusLayout.ColumnStyles[1].Width = elapsedSize.Width + _elapsed.Margin.Horizontal + 16;
        int barHeight = Math.Max(16, Font.Height / 2);
        _statusLayout.RowStyles[1].Height = barHeight;
        _layout.RowStyles[2].Height = Math.Max(TextRenderer.MeasureText(_status.Text, _status.Font).Height, elapsedSize.Height) + barHeight + 18;
        _layout.RowStyles[4].Height = new[] { _start, _stop, _save, _open }.Max(b => b.PreferredSize.Height) + _buttons.Padding.Vertical + 12;
        _layout.RowStyles[5].Height = Math.Max(52, Font.Height * 2 + 12);
        // Reserve the actual font's preferred size, including the complete number AND unit.
        int cpuWidth = 0, gpuWidth = 0, cardHeight = 0;
        for (int i = 0; i < _values.Length; i++)
        {
            var value = _values[i];
            string sample = i == 0 || i == 1 ? "00000.0 分" : i == 2 ? "000.0 FPS" : i == 3 ? "000.0 ℃" : "000.0 W";
            var actual = TextRenderer.MeasureText(value.Text, value.Font, new Size(int.MaxValue, int.MaxValue), TextFormatFlags.SingleLine);
            var reserve = TextRenderer.MeasureText(sample, value.Font, new Size(int.MaxValue, int.MaxValue), TextFormatFlags.SingleLine);
            int width = Math.Max(actual.Width, reserve.Width) + value.Parent.Padding.Horizontal + 22;
            if (i < 2) cpuWidth = Math.Max(cpuWidth, width); else gpuWidth = Math.Max(gpuWidth, width);
            cardHeight = Math.Max(cardHeight, actual.Height + Font.Height + value.Parent.Padding.Vertical + 28);
        }
        int requiredClientWidth = Math.Max(cpuWidth * 2, gpuWidth * 3) + 64;
        requiredClientWidth = Math.Max(requiredClientWidth, titleSize.Width + comparisonsWidth + _layout.Padding.Horizontal + 30);
        requiredClientWidth = Math.Max(requiredClientWidth, new[] { _start, _stop, _save, _open }.Sum(b => b.PreferredSize.Width + b.Margin.Horizontal) + _layout.Padding.Horizontal + 20);
        int requiredClientHeight = cardHeight * 2 + (int)(_layout.RowStyles[0].Height + _layout.RowStyles[1].Height + _layout.RowStyles[2].Height + _layout.RowStyles[4].Height + _layout.RowStyles[5].Height) + _layout.Padding.Vertical + 36;
        var frame = new Size(Width - ClientSize.Width, Height - ClientSize.Height);
        MinimumSize = new Size(requiredClientWidth + frame.Width, requiredClientHeight + frame.Height);
        _cards.MinimumSize = new Size(0, cardHeight * 2 + 16);
        if (ClientSize.Width < requiredClientWidth || ClientSize.Height < requiredClientHeight)
            ClientSize = new Size(Math.Max(ClientSize.Width, requiredClientWidth), Math.Max(ClientSize.Height, requiredClientHeight));
        }
        finally { _fitting = false; }
    }
    private void InitButton(Button button, string text, string name, bool primary)
    {
        button.Text = text; button.Name = name; button.AccessibleName = text; button.Size = new Size(140, 38);
        button.AutoSize = true; button.AutoSizeMode = AutoSizeMode.GrowAndShrink; button.Padding = new Padding(10, 5, 10, 5);
        button.FlatStyle = FlatStyle.Flat; button.FlatAppearance.BorderSize = primary ? 0 : 1;
        button.BackColor = primary ? Color.FromArgb(20, 104, 220) : Color.White;
        button.ForeColor = primary ? Color.White : Color.FromArgb(32, 49, 70);
        button.Margin = new Padding(0, 0, 10, 0);
    }
    private async Task Initialize()
    {
        try
        {
            var choices = await Task.Run(() => Engine.DetectGpus());
            _gpu.Items.AddRange(choices.ToArray());
            _gpu.SelectedItem = choices.OrderBy(g => Engine.GpuPriority(g.Name)).First();
            _gpu.Enabled = choices.Count > 1;
            _status.Text = "准备就绪"; _start.Enabled = true;
            if (_initialRecord != null) { ShowRecord(_initialRecord, "已载入真实测试记录"); return; }
            if (_autoRun) await StartRun();
        }
        catch (Exception ex) { _status.Text = "无法开始"; _note.Text = ex.Message; Diagnostic(false, ex.Message); }
    }
    private async Task OpenComparison(bool cleaning)
    {
        if (_openingComparison) return;
        if (_comparison != null && !_comparison.IsDisposed)
        {
            _comparison.SelectMode(cleaning);
            _comparison.Activate();
            return;
        }
        _openingComparison = true;
        var previous = _result;
        var warnings = new System.Collections.Generic.List<string>();
        try
        {
            var records = await Task.Run(() => RecordStore.Available(previous, warnings));
            if (IsDisposed) return;
            _comparison = new ComparisonForm(cleaning, null, records, warnings);
            _comparison.Show(this);
        }
        catch (Exception ex) { if (!IsDisposed) _note.Text = "无法读取历史记录：" + ex.Message; }
        finally { _openingComparison = false; }
    }

    private async Task StartRun()
    {
        if (_running || _saving || !(_gpu.SelectedItem is GpuChoice selected)) return;
        _running = true;
        var run = new CancellationTokenSource();
        _cts = run;
        _start.Enabled = _gpu.Enabled = _save.Enabled = false; _stop.Enabled = true;
        foreach (var value in _values) value.Text = "等待中";
        _clock.Restart(); _timer.Start(); _bar.Style = ProgressBarStyle.Marquee; _bar.MarqueeAnimationSpeed = 35;
        var progress = new Progress<string>(message =>
        {
            if (IsDisposed || !ReferenceEquals(_cts, run) || run.IsCancellationRequested) return;
            _status.Text = message;
            bool cpu = message.StartsWith("CPU-Z", StringComparison.Ordinal);
            _values[0].Text = _values[1].Text = cpu ? "测试中" : "已完成";
            _values[2].Text = _values[3].Text = _values[4].Text = cpu ? "等待中" : "测试中";
        });
        bool completed = false;
        try
        {
            var record = await Task.Run(() => Engine.Run(selected, progress, run.Token));
            _stop.Enabled = false;
            _status.Text = "正在保存测试结果…";
            string saved = record.RecordDirectory;
            string saveWarning = "";
            try { saved = await Task.Run(() => Engine.CopyArchive(record, Engine.EnsureDefaultDestination())); }
            catch (Exception ex) { saveWarning = "数据已保留在本机，另存失败：" + ex.Message; }
            _saved = saved;
            completed = true;
            ShowRecord(record, "验机完成");
            _note.Text = string.IsNullOrEmpty(saveWarning) ? "已保存到 U 盘的验机数据。" : "U 盘保存未完成，原始记录仍在本机。接回 U 盘后可重试。";
            _tips.SetToolTip(_note, _saved + "\n" + saveWarning + _result.Gpu.TelemetryWarning);
            _save.Enabled = _open.Enabled = true; Diagnostic(true, "");
        }
        catch (OperationCanceledException) { _status.Text = "已停止"; _note.Text = "未完成的测试不生成五项结果。"; foreach (var v in _values) v.Text = "未完成"; Diagnostic(false, "cancelled"); }
        catch (Exception ex) { _status.Text = "验机未完成"; _note.Text = ex.Message; foreach (var v in _values) v.Text = "未完成"; Diagnostic(false, ex.Message); }
        finally
        {
            _running = false; _stop.Enabled = false; _start.Enabled = true;
            _gpu.Enabled = _gpu.Items.Count > 1;
            _save.Enabled = _result != null; _open.Enabled = Directory.Exists(_saved);
            _timer.Stop(); _clock.Stop(); _bar.Style = ProgressBarStyle.Continuous; _bar.Value = completed ? 100 : 0;
            _cts = null;
            run.Dispose();
            if (_closeAfterStop) Close();
        }
    }
    private void ShowRecord(LiteRecord record, string status)
    {
        _result = record; if (string.IsNullOrEmpty(_saved)) _saved = record.RecordDirectory;
        _values[0].Text = InspectionMeasurements.Metric(record.Cpu.SingleCoreIterations, "分");
        _values[1].Text = InspectionMeasurements.Metric(record.Cpu.MultiCoreIterations, "分");
        _values[2].Text = InspectionMeasurements.Metric(record.Gpu.AvgFps, "FPS");
        _values[3].Text = InspectionMeasurements.Metric(record.Gpu.AverageTemperatureC, "℃");
        _values[4].Text = InspectionMeasurements.Metric(record.Gpu.AveragePowerW, "W");
        _status.Text = status; _note.Text = "数据已保留。点击“打开数据”查看报告。";
        _tips.SetToolTip(_note, _saved); _save.Enabled = _open.Enabled = true;
        _elapsed.Text = record.TotalDuration.ToString(@"mm\:ss");
        FitCards();
    }
    private async Task SaveAgain()
    {
        if (_result == null || _running || _saving) return;
        var record = _result;
        string defaultDestination;
        try { defaultDestination = Engine.EnsureDefaultDestination(); }
        catch (IOException ex) { _note.Text = ex.Message; return; }
        catch (UnauthorizedAccessException ex) { _note.Text = "无法写入 U 盘：" + ex.Message; return; }
        using var picker = new FolderBrowserDialog { Description = "默认保存到 U 盘的验机数据", SelectedPath = defaultDestination };
        if (picker.ShowDialog(this) != DialogResult.OK) return;
        string selectedPath = picker.SelectedPath;
        if (Directory.Exists(_saved) && string.Equals(Path.GetDirectoryName(_saved), selectedPath.TrimEnd(Path.DirectorySeparatorChar), StringComparison.OrdinalIgnoreCase))
        {
            _note.Text = "已保存：" + _saved;
            return;
        }
        _saving = true; _save.Enabled = _start.Enabled = false;
        try
        {
            string saved = await Task.Run(() => Engine.CopyArchive(record, selectedPath));
            if (IsDisposed) return;
            _saved = saved;
            _note.Text = "数据已保存。点击“打开数据”查看报告。";
            _tips.SetToolTip(_note, _saved);
        }
        catch (Exception ex) { if (!IsDisposed) MessageBox.Show(this, ex.Message, "保存失败", MessageBoxButtons.OK, MessageBoxIcon.Warning); }
        finally { _saving = false; if (!IsDisposed) _save.Enabled = _start.Enabled = true; }
    }
    private void Diagnostic(bool success, string error)
    {
        if (string.IsNullOrEmpty(_diagnostic)) return;
        var data = new System.Collections.Generic.Dictionary<string, object> { ["success"] = success, ["error"] = error, ["saved"] = _saved, ["status"] = _status.Text };
        if (_result != null)
        {
            data["cpu_single"] = _result.Cpu.SingleCoreIterations; data["cpu_multi"] = _result.Cpu.MultiCoreIterations;
            data["gpu_fps"] = _result.Gpu.AvgFps; data["gpu_temperature"] = _result.Gpu.AverageTemperatureC; data["gpu_power"] = _result.Gpu.AveragePowerW;
        }
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(_diagnostic)));
        File.WriteAllText(_diagnostic, new System.Web.Script.Serialization.JavaScriptSerializer().Serialize(data));
    }
}
