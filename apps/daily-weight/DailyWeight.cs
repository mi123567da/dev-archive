using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Text;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyVersion("0.0.0.0")]
[assembly: AssemblyFileVersion("0.0.0.5")]
[assembly: AssemblyTitle("体重记录 · 独立候选")]
[assembly: System.Runtime.CompilerServices.InternalsVisibleTo("WeightChecks")]

namespace DailyWeight
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            bool demo = args.Length == 1 && args[0] == "--demo";
            bool view = args.Length == 1 && args[0] == "--view";
            if (args.Length != 0 && !demo && !view) return 2;

            // Ignore the installed version's directory override and startup hand-off.
            WeightRecord record = new WeightRecord();
            string key;
            using (var hash = System.Security.Cryptography.SHA256.Create())
                key = BitConverter.ToString(hash.ComputeHash(Encoding.UTF8.GetBytes(record.Folder.ToUpperInvariant())));
            using (Mutex mutex = new Mutex(false, "Local\\DailyWeight.Candidate." + key + (demo ? ".Demo" : "")))
            {
                try { if (!mutex.WaitOne(0)) return 0; }
                catch (AbandonedMutexException) { }
                try
                {
                    Application.EnableVisualStyles();
                    Application.SetCompatibleTextRenderingDefault(false);
                    using (WeightWindow window = new WeightWindow(record, demo || view || record.HasToday(), demo))
                        Application.Run(window);
                }
                finally { mutex.ReleaseMutex(); }
            }
            return 0;
        }
    }

    internal struct WeightEntry
    {
        public readonly DateTime Date;
        public readonly decimal Kg;

        public WeightEntry(DateTime date, decimal kg)
        {
            Date = date;
            Kg = kg;
        }
    }

    internal sealed class WeightRecord
    {
        private readonly string folder;
        private readonly string file;

        public WeightRecord()
            : this(ResolveDefaultFolder())
        {
        }

        internal WeightRecord(string folder)
        {
            this.folder = folder;
            file = Path.Combine(folder, "weights.csv");
        }

        internal string Folder
        {
            get { return folder; }
        }

        internal static string ResolveDefaultFolder()
        {
            return Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "候选数据");
        }

        public bool HasToday()
        {
            try
            {
                return ContainsDate(Read(), DateTime.Today);
            }
            catch (IOException)
            {
                return false;
            }
            catch (UnauthorizedAccessException)
            {
                return false;
            }
        }

        public bool TryGetToday(out decimal kg)
        {
            List<WeightEntry> entries = ReadEntries();
            DateTime today = DateTime.Today;
            for (int i = entries.Count - 1; i >= 0; i--)
            {
                if (entries[i].Date == today)
                {
                    kg = entries[i].Kg;
                    return true;
                }
            }
            kg = 0m;
            return false;
        }

        public List<WeightEntry> ReadEntries()
        {
            List<WeightEntry> list = new List<WeightEntry>();
            string contents;
            try
            {
                contents = Read();
            }
            catch (IOException)
            {
                return list;
            }
            catch (UnauthorizedAccessException)
            {
                return list;
            }

            if (string.IsNullOrEmpty(contents))
            {
                return list;
            }

            Dictionary<DateTime, decimal> byDate = new Dictionary<DateTime, decimal>();
            using (StringReader reader = new StringReader(contents))
            {
                string line;
                while ((line = reader.ReadLine()) != null)
                {
                    string trimmed = line.Trim();
                    if (trimmed.Length == 0)
                    {
                        continue;
                    }
                    int comma = trimmed.IndexOf(',');
                    if (comma <= 0)
                    {
                        continue;
                    }
                    string datePart = trimmed.Substring(0, comma).Trim();
                    string kgPart = trimmed.Substring(comma + 1).Trim();
                    DateTime date;
                    decimal kg;
                    if (DateTime.TryParseExact(datePart, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out date)
                        && decimal.TryParse(kgPart, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out kg)
                        && kg > 0m)
                    {
                        byDate[date.Date] = kg;
                    }
                }
            }

            foreach (KeyValuePair<DateTime, decimal> kv in byDate)
            {
                list.Add(new WeightEntry(kv.Key, kv.Value));
            }
            list.Sort(CompareEntriesByDate);
            return list;
        }

        private static int CompareEntriesByDate(WeightEntry a, WeightEntry b)
        {
            return a.Date.CompareTo(b.Date);
        }

        public static bool TryParseWeight(string input, out decimal kg)
        {
            string normalized = (input ?? string.Empty).Trim().Normalize(NormalizationForm.FormKC).Replace(',', '.');
            if (decimal.TryParse(normalized, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out kg))
            {
                return kg > 0m;
            }
            return false;
        }

        public void SaveToday(decimal kg)
        {
            Directory.CreateDirectory(folder);
            using (FileStream lockStream = File.Open(Path.Combine(folder, "weights.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None))
            {
                DateTime today = DateTime.Today;
                string existing = Read();
                if (ContainsDate(existing, today))
                {
                    return;
                }

                string tempPath = Path.Combine(folder, Guid.NewGuid().ToString("N") + ".tmp");
                try
                {
                    using (FileStream fs = File.Open(tempPath, FileMode.CreateNew))
                    {
                        using (StreamWriter writer = new StreamWriter(fs, new UTF8Encoding(false)))
                        {
                            if (existing.Length == 0)
                            {
                                writer.WriteLine("date,kg");
                            }
                            else
                            {
                                writer.Write(existing);
                                if (!existing.EndsWith("\n", StringComparison.Ordinal))
                                {
                                    writer.WriteLine();
                                }
                            }

                            writer.WriteLine(DateKey(today) + "," + kg.ToString(CultureInfo.InvariantCulture));
                            writer.Flush();
                            fs.Flush(true);
                        }
                    }

                    if (File.Exists(file))
                    {
                        File.Replace(tempPath, file, null);
                    }
                    else
                    {
                        File.Move(tempPath, file);
                    }
                }
                finally
                {
                    if (File.Exists(tempPath))
                    {
                        File.Delete(tempPath);
                    }
                }
            }
        }

        private string Read()
        {
            try
            {
                using (FileStream fs = File.Open(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                {
                    using (StreamReader reader = new StreamReader(fs, Encoding.UTF8))
                    {
                        return reader.ReadToEnd();
                    }
                }
            }
            catch (FileNotFoundException)
            {
                return string.Empty;
            }
            catch (DirectoryNotFoundException)
            {
                return string.Empty;
            }
        }

        private static bool ContainsDate(string contents, DateTime date)
        {
            string prefix = DateKey(date) + ",";
            using (StringReader reader = new StringReader(contents))
            {
                string line;
                while ((line = reader.ReadLine()) != null)
                {
                    if (line.StartsWith(prefix, StringComparison.Ordinal))
                    {
                        decimal kg;
                        if (decimal.TryParse(line.Substring(prefix.Length), NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out kg)
                            && kg > 0m)
                        {
                            return true;
                        }
                    }
                }
            }
            return false;
        }

        private static string DateKey(DateTime date)
        {
            return date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        }
    }

    internal enum WeatherClimateKind
    {
        Sunny,
        PartlyCloudy,
        Overcast,
        LightRain,
        HeavyRain,
        Thunderstorm,
        Sleet,
        Snow,
        Fog,
        HazeDust,
        Windy
    }

    internal enum TempCompareKind
    {
        MuchColder,
        SlightlyColder,
        MuchWarmer,
        SlightlyWarmer,
        SplitCoolMorning,
        SplitCoolNoon,
        Similar,
        Unknown
    }

    internal sealed class WeatherAdvice
    {
        public WeatherClimateKind ClimateKind;
        public TempCompareKind CompareKind;
        public string CompareBadgeText;
        public string ClothingMain;
        public bool HasRedAlert;
        public string AlertTitle;
        public string AlertSub;
    }

    internal static class WeatherAdvisor
    {
        public static WeatherAdvice Analyze(WeatherSnapshot s)
        {
            WeatherAdvice advice = new WeatherAdvice();
            if (s == null)
            {
                advice.ClimateKind = WeatherClimateKind.PartlyCloudy;
                advice.CompareKind = TempCompareKind.Unknown;
                advice.CompareBadgeText = "暂无昨日对比";
                advice.ClothingMain = "按体感穿衣";
                advice.HasRedAlert = false;
                advice.AlertTitle = string.Empty;
                advice.AlertSub = string.Empty;
                return advice;
            }

            advice.ClimateKind = ClassifyClimate(s.WeatherType, s.WindMaxLevel, s.Aqi, s.Pm25);
            BuildCompare(s, advice);
            advice.ClothingMain = BuildClothingMain(s, advice.ClimateKind);
            BuildRedAlert(s, advice.ClimateKind, advice.CompareKind, advice);
            return advice;
        }

        internal static WeatherClimateKind ClassifyClimate(string weatherType, int windMaxLevel, int? aqi, double? pm25)
        {
            string w = (weatherType ?? string.Empty).Trim();

            if (w.Contains("雷") || w.Contains("冰雹"))
            {
                return WeatherClimateKind.Thunderstorm;
            }
            if (w.Contains("雨夹雪") || w.Contains("冻雨"))
            {
                return WeatherClimateKind.Sleet;
            }
            if (w.Contains("雪"))
            {
                return WeatherClimateKind.Snow;
            }
            if (w.Contains("暴雨") || w.Contains("大雨") || w.Contains("中雨"))
            {
                return WeatherClimateKind.HeavyRain;
            }
            if (w.Contains("雨"))
            {
                return WeatherClimateKind.LightRain;
            }
            if (w.Contains("沙") || w.Contains("尘") || w.Contains("霾"))
            {
                return WeatherClimateKind.HazeDust;
            }
            if (w.Contains("雾"))
            {
                return WeatherClimateKind.Fog;
            }
            if (w.Contains("台风") || w.Contains("大风") || windMaxLevel >= 6)
            {
                return WeatherClimateKind.Windy;
            }
            if (w.Contains("阴"))
            {
                return WeatherClimateKind.Overcast;
            }
            if (w.Contains("云"))
            {
                return WeatherClimateKind.PartlyCloudy;
            }
            if (w.Contains("晴"))
            {
                if ((aqi.HasValue && aqi.Value >= 150) || (pm25.HasValue && pm25.Value >= 115.0))
                {
                    return WeatherClimateKind.HazeDust;
                }
                return WeatherClimateKind.Sunny;
            }
            if (windMaxLevel >= 5)
            {
                return WeatherClimateKind.Windy;
            }
            return WeatherClimateKind.PartlyCloudy;
        }

        private static void BuildCompare(WeatherSnapshot s, WeatherAdvice advice)
        {
            if (!s.HasYesterday)
            {
                advice.CompareKind = TempCompareKind.Unknown;
                advice.CompareBadgeText = "今天" + (string.IsNullOrEmpty(s.WeatherType) ? "天气" : s.WeatherType);
                return;
            }

            double dHigh = s.TodayHigh - s.YesterdayHigh;
            double dLow = s.TodayLow - s.YesterdayLow;
            double dMean = ((s.TodayHigh + s.TodayLow) - (s.YesterdayHigh + s.YesterdayLow)) * 0.5;

            if (dMean <= -3.5 || (dHigh <= -4.0 && dLow <= -2.0))
            {
                advice.CompareKind = TempCompareKind.MuchColder;
                advice.CompareBadgeText = "↓ 比昨天冷 " + FmtAbsDeg(dMean) + "°";
                return;
            }
            if (dMean >= 3.5 || (dHigh >= 4.0 && dLow >= 2.0))
            {
                advice.CompareKind = TempCompareKind.MuchWarmer;
                advice.CompareBadgeText = "↑ 比昨天热 " + FmtAbsDeg(dMean) + "°";
                return;
            }
            if (dLow <= -2.0 && dHigh >= 1.0)
            {
                advice.CompareKind = TempCompareKind.SplitCoolMorning;
                advice.CompareBadgeText = "早晚比昨天冷";
                return;
            }
            if (dHigh <= -2.0 && dLow >= 1.0)
            {
                advice.CompareKind = TempCompareKind.SplitCoolNoon;
                advice.CompareBadgeText = "午间比昨天凉";
                return;
            }
            if (dMean <= -1.0 || (dHigh <= -2.0 && dLow <= 0.0) || (dLow <= -2.0 && dHigh <= 0.0))
            {
                advice.CompareKind = TempCompareKind.SlightlyColder;
                advice.CompareBadgeText = Math.Round(Math.Abs(dMean)) >= 2.0
                    ? ("↓ 比昨天冷 " + FmtAbsDeg(dMean) + "°")
                    : "↓ 比昨天冷一点";
                return;
            }
            if (dMean >= 1.0 || (dHigh >= 2.0 && dLow >= 0.0) || (dLow >= 2.0 && dHigh >= 0.0))
            {
                advice.CompareKind = TempCompareKind.SlightlyWarmer;
                advice.CompareBadgeText = Math.Round(Math.Abs(dMean)) >= 2.0
                    ? ("↑ 比昨天热 " + FmtAbsDeg(dMean) + "°")
                    : "↑ 比昨天热一点";
                return;
            }

            advice.CompareKind = TempCompareKind.Similar;
            advice.CompareBadgeText = "和昨天差不多";
        }

        private static string BuildClothingMain(WeatherSnapshot s, WeatherClimateKind climate)
        {
            double high = s.TodayHigh;
            double low = s.TodayLow;
            bool isRainOrSnow = climate == WeatherClimateKind.LightRain
                || climate == WeatherClimateKind.HeavyRain
                || climate == WeatherClimateKind.Thunderstorm
                || climate == WeatherClimateKind.Sleet
                || climate == WeatherClimateKind.Snow;
            bool isWindy = climate == WeatherClimateKind.Windy || s.WindMaxLevel >= 5;

            // 9 档全温度带大字极简穿衣建议
            if (low <= -10.0 || high <= -2.0)
            {
                return "厚羽绒服 + 帽子手套";
            }
            if (high <= 5.0)
            {
                return isRainOrSnow ? "防水厚羽绒 + 防滑鞋" : "厚羽绒服 + 毛衣";
            }
            if (high <= 11.0)
            {
                return isWindy ? "防风羽绒服 + 长裤" : "羽绒服 / 厚外套";
            }
            if (high <= 16.0)
            {
                return "冲锋衣 / 厚外套";
            }
            if (high <= 21.0)
            {
                return low <= 10.0 ? "长袖 + 外套（早晚冷）" : "长袖 + 薄外套";
            }
            if (high <= 25.0)
            {
                return isRainOrSnow ? "长袖 + 防水薄外套" : "长袖 / 衬衫";
            }
            if (high <= 29.0)
            {
                return "短袖 + 薄长裤";
            }
            if (high <= 34.0)
            {
                return "短袖短裤 · 注意防晒";
            }
            return "清凉短袖 · 少晒太阳";
        }

        private static void BuildRedAlert(WeatherSnapshot s, WeatherClimateKind climate, TempCompareKind compare, WeatherAdvice advice)
        {
            string w = (s.WeatherType ?? string.Empty).Trim();

            if (w.Contains("冰雹") || climate == WeatherClimateKind.Thunderstorm)
            {
                advice.HasRedAlert = true;
                advice.AlertTitle = "记得带伞！";
                advice.AlertSub = s.TodayHigh >= 35.0 ? "雷雨防暑 · 防滑" : "有雷阵雨 · 防滑";
                return;
            }
            if (climate == WeatherClimateKind.Sleet)
            {
                advice.HasRedAlert = true;
                advice.AlertTitle = "记得带伞！";
                advice.AlertSub = "雨夹雪 · 路面滑";
                return;
            }
            if (climate == WeatherClimateKind.HeavyRain)
            {
                advice.HasRedAlert = true;
                advice.AlertTitle = "务必带伞！";
                advice.AlertSub = "雨大 · 穿防水鞋";
                return;
            }
            if (climate == WeatherClimateKind.LightRain)
            {
                advice.HasRedAlert = true;
                advice.AlertTitle = "记得带伞！";
                advice.AlertSub = "今天有雨";
                return;
            }
            if (w.Contains("暴雪") || w.Contains("大雪"))
            {
                advice.HasRedAlert = true;
                advice.AlertTitle = "暴雪防滑！";
                advice.AlertSub = "穿防滑保暖靴";
                return;
            }
            if (climate == WeatherClimateKind.Snow)
            {
                advice.HasRedAlert = true;
                advice.AlertTitle = "下雪防滑！";
                advice.AlertSub = "注意路面结冰";
                return;
            }
            if (s.TodayHigh >= 35.0)
            {
                advice.HasRedAlert = true;
                advice.AlertTitle = "高温防暑！";
                advice.AlertSub = "多喝水 · 少暴晒";
                return;
            }
            if (climate == WeatherClimateKind.HazeDust || (s.Aqi.HasValue && s.Aqi.Value >= 101) || (s.Pm25.HasValue && s.Pm25.Value >= 75.0))
            {
                advice.HasRedAlert = true;
                advice.AlertTitle = "记得戴口罩！";
                advice.AlertSub = "空气差 / 有沙尘";
                return;
            }
            if (s.WindMaxLevel >= 5 || w.Contains("大风") || w.Contains("台风"))
            {
                advice.HasRedAlert = true;
                advice.AlertTitle = "大风防风！";
                advice.AlertSub = "穿防风外套";
                return;
            }
            if (climate == WeatherClimateKind.Fog)
            {
                advice.HasRedAlert = true;
                advice.AlertTitle = "有雾慢行！";
                advice.AlertSub = "早间能见度低";
                return;
            }
            if (compare == TempCompareKind.MuchColder)
            {
                advice.HasRedAlert = true;
                advice.AlertTitle = "大幅降温！";
                advice.AlertSub = "比昨天冷，多穿点";
                return;
            }

            advice.HasRedAlert = false;
            advice.AlertTitle = string.Empty;
            advice.AlertSub = string.Empty;
        }

        private static string FmtAbsDeg(double val)
        {
            return Math.Round(Math.Abs(val)).ToString("0", CultureInfo.InvariantCulture);
        }
    }

}
