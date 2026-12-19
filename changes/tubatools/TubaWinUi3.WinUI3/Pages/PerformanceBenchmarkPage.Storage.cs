using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using TubaWinUi3.Controls;
using TubaWinUi3.Models;
using TubaWinUi3.Services;

namespace TubaWinUi3.Pages;

public sealed partial class PerformanceBenchmarkPage
{
    private FrameworkElement _inspectionOverview = null!, _inspectionDetails = null!;
    private StackPanel _storageGate = null!;
    private TextBlock _storageGateText = null!;
    private TextBlock _storageGateTitle = null!;
    private ProgressRing _storageActivity = null!;
    private Button _storageRetry = null!;
    private PerformanceBenchmarkResult? _pendingInspection;
    private bool _storageBusy, _inspectionRestored;
    private bool _resultsLocked;

    private StackPanel BuildStorageGate()
    {
        _storageGateTitle = Label("准备测试", 18);
        _storageGateText = Label("测试结束后自动保存到 U 盘的验机数据。", 24);
        _storageGateText.FontWeight = Microsoft.UI.Text.FontWeights.SemiBold;
        _storageActivity = new ProgressRing { Width = 44, Height = 44, VerticalAlignment = VerticalAlignment.Center };
        AutomationProperties.SetAutomationId(_storageActivity, "InspectionActivityIndicator");
        var activityText = new StackPanel { Spacing = 6, Children = { _storageGateTitle, _storageGateText } };
        var activity = new Grid { ColumnSpacing = 16, ColumnDefinitions = { new() { Width = GridLength.Auto }, new() { Width = new GridLength(1, GridUnitType.Star) } }, Children = { _storageActivity, activityText } };
        Grid.SetColumn(activityText, 1);
        _storageRetry = ActionButton("保存本次数据", "InspectionSavePending", async (_, _) => await CompleteInspectionSaveAsync(), true);
        _storageGate = new StackPanel { Visibility = Visibility.Collapsed, Children = { Surface(new StackPanel { Spacing = 16, Children = { activity, _storageRetry } }, 18) } };
        AutomationProperties.SetAutomationId(_storageGateText, "InspectionStorageStatus");
        return _storageGate;
    }

    private void ShowStorageGate(bool hidden)
    {
        _resultsLocked = hidden;
        _inspectionOverview.Visibility = Visibility.Visible;
        _inspectionDetails.Visibility = hidden ? Visibility.Collapsed : Visibility.Visible;
        _storageGate.Visibility = hidden ? Visibility.Visible : Visibility.Collapsed;
        _storageActivity.IsActive = _isRunning;
        _storageActivity.Visibility = _isRunning ? Visibility.Visible : Visibility.Collapsed;
        _storageGateTitle.Text = _isRunning ? "正在测试" : "保存本次结果";
        _storageGateText.Text = _storageBusy ? "正在保存到 U 盘的验机数据…"
            : _pendingInspection != null ? "原始记录已保留。接回启动时的 U 盘后，可重试保存。" : "测试结束后自动保存到 U 盘的验机数据。";
        _storageRetry.IsEnabled = _pendingInspection != null && !_storageBusy && !_isRunning;
        _storageRetry.Visibility = _isRunning ? Visibility.Collapsed : Visibility.Visible;
        _startBtn.IsEnabled = !hidden && !_isRunning && StageChecks.Any(c => c.IsChecked == true);
        if (hidden) _inspectionReport.IsEnabled = _exportBtn.IsEnabled = false;
        if (hidden)
        {
            _inspectionCpuSingle.Text = _inspectionCpuMulti.Text = _pendingInspection != null ? "待保存" : "等待中";
            _inspectionFps.Text = _inspectionTemperature.Text = _inspectionPower.Text = _pendingInspection != null ? "待保存" : "等待中";
        }
    }

    private void RefreshInspectionActivity(int stage, string subPhase)
    {
        if (!_isRunning) return;
        _storageGateTitle.Text = _stageNames[stage] + "测试";
        _storageGateText.Text = subPhase;
        _inspectionCpuSingle.Text = _inspectionCpuMulti.Text = stage == 0 ? "测试中" : _completedStages[0] ? "已完成" : "未测试";
        _inspectionFps.Text = _inspectionTemperature.Text = _inspectionPower.Text = stage == 4 ? "测试中" : _completedStages[4] ? "已完成" : "等待中";
    }

    private FluentContentDialog StorageDialog(string title, object content, string primary, string close)
    {
        var dialog = new FluentContentDialog
        {
            Title = title, Content = content, PrimaryButtonText = primary, CloseButtonText = close,
            DefaultButton = ContentDialogButton.Primary, XamlRoot = XamlRoot, RequestedTheme = ActualTheme
        };
        return dialog;
    }

    private async Task CompleteInspectionSaveAsync()
    {
        if (_pendingInspection is not { } pending || _storageBusy || _isRunning) return;
        _storageBusy = true;
        ShowStorageGate(true);
        try
        {
            var saved = await Task.Run(() =>
            {
                var record = InspectionStorage.SaveToPortable(pending);
                PerformanceBenchmarkService.SaveHistory(record);
                InspectionStorage.ClearPending(record);
                return record;
            });
            _result = saved;
            _pendingInspection = null;
            ApplyResultToUI(saved);
            _exportBtn.IsEnabled = true;
            _statusText.Text = "U 盘已保存：" + saved.RecordDirectory;
            _resultNote.Text = saved.RecordDirectory;
        }
        catch (Exception ex) { _statusText.Text = "U 盘保存未完成，原始记录仍在本机：" + ex.Message; }
        finally { _storageBusy = false; ShowStorageGate(_pendingInspection != null); }
    }

    private async void OnSaveInspectionClick(object sender, RoutedEventArgs e)
    {
        if (_isRunning || _storageBusy) return;
        if (_pendingInspection == null && _result != null)
        {
            if (string.Equals(Path.GetDirectoryName(_result.RecordDirectory), InspectionStorage.PortableDataFolder, StringComparison.OrdinalIgnoreCase))
            {
                _statusText.Text = "已保存在 U 盘：" + _result.RecordDirectory;
                return;
            }
            var pending = InspectionStorage.Clone(_result);
            pending.RecordId = string.IsNullOrWhiteSpace(pending.RecordId) ? Path.GetFileName(pending.RecordDirectory) : pending.RecordId;
            pending.StorageStage = InspectionStorage.PendingLocal;
            try { InspectionStorage.SavePending(pending); }
            catch (Exception ex) { _statusText.Text = "暂存失败：" + ex.Message; return; }
            _pendingInspection = pending; _result = null; ShowStorageGate(true);
        }
        await CompleteInspectionSaveAsync();
    }

    private async void OnStorageSettingsClick(object sender, RoutedEventArgs e)
    {
        if (_isRunning || _storageBusy) return;
        var content = new StackPanel { Spacing = 10, Children = {
            Label("测试档案自动保存到启动验机软件的 U 盘。", 14),
            Label(InspectionStorage.PortableDataFolder, 14)
        } };
        await StorageDialog("默认保存位置", content, "", "关闭").ShowAsync();
    }
}
