using TubaWinUi3.Models;

namespace TubaWinUi3.Services;

internal sealed record InspectionDifference(string Key, string Label, string Unit, double? Before, double? After, bool? Improved, double? Delta, double? Percent);
internal sealed record InspectionComparisonResult(bool Allowed, string Message, IReadOnlyList<InspectionDifference> Rows, InspectionDifference Power);

internal static class InspectionComparison
{
    internal static InspectionComparisonResult Compare(PerformanceBenchmarkResult before, PerformanceBenchmarkResult after, bool cleaning)
    {
        static double? Positive(double v) => double.IsFinite(v) && v > 0 ? v : null;
        static double? Sensor(double? v) => v.HasValue && double.IsFinite(v.Value) && v.Value > 0 ? v : null;
        static InspectionDifference Row(string key, string label, string unit, double? a, double? b, bool? higher)
        {
            double? delta = a.HasValue && b.HasValue ? b - a : null;
            bool? improved = delta.HasValue && higher.HasValue ? (higher.Value ? delta > 0 : delta < 0) : null;
            double? percent = delta.HasValue && a > 0 && higher == true ? delta / a * 100 : null;
            return new(key, label, unit, a, b, improved, delta, percent);
        }
        var rows = new List<InspectionDifference>
        {
            Row("cpu-single", "CPU-Z 单核均分", "分", Positive(before.Cpu.SingleCoreIterations), Positive(after.Cpu.SingleCoreIterations), true),
            Row("cpu-multi", "CPU-Z 多核均分", "分", Positive(before.Cpu.MultiCoreIterations), Positive(after.Cpu.MultiCoreIterations), true),
            Row("gpu-score", "GPU FurMark 分数", "分", Positive(before.Gpu.FurMarkScore), Positive(after.Gpu.FurMarkScore), true),
            Row("gpu-fps", "GPU 平均帧率", "FPS", Positive(before.Gpu.AvgFps), Positive(after.Gpu.AvgFps), true),
            Row("gpu-temperature", "GPU 平均温度", "℃", Sensor(before.Gpu.AverageTemperatureC), Sensor(after.Gpu.AverageTemperatureC), false),
            Row("gpu-peak", "GPU 最高温度", "℃", Sensor(before.Gpu.MaximumTemperatureC), Sensor(after.Gpu.MaximumTemperatureC), false)
        };
        var power = Row("gpu-power", "GPU 平均功耗（参考）", "W", Sensor(before.Gpu.AveragePowerW), Sensor(after.Gpu.AveragePowerW), null);
        if (cleaning && !InspectionMeasurements.CanCompare(before, after))
            return new(false, "这两次记录的电脑、测试工具版本或参数不一致，不能作为清灰前后对比。可切换“不同机型对比”查看原始数值。", [], power);
        if (cleaning && after.TestTime <= before.TestTime)
            return new(false, "请把较早的记录选为清灰前，较晚的记录选为清灰后。", [], power);
        var visible = cleaning ? rows.Where(r => r.Improved == true).ToArray() : rows.ToArray();
        // 清灰模式允许对比时不再显示“仅显示改善项…”提示（界面只保留表格）；不同机型模式与错误提示原文保留。
        return new(true, cleaning ? "" : "完整显示两次数据与“后 − 前”差值；允许不同平台，差异也可能来自硬件、测试参数与环境。", visible, power);
    }
}
