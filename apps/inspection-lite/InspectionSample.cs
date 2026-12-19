namespace TubaWinUi3.Models;

public sealed class CpuInspectionRound
{
    public int Round { get; set; }
    public double SingleCore { get; set; }
    public double MultiCore { get; set; }
}

public sealed class GpuInspectionSample
{
    public long Frame { get; set; }
    public double Seconds { get; set; }
    public double? TemperatureC { get; set; }
    public double? PowerW { get; set; }
}
