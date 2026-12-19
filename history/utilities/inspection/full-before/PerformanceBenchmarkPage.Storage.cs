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
        _storageGateText = Label("结果将在确认保存位置后显示。", 24);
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
        _storageGateText.Text = _pendingInspection?.StorageStage == InspectionStorage.PendingUsb
            ? "本地已保存，请选择是否同步到 U 盘，再查看本次结果。"
            : _pendingInspection != null ? "测试记录已保留。先选择本地保存位置，再选择是否同步到 U 盘。" : "正在测试，结果将在确认保存位置后显示。";
        _storageRetry.IsEnabled = _pendingInspection != null && !_storageBusy && !_isRunning;
        _storageRetry.Visibility = _isRunning ? Visibility.Collapsed : Visibility.Visible;
        _startBtn.IsEnabled = !hidden && !_isRunning && StageChecks.Any(c => c.IsChecked == true);
        _historyBtn.IsEnabled = _historyOverflow.IsEnabled = !hidden && !_isRunning;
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

    private StackPanel LocalFolderEditor(out TextBox path)
    {
        var input = new TextBox { Text = AppSettings.Get("InspectionLocalFolder") ?? "", PlaceholderText = "请选择电脑本地的文件夹", MinWidth = 300 };
        AutomationProperties.SetAutomationId(input, "InspectionLocalPath");
        var browse = ActionButton("选择本地文件夹…", "InspectionChooseLocal", async (_, _) =>
        {
            string? selected = await Win32Dialogs.PickFolderAsync();
            if (selected != null) input.Text = selected;
        });
        path = input;
        return new StackPanel { Spacing = 10, Children = { Label("本地保存位置", 13), input, browse } };
    }

    private ComboBox UsbDriveSelector()
    {
        var combo = new ComboBox { HorizontalAlignment = HorizontalAlignment.Stretch, PlaceholderText = "请选择已连接的 U 盘" };
        AutomationProperties.SetAutomationId(combo, "InspectionUsbDrive");
        string preferred = AppSettings.Get("InspectionUsbRoot") ?? Path.GetPathRoot(AppContext.BaseDirectory)!;
        foreach (var drive in InspectionStorage.UsbDrives())
        {
            combo.Items.Add(new ComboBoxItem { Content = drive.Label, Tag = drive.Root });
            if (string.Equals(drive.Root, preferred, StringComparison.OrdinalIgnoreCase)) combo.SelectedIndex = combo.Items.Count - 1;
        }
        if (combo.SelectedIndex < 0 && combo.Items.Count > 0) combo.SelectedIndex = 0;
        return combo;
    }

    private async Task<string?> ChooseLocalFolderAsync()
    {
        var content = LocalFolderEditor(out var path);
        content.Children.Insert(0, Label("先把完整数据和原始记录保存到这台电脑，下一步会提示保存到 U 盘。", 13, true));
        var error = Label("", 12); content.Children.Add(error);
        var dialog = StorageDialog("先保存到电脑本地", content, "保存到本地", "暂不查看");
        AutomationProperties.SetAutomationId(dialog, "InspectionLocalSaveDialog");
        dialog.PrimaryButtonClick += (_, e) =>
        {
            try { InspectionStorage.ValidateLocalFolder(path.Text.Trim()); }
            catch (Exception ex) { e.Cancel = true; error.Text = ex.Message; }
        };
        return await dialog.ShowAsync() == ContentDialogResult.Primary ? path.Text.Trim() : null;
    }

    private async Task<string?> ChooseUsbRootAsync()
    {
        var drives = UsbDriveSelector();
        var destination = Label("", 13, true);
        void UpdateDestination() => destination.Text = drives.SelectedItem is ComboBoxItem { Tag: string root }
            ? "将自动保存到 " + Path.Combine(root, "数据", _pendingInspection!.RecordId)
            : "未检测到可用 U 盘。可以保留本地结果，稍后再同步。";
        drives.SelectionChanged += (_, _) => UpdateDestination(); UpdateDestination();
        var content = new StackPanel { Spacing = 12, Children = { Label("本地数据已保存。是否把完整报告和原始记录同步到 U 盘？", 14), drives, destination } };
        var dialog = StorageDialog("保存到 U 盘", content, "保存到 U 盘", "只保留本地");
        AutomationProperties.SetAutomationId(dialog, "InspectionUsbSaveDialog");
        dialog.IsPrimaryButtonEnabled = drives.Items.Count > 0;
        return await dialog.ShowAsync() == ContentDialogResult.Primary && drives.SelectedItem is ComboBoxItem { Tag: string selected } ? selected : null;
    }

    private async Task CompleteInspectionSaveAsync()
    {
        if (_pendingInspection == null || _storageBusy || _isRunning) return;
        _storageBusy = true; ShowStorageGate(true);
        try
        {
            if (_pendingInspection.StorageStage == InspectionStorage.PendingLocal)
            {
                string? local = await ChooseLocalFolderAsync();
                if (local == null) return;
                string staging = _pendingInspection.RecordDirectory;
                var saved = await Task.Run(() => InspectionStorage.CopyRecord(_pendingInspection, local, usb: false));
                InspectionStorage.SavePending(saved);
                _pendingInspection = saved;
                ShowStorageGate(true);
                AppSettings.Set("InspectionLocalFolder", local); AppSettings.Flush();
                try { InspectionStorage.RemoveStagingCopy(staging); } catch (IOException) { }
            }
            if (_pendingInspection.StorageStage == InspectionStorage.PendingUsb)
            {
                string? drive = await ChooseUsbRootAsync();
                if (drive != null)
                {
                    string folder = InspectionStorage.UsbDataFolder(drive);
                    var usb = await Task.Run(() => InspectionStorage.CopyRecord(_pendingInspection, folder, usb: true));
                    _pendingInspection.UsbRecordDirectory = usb.RecordDirectory;
                    AppSettings.Set("InspectionUsbRoot", drive); AppSettings.Flush();
                }
                _pendingInspection.StorageStage = InspectionStorage.Complete;
                InspectionArchive.Save(_pendingInspection);
                PerformanceBenchmarkService.SaveHistory(_pendingInspection);
                InspectionStorage.ClearPending(_pendingInspection);
                _result = _pendingInspection;
                _pendingInspection = null;
                ShowStorageGate(false); ApplyResultToUI(_result);
                _exportBtn.IsEnabled = true;
                _statusText.Text = "本地已保存：" + _result.LocalRecordDirectory;
                _resultNote.Text = string.IsNullOrEmpty(_result.UsbRecordDirectory) ? "本次选择只保留本地数据。可在更多菜单中再次保存到 U 盘。" : "U 盘已保存：" + _result.UsbRecordDirectory;
            }
        }
        catch (Exception ex)
        {
            _statusText.Text = "保存尚未完成：" + ex.Message;
            if (XamlRoot != null)
                await StorageDialog("保存未完成", new TextBlock { Text = ex.Message + "\n已有的本地或原始记录仍保留，请重新选择位置后重试。", TextWrapping = TextWrapping.Wrap, MaxWidth = 450 }, "", "返回").ShowAsync();
        }
        finally { _storageBusy = false; ShowStorageGate(_pendingInspection != null); }
    }

    private async void OnSaveInspectionClick(object sender, RoutedEventArgs e)
    {
        if (_isRunning || _storageBusy) return;
        if (_pendingInspection == null && _result != null)
        {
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
        var content = LocalFolderEditor(out var local);
        var drives = UsbDriveSelector();
        content.Children.Add(Label("U 盘（自动创建根目录的“数据”文件夹）", 13)); content.Children.Add(drives);
        var error = Label("", 12); content.Children.Add(error);
        var dialog = StorageDialog("存储设置", content, "保存设置", "取消");
        dialog.PrimaryButtonClick += (_, args) =>
        {
            try { if (!string.IsNullOrWhiteSpace(local.Text)) InspectionStorage.ValidateLocalFolder(local.Text.Trim()); }
            catch (Exception ex) { args.Cancel = true; error.Text = ex.Message; }
        };
        if (await dialog.ShowAsync() == ContentDialogResult.Primary)
        {
            AppSettings.Set("InspectionLocalFolder", local.Text.Trim());
            if (drives.SelectedItem is ComboBoxItem { Tag: string root }) AppSettings.Set("InspectionUsbRoot", root);
            AppSettings.Flush();
        }
    }
}
