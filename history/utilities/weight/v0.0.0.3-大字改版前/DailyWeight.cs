using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyVersion("0.0.0.0")]
[assembly: AssemblyFileVersion("0.0.0.3")]

namespace DailyWeight
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            WeightRecord record = new WeightRecord();
            bool explicitView = false;

            if (args.Length == 0)
            {
                // 无参数直接打开：未记录则录入，已记录则进入查看模式
            }
            else if (args.Length == 1 && args[0] == "--view")
            {
                explicitView = true;
            }
            else if (args.Length == 2 && args[0] == "--after-close")
            {
                if (!StartupHandoff.WaitForWindows(args[1], record))
                {
                    return 0;
                }
            }
            else
            {
                return 2;
            }

            using (WindowsIdentity identity = WindowsIdentity.GetCurrent())
            {
                using (Mutex mutex = new Mutex(false, "Local\\DailyWeight." + identity.User.Value))
                {
                    bool acquired;
                    try
                    {
                        acquired = mutex.WaitOne(0);
                    }
                    catch (AbandonedMutexException)
                    {
                        acquired = true;
                    }

                    if (!acquired)
                    {
                        return 0;
                    }

                    try
                    {
                        bool hasToday = record.HasToday();
                        if (args.Length == 2 && hasToday)
                        {
                            // 开机启动 --after-close 模式下，今天已记录则静默退出，不打扰用户
                            return 0;
                        }

                        bool viewMode = explicitView || hasToday;
                        Application.EnableVisualStyles();
                        Application.SetCompatibleTextRenderingDefault(false);
                        using (WeightWindow window = new WeightWindow(record, viewMode))
                        {
                            Application.Run(window);
                        }
                    }
                    finally
                    {
                        mutex.ReleaseMutex();
                    }
                }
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
            string overrideDir = Environment.GetEnvironmentVariable("DAILYWEIGHT_DATA_DIR");
            if (!string.IsNullOrEmpty(overrideDir) && overrideDir.Trim().Length > 0)
            {
                return overrideDir.Trim();
            }
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "DailyWeight");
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

    internal sealed class WeatherConfig
    {
        public string CityCode = "";
        public string CityName = "未设置";
        public bool HasCustomCityName;
        public string Lat = "";
        public string Lon = "";

        public static WeatherConfig Load(string dataDir)
        {
            WeatherConfig cfg = new WeatherConfig();
            if (string.IsNullOrEmpty(dataDir))
            {
                return cfg;
            }

            string path = Path.Combine(dataDir, "weather-config.txt");
            try
            {
                if (!File.Exists(path))
                {
                    return cfg;
                }
                string[] lines = File.ReadAllLines(path, Encoding.UTF8);
                for (int i = 0; i < lines.Length; i++)
                {
                    string line = lines[i].Trim();
                    if (line.Length == 0 || line.StartsWith("#", StringComparison.Ordinal) || line.StartsWith(";", StringComparison.Ordinal))
                    {
                        continue;
                    }
                    int eq = line.IndexOf('=');
                    if (eq <= 0)
                    {
                        continue;
                    }
                    string key = line.Substring(0, eq).Trim().ToLowerInvariant();
                    string val = line.Substring(eq + 1).Trim();
                    if (val.Length == 0)
                    {
                        continue;
                    }
                    if (key == "city_code")
                    {
                        cfg.CityCode = val;
                    }
                    else if (key == "city_name")
                    {
                        cfg.CityName = val;
                        cfg.HasCustomCityName = true;
                    }
                    else if (key == "lat")
                    {
                        cfg.Lat = val;
                    }
                    else if (key == "lon")
                    {
                        cfg.Lon = val;
                    }
                }
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
            return cfg;
        }
    }

    internal sealed class WeatherSnapshot
    {
        public DateTime Date;
        public string CityDisplay;
        public string WeatherType;
        public double? CurrentTemp;
        public double TodayLow;
        public double TodayHigh;
        public bool HasYesterday;
        public double YesterdayLow;
        public double YesterdayHigh;
        public string YesterdayType;
        public int? Humidity;
        public string WindDir;
        public string WindLevelText;
        public int WindMaxLevel;
        public int? Aqi;
        public string AirQuality;
        public double? Pm25;
        public DateTime FetchedAt;
        public bool IsFromCache;
        public string SourceName;
    }

    internal sealed class WeatherAdvice
    {
        public WeatherClimateKind ClimateKind;
        public TempCompareKind CompareKind;
        public string CompareBadgeText;
        public string ClothingMain;
        public string ClimateTips;
        public bool IsAlertTip;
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
                advice.CompareBadgeText = "暂无昨日对比数据";
                advice.ClothingMain = "请根据体感合理增减衣物";
                advice.ClimateTips = "暂未获取到天气";
                return advice;
            }

            advice.ClimateKind = ClassifyClimate(s.WeatherType, s.WindMaxLevel, s.Aqi, s.Pm25);
            BuildCompare(s, advice);
            advice.ClothingMain = BuildClothingMain(s, advice.ClimateKind);

            bool isAlert;
            advice.ClimateTips = BuildClimateTips(s, advice.ClimateKind, advice.CompareKind, out isAlert);
            advice.IsAlertTip = isAlert;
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
                advice.CompareBadgeText = "暂无昨日对比（今日 " + FmtDeg(s.TodayLow) + "~" + FmtDeg(s.TodayHigh) + "°）";
                return;
            }

            double dHigh = s.TodayHigh - s.YesterdayHigh;
            double dLow = s.TodayLow - s.YesterdayLow;
            double dMean = ((s.TodayHigh + s.TodayLow) - (s.YesterdayHigh + s.YesterdayLow)) * 0.5;
            string detail = FormatDeltaPair(dHigh, dLow);

            if (dMean <= -3.5 || (dHigh <= -4.0 && dLow <= -2.0))
            {
                advice.CompareKind = TempCompareKind.MuchColder;
                advice.CompareBadgeText = "↓ 比昨天明显变冷（" + detail + "）";
                return;
            }
            if (dMean >= 3.5 || (dHigh >= 4.0 && dLow >= 2.0))
            {
                advice.CompareKind = TempCompareKind.MuchWarmer;
                advice.CompareBadgeText = "↑ 比昨天明显变热（" + detail + "）";
                return;
            }
            if (dLow <= -2.0 && dHigh >= 1.0)
            {
                advice.CompareKind = TempCompareKind.SplitCoolMorning;
                advice.CompareBadgeText = "早晚比昨天冷 " + FmtAbsDeg(dLow) + "°，午间暖 " + FmtAbsDeg(dHigh) + "°";
                return;
            }
            if (dHigh <= -2.0 && dLow >= 1.0)
            {
                advice.CompareKind = TempCompareKind.SplitCoolNoon;
                advice.CompareBadgeText = "午间比昨天凉 " + FmtAbsDeg(dHigh) + "°，早晚暖 " + FmtAbsDeg(dLow) + "°";
                return;
            }
            if (dMean <= -1.0 || (dHigh <= -2.0 && dLow <= 0.0) || (dLow <= -2.0 && dHigh <= 0.0))
            {
                advice.CompareKind = TempCompareKind.SlightlyColder;
                advice.CompareBadgeText = "↓ 比昨天稍冷（" + detail + "）";
                return;
            }
            if (dMean >= 1.0 || (dHigh >= 2.0 && dLow >= 0.0) || (dLow >= 2.0 && dHigh >= 0.0))
            {
                advice.CompareKind = TempCompareKind.SlightlyWarmer;
                advice.CompareBadgeText = "↑ 比昨天暖和些（" + detail + "）";
                return;
            }

            advice.CompareKind = TempCompareKind.Similar;
            advice.CompareBadgeText = "≈ 和昨天差不多（昨 " + FmtDeg(s.YesterdayLow) + "°~" + FmtDeg(s.YesterdayHigh) + "°）";
        }

        private static string FormatDeltaPair(double dHigh, double dLow)
        {
            List<string> parts = new List<string>();
            if (Math.Abs(dHigh) >= 0.5)
            {
                parts.Add("最高" + FmtSignedDeg(dHigh) + "°");
            }
            if (Math.Abs(dLow) >= 0.5)
            {
                parts.Add("最低" + FmtSignedDeg(dLow) + "°");
            }
            if (parts.Count == 0)
            {
                return "温差不足1°";
            }
            return string.Join(" / ", parts.ToArray());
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

            // 9 档全温度带主穿衣建议
            if (low <= -10.0 || high <= -2.0)
            {
                return "长款厚羽绒服 + 保暖内衣 + 厚毛衣 + 加绒裤，配帽子围巾手套与防滑保暖靴";
            }
            if (high <= 5.0)
            {
                return isRainOrSnow
                    ? "防水防风中长款羽绒服 + 保暖内衣 + 毛衣 + 加绒裤，配防滑保暖靴"
                    : "中长款羽绒服 / 厚棉服 + 保暖内衣 + 毛衣/厚卫衣 + 秋裤/加绒裤";
            }
            if (high <= 11.0)
            {
                return isWindy
                    ? "防风短款羽绒服 / 加绒冲锋衣 + 毛衣或卫衣 + 长裤（怕冷加秋裤）"
                    : "短款羽绒服 / 厚呢大衣 / 加厚摇粒绒 + 卫衣或针织衫 + 长裤（怕冷加秋裤）";
            }
            if (high <= 16.0)
            {
                return "冲锋衣 / 防风夹克 / 毛呢外套 + 卫衣或长袖打底 + 长裤";
            }
            if (high <= 21.0)
            {
                if (low <= 10.0)
                {
                    return "薄外套 / 冲锋衣叠穿长袖或卫衣 + 长裤，早晚穿外层、午间好脱换";
                }
                return "薄外套 / 卫衣 / 衬衫叠穿 + 长裤，早晚偏凉随身带件外套";
            }
            if (high <= 25.0)
            {
                return isRainOrSnow
                    ? "长袖 T 恤 / 衬衫 + 休闲长裤，外备防泼水薄外套防风防雨"
                    : "长袖 T 恤 / 衬衫 / 薄卫衣 + 休闲长裤，早晚怕风可备轻薄外套";
            }
            if (high <= 29.0)
            {
                return "透气短袖 T 恤 + 薄款长裤或短裤，选浅色吸汗面料更清爽";
            }
            if (high <= 34.0)
            {
                return "轻薄透气短袖 / 速干衣 + 短裤或薄裤，注意防晒并及时补水";
            }
            return "极简清凉速干装 + 防晒帽 / 冰袖 / 墨镜，尽量避开正午暴晒";
        }

        private static string BuildClimateTips(WeatherSnapshot s, WeatherClimateKind climate, TempCompareKind compare, out bool isAlert)
        {
            List<string> tips = new List<string>();
            isAlert = false;
            string w = (s.WeatherType ?? string.Empty).Trim();

            // 1. 强对流 / 降水 / 降雪
            if (w.Contains("冰雹") || climate == WeatherClimateKind.Thunderstorm)
            {
                tips.Add("有雷阵雨/强对流，带伞避开空旷高处，穿防滑防水鞋");
                isAlert = true;
            }
            else if (climate == WeatherClimateKind.Sleet)
            {
                tips.Add("雨雪湿冷路面易滑，穿防风防水外套与防滑保暖鞋，带伞");
                isAlert = true;
            }
            else if (w.Contains("暴雪") || w.Contains("大雪"))
            {
                tips.Add("雪势较大路滑严寒，穿防风羽绒与防水防滑靴，戴帽手套");
                isAlert = true;
            }
            else if (climate == WeatherClimateKind.Snow)
            {
                tips.Add("有降雪注意路面防滑，选防风保暖鞋服并护好手脚");
                isAlert = true;
            }
            else if (climate == WeatherClimateKind.HeavyRain)
            {
                tips.Add("雨势较大，带结实雨伞或雨衣，穿防水耐脏鞋裤防溅湿");
                isAlert = true;
            }
            else if (climate == WeatherClimateKind.LightRain)
            {
                tips.Add("有降雨，随身带折叠伞，外层选耐小雨防泼水外套");
            }

            // 2. 酷暑高温优先预警
            if (s.TodayHigh >= 35.0)
            {
                tips.Add("高温谨防中暑，多补水，尽量避开 11:00–16:00 户外暴晒");
                isAlert = true;
            }

            // 3. 剧烈温变
            if (compare == TempCompareKind.MuchColder)
            {
                tips.Add("较昨日明显降温，别按昨天穿法出门，多添一层保暖");
                isAlert = true;
            }
            else if (compare == TempCompareKind.MuchWarmer)
            {
                tips.Add("比昨天暖和不少，内搭选轻薄款免得午后闷热");
            }

            // 4. 空气与能见度
            if (climate == WeatherClimateKind.HazeDust || (s.Aqi.HasValue && s.Aqi.Value >= 101) || (s.Pm25.HasValue && s.Pm25.Value >= 75.0))
            {
                tips.Add("空气偏浊/有扬尘，外出建议戴口罩并减少户外剧烈活动");
                isAlert = true;
            }
            else if (climate == WeatherClimateKind.Fog)
            {
                tips.Add("早间有雾能见度偏低且湿凉，出行留意路况");
            }

            // 5. 大风
            if (s.WindMaxLevel >= 5 || w.Contains("大风") || w.Contains("台风"))
            {
                string wl = string.IsNullOrEmpty(s.WindLevelText) ? (s.WindMaxLevel.ToString(CultureInfo.InvariantCulture) + "级") : s.WindLevelText;
                tips.Add("风力较大（" + wl + "），优先穿防风外套/冲锋衣，护好脖颈");
                isAlert = true;
            }

            // 6. 昼夜大温差（早晚确实偏凉时才建议加外套叠穿）
            double range = s.TodayHigh - s.TodayLow;
            if (range >= 10.0 && s.TodayLow <= 20.0)
            {
                tips.Add("昼夜温差达 " + FmtDeg(range) + "° 建议洋葱式叠穿，早晚加外套、午间好脱换");
            }

            // 7. 温湿体感与紫外线
            if (s.TodayHigh >= 26.0 && s.TodayHigh < 35.0 && s.Humidity.HasValue && s.Humidity.Value >= 75)
            {
                tips.Add("湿度偏高偏闷热，选速干透气衣物并注意补水");
            }
            else if (s.TodayLow <= 10.0 && s.Humidity.HasValue && s.Humidity.Value >= 80)
            {
                tips.Add("早间湿度高偏湿冷，体感比气温更低，注意锁温防风");
            }
            else if ((climate == WeatherClimateKind.Sunny && s.TodayHigh >= 18.0 && s.TodayHigh < 35.0)
                || (climate == WeatherClimateKind.PartlyCloudy && s.TodayHigh >= 24.0 && s.TodayHigh < 35.0))
            {
                tips.Add("日照紫外线较强，户外注意防晒（帽子/墨镜/防晒霜）");
            }

            if (tips.Count == 0)
            {
                return "气温平稳舒适，按日常节奏穿衣出行即可";
            }
            if (tips.Count == 1)
            {
                return tips[0];
            }
            return tips[0] + " · " + tips[1];
        }

        private static string FmtDeg(double val)
        {
            return Math.Round(val).ToString("0", CultureInfo.InvariantCulture);
        }

        private static string FmtAbsDeg(double val)
        {
            return Math.Round(Math.Abs(val)).ToString("0", CultureInfo.InvariantCulture);
        }

        private static string FmtSignedDeg(double val)
        {
            long rounded = (long)Math.Round(val);
            return (rounded > 0 ? "+" : string.Empty) + rounded.ToString(CultureInfo.InvariantCulture);
        }
    }

    internal static class SimpleJson
    {
        public static object Parse(string json)
        {
            if (string.IsNullOrEmpty(json))
            {
                return null;
            }
            int idx = 0;
            return ParseValue(json, ref idx);
        }

        private static void SkipWs(string s, ref int idx)
        {
            while (idx < s.Length)
            {
                char c = s[idx];
                if (c == ' ' || c == '\t' || c == '\r' || c == '\n')
                {
                    idx++;
                }
                else
                {
                    break;
                }
            }
        }

        private static object ParseValue(string s, ref int idx)
        {
            SkipWs(s, ref idx);
            if (idx >= s.Length) return null;
            char c = s[idx];
            if (c == '{') return ParseObject(s, ref idx);
            if (c == '[') return ParseArray(s, ref idx);
            if (c == '"') return ParseString(s, ref idx);
            if (c == 't' && s.Length - idx >= 4 && s.Substring(idx, 4) == "true") { idx += 4; return true; }
            if (c == 'f' && s.Length - idx >= 5 && s.Substring(idx, 5) == "false") { idx += 5; return false; }
            if (c == 'n' && s.Length - idx >= 4 && s.Substring(idx, 4) == "null") { idx += 4; return null; }
            return ParseNumber(s, ref idx);
        }

        private static Dictionary<string, object> ParseObject(string s, ref int idx)
        {
            Dictionary<string, object> dict = new Dictionary<string, object>();
            idx++; // '{'
            while (idx < s.Length)
            {
                SkipWs(s, ref idx);
                if (idx < s.Length && s[idx] == '}')
                {
                    idx++;
                    return dict;
                }
                if (idx >= s.Length || s[idx] != '"') return dict;
                string key = ParseString(s, ref idx);
                SkipWs(s, ref idx);
                if (idx < s.Length && s[idx] == ':') idx++;
                object val = ParseValue(s, ref idx);
                dict[key] = val;
                SkipWs(s, ref idx);
                if (idx < s.Length && s[idx] == ',')
                {
                    idx++;
                }
                else if (idx < s.Length && s[idx] == '}')
                {
                    idx++;
                    return dict;
                }
                else
                {
                    return dict;
                }
            }
            return dict;
        }

        private static List<object> ParseArray(string s, ref int idx)
        {
            List<object> list = new List<object>();
            idx++; // '['
            while (idx < s.Length)
            {
                SkipWs(s, ref idx);
                if (idx < s.Length && s[idx] == ']')
                {
                    idx++;
                    return list;
                }
                list.Add(ParseValue(s, ref idx));
                SkipWs(s, ref idx);
                if (idx < s.Length && s[idx] == ',')
                {
                    idx++;
                }
                else if (idx < s.Length && s[idx] == ']')
                {
                    idx++;
                    return list;
                }
                else
                {
                    return list;
                }
            }
            return list;
        }

        private static string ParseString(string s, ref int idx)
        {
            idx++; // '"'
            StringBuilder sb = new StringBuilder();
            while (idx < s.Length)
            {
                char c = s[idx++];
                if (c == '"') return sb.ToString();
                if (c == '\\' && idx < s.Length)
                {
                    char esc = s[idx++];
                    if (esc == '"' || esc == '\\' || esc == '/') sb.Append(esc);
                    else if (esc == 'b') sb.Append('\b');
                    else if (esc == 'f') sb.Append('\f');
                    else if (esc == 'n') sb.Append('\n');
                    else if (esc == 'r') sb.Append('\r');
                    else if (esc == 't') sb.Append('\t');
                    else if (esc == 'u' && idx + 4 <= s.Length)
                    {
                        int code;
                        if (int.TryParse(s.Substring(idx, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture, out code))
                        {
                            sb.Append((char)code);
                        }
                        idx += 4;
                    }
                    else sb.Append(esc);
                }
                else
                {
                    sb.Append(c);
                }
            }
            return sb.ToString();
        }

        private static object ParseNumber(string s, ref int idx)
        {
            int start = idx;
            while (idx < s.Length)
            {
                char c = s[idx];
                if ((c >= '0' && c <= '9') || c == '-' || c == '+' || c == '.' || c == 'e' || c == 'E')
                {
                    idx++;
                }
                else
                {
                    break;
                }
            }
            string numStr = s.Substring(start, idx - start);
            double d;
            if (double.TryParse(numStr, NumberStyles.Float, CultureInfo.InvariantCulture, out d))
            {
                return d;
            }
            return 0.0;
        }
    }

    internal static class WeatherService
    {
        static WeatherService()
        {
            try
            {
                ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072 | SecurityProtocolType.Tls;
            }
            catch
            {
            }
        }

        public static WeatherSnapshot LoadTodayCache(string dataDir)
        {
            if (string.IsNullOrEmpty(dataDir))
            {
                return null;
            }
            string cachePath = Path.Combine(dataDir, "weather-cache.txt");
            try
            {
                if (!File.Exists(cachePath))
                {
                    return null;
                }
                string[] lines = File.ReadAllLines(cachePath, Encoding.UTF8);
                Dictionary<string, string> map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
                for (int i = 0; i < lines.Length; i++)
                {
                    int eq = lines[i].IndexOf('=');
                    if (eq > 0)
                    {
                        map[lines[i].Substring(0, eq).Trim()] = lines[i].Substring(eq + 1).Trim();
                    }
                }

                string dateStr;
                DateTime dt;
                if (!map.TryGetValue("date", out dateStr)
                    || !DateTime.TryParseExact(dateStr, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out dt)
                    || dt.Date != DateTime.Today)
                {
                    return null;
                }

                WeatherSnapshot s = new WeatherSnapshot();
                s.Date = dt.Date;
                s.CityDisplay = GetMap(map, "city", "未设置");
                s.WeatherType = GetMap(map, "type", "晴");
                s.CurrentTemp = ParseNullableDouble(GetMap(map, "current", string.Empty));
                if (!TryParseDoubleInvariant(GetMap(map, "low", string.Empty), out s.TodayLow)) return null;
                if (!TryParseDoubleInvariant(GetMap(map, "high", string.Empty), out s.TodayHigh)) return null;

                double yLow, yHigh;
                if (TryParseDoubleInvariant(GetMap(map, "y_low", string.Empty), out yLow)
                    && TryParseDoubleInvariant(GetMap(map, "y_high", string.Empty), out yHigh))
                {
                    s.HasYesterday = true;
                    s.YesterdayLow = yLow;
                    s.YesterdayHigh = yHigh;
                    s.YesterdayType = GetMap(map, "y_type", string.Empty);
                }

                s.Humidity = ParseNullableInt(GetMap(map, "humidity", string.Empty));
                s.WindDir = GetMap(map, "wind_dir", string.Empty);
                s.WindLevelText = GetMap(map, "wind_level", string.Empty);
                int wl;
                s.WindMaxLevel = int.TryParse(GetMap(map, "wind_max", "0"), out wl) ? wl : 0;
                s.Aqi = ParseNullableInt(GetMap(map, "aqi", string.Empty));
                s.AirQuality = GetMap(map, "air_quality", string.Empty);
                s.Pm25 = ParseNullableDouble(GetMap(map, "pm25", string.Empty));
                s.SourceName = GetMap(map, "source", "cache");

                string fetchedStr = GetMap(map, "fetched_at", string.Empty);
                DateTime fetchedAt;
                if (DateTime.TryParseExact(fetchedStr, "o", CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out fetchedAt))
                {
                    s.FetchedAt = fetchedAt;
                }
                else
                {
                    s.FetchedAt = DateTime.Now;
                }
                s.IsFromCache = true;
                return s;
            }
            catch
            {
                return null;
            }
        }

        public static WeatherSnapshot FetchLive(WeatherConfig config, string dataDir)
        {
            if (config == null)
            {
                config = new WeatherConfig();
            }

            WeatherSnapshot snapshot = TryFetchItboy(config, dataDir);
            if (snapshot == null)
            {
                snapshot = TryFetchWttr(config, dataDir);
            }
            if (snapshot != null && !string.IsNullOrEmpty(dataDir))
            {
                SaveHistory(dataDir, snapshot);
                SaveCache(dataDir, snapshot);
            }
            return snapshot;
        }

        private static WeatherSnapshot TryFetchItboy(WeatherConfig config, string dataDir)
        {
            try
            {
                string url = "http://t.weather.itboy.net/api/weather/city/" + Uri.EscapeDataString(config.CityCode);
                string json = HttpGetString(url, 5000);
                if (string.IsNullOrEmpty(json))
                {
                    return null;
                }

                Dictionary<string, object> root = SimpleJson.Parse(json) as Dictionary<string, object>;
                if (root == null)
                {
                    return null;
                }
                int status;
                if (!TryGetInt(root, "status", out status) || status != 200)
                {
                    return null;
                }

                Dictionary<string, object> cityInfo = GetDict(root, "cityInfo");
                Dictionary<string, object> data = GetDict(root, "data");
                if (data == null)
                {
                    return null;
                }

                object[] forecast = GetArray(data, "forecast");
                if (forecast == null || forecast.Length == 0)
                {
                    return null;
                }

                string todayKey = DateTime.Today.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                Dictionary<string, object> todayObj = null;
                for (int i = 0; i < forecast.Length; i++)
                {
                    Dictionary<string, object> item = forecast[i] as Dictionary<string, object>;
                    if (item != null && string.Equals(GetString(item, "ymd"), todayKey, StringComparison.Ordinal))
                    {
                        todayObj = item;
                        break;
                    }
                }
                if (todayObj == null)
                {
                    todayObj = forecast[0] as Dictionary<string, object>;
                }
                if (todayObj == null)
                {
                    return null;
                }

                double todayLow;
                double todayHigh;
                if (!TryExtractNumber(GetString(todayObj, "low"), out todayLow)
                    || !TryExtractNumber(GetString(todayObj, "high"), out todayHigh))
                {
                    return null;
                }

                WeatherSnapshot s = new WeatherSnapshot();
                s.Date = DateTime.Today;
                s.TodayLow = Math.Min(todayLow, todayHigh);
                s.TodayHigh = Math.Max(todayLow, todayHigh);
                s.WeatherType = GetString(todayObj, "type");
                if (string.IsNullOrEmpty(s.WeatherType)) s.WeatherType = "晴";

                s.WindDir = GetString(todayObj, "fx");
                s.WindLevelText = GetString(todayObj, "fl");
                s.WindMaxLevel = ParseWindMaxLevel(s.WindLevelText);

                double curTemp;
                if (TryExtractNumber(GetString(data, "wendu"), out curTemp))
                {
                    s.CurrentTemp = curTemp;
                }

                double hum;
                if (TryExtractNumber(GetString(data, "shidu"), out hum))
                {
                    s.Humidity = (int)Math.Round(hum);
                }

                int aqiVal;
                if (TryGetInt(todayObj, "aqi", out aqiVal))
                {
                    s.Aqi = aqiVal;
                }
                s.AirQuality = GetString(data, "quality");

                double pm25Val;
                if (TryGetDouble(data, "pm25", out pm25Val))
                {
                    s.Pm25 = pm25Val;
                }

                if (config.HasCustomCityName)
                {
                    s.CityDisplay = config.CityName;
                }
                else
                {
                    string city = TrimRegionSuffix(GetString(cityInfo, "city"));
                    string parent = TrimRegionSuffix(GetString(cityInfo, "parent"));
                    if (!string.IsNullOrEmpty(parent) && !string.IsNullOrEmpty(city) && !string.Equals(parent, city, StringComparison.Ordinal))
                    {
                        s.CityDisplay = parent + "·" + city;
                    }
                    else if (!string.IsNullOrEmpty(city))
                    {
                        s.CityDisplay = city;
                    }
                    else
                    {
                        s.CityDisplay = config.CityName;
                    }
                }

                Dictionary<string, object> yest = GetDict(data, "yesterday");
                double yLow, yHigh;
                if (yest != null
                    && TryExtractNumber(GetString(yest, "low"), out yLow)
                    && TryExtractNumber(GetString(yest, "high"), out yHigh))
                {
                    s.HasYesterday = true;
                    s.YesterdayLow = Math.Min(yLow, yHigh);
                    s.YesterdayHigh = Math.Max(yLow, yHigh);
                    s.YesterdayType = GetString(yest, "type");
                }
                else
                {
                    TryFillYesterdayFromHistory(dataDir, s);
                }

                s.FetchedAt = DateTime.Now;
                s.IsFromCache = false;
                s.SourceName = "itboy";
                return s;
            }
            catch
            {
                return null;
            }
        }

        private static WeatherSnapshot TryFetchWttr(WeatherConfig config, string dataDir)
        {
            try
            {
                string url = "https://wttr.in/" + config.Lat + "," + config.Lon + "?format=j1&lang=zh-cn";
                string json = HttpGetString(url, 6000);
                if (string.IsNullOrEmpty(json))
                {
                    return null;
                }

                Dictionary<string, object> root = SimpleJson.Parse(json) as Dictionary<string, object>;
                if (root == null)
                {
                    return null;
                }

                object[] currentArr = GetArray(root, "current_condition");
                object[] weatherArr = GetArray(root, "weather");
                if (weatherArr == null || weatherArr.Length == 0)
                {
                    return null;
                }

                Dictionary<string, object> day0 = weatherArr[0] as Dictionary<string, object>;
                if (day0 == null)
                {
                    return null;
                }

                double tLow, tHigh;
                if (!TryExtractNumber(GetString(day0, "mintempC"), out tLow)
                    || !TryExtractNumber(GetString(day0, "maxtempC"), out tHigh))
                {
                    return null;
                }

                WeatherSnapshot s = new WeatherSnapshot();
                s.Date = DateTime.Today;
                s.CityDisplay = config.CityName;
                s.TodayLow = Math.Min(tLow, tHigh);
                s.TodayHigh = Math.Max(tLow, tHigh);

                if (currentArr != null && currentArr.Length > 0)
                {
                    Dictionary<string, object> cur = currentArr[0] as Dictionary<string, object>;
                    if (cur != null)
                    {
                        double ct;
                        if (TryExtractNumber(GetString(cur, "temp_C"), out ct)) s.CurrentTemp = ct;
                        double hum;
                        if (TryExtractNumber(GetString(cur, "humidity"), out hum)) s.Humidity = (int)Math.Round(hum);

                        double windKmph;
                        if (TryExtractNumber(GetString(cur, "windspeedKmph"), out windKmph))
                        {
                            s.WindMaxLevel = KmphToBeaufort(windKmph);
                            s.WindLevelText = s.WindMaxLevel.ToString(CultureInfo.InvariantCulture) + "级";
                        }

                        string desc = ReadWttrDesc(cur);
                        s.WeatherType = NormalizeWttrDesc(desc);
                    }
                }
                if (string.IsNullOrEmpty(s.WeatherType))
                {
                    s.WeatherType = "多云";
                }

                TryFillYesterdayFromHistory(dataDir, s);
                s.FetchedAt = DateTime.Now;
                s.IsFromCache = false;
                s.SourceName = "wttr";
                return s;
            }
            catch
            {
                return null;
            }
        }

        private static string ReadWttrDesc(Dictionary<string, object> cur)
        {
            object[] zh = GetArray(cur, "lang_zh-cn");
            if (zh != null && zh.Length > 0)
            {
                Dictionary<string, object> d = zh[0] as Dictionary<string, object>;
                string v = GetString(d, "value");
                if (!string.IsNullOrEmpty(v)) return v;
            }
            object[] en = GetArray(cur, "weatherDesc");
            if (en != null && en.Length > 0)
            {
                Dictionary<string, object> d = en[0] as Dictionary<string, object>;
                string v = GetString(d, "value");
                if (!string.IsNullOrEmpty(v)) return v;
            }
            return string.Empty;
        }

        private static string NormalizeWttrDesc(string raw)
        {
            if (string.IsNullOrEmpty(raw)) return "多云";
            string lower = raw.ToLowerInvariant();
            if (lower.Contains("thunder") || raw.Contains("雷")) return "雷阵雨";
            if (lower.Contains("sleet") || raw.Contains("雨夹雪") || raw.Contains("冻雨")) return "雨夹雪";
            if (lower.Contains("heavy snow") || raw.Contains("暴雪") || raw.Contains("大雪")) return "大雪";
            if (lower.Contains("snow") || raw.Contains("雪")) return "小雪";
            if (lower.Contains("heavy rain") || raw.Contains("暴雨") || raw.Contains("大雨")) return "大雨";
            if (lower.Contains("rain") || lower.Contains("drizzle") || lower.Contains("shower") || raw.Contains("雨")) return "小雨";
            if (lower.Contains("fog") || lower.Contains("mist") || raw.Contains("雾")) return "雾";
            if (lower.Contains("haze") || lower.Contains("smoke") || lower.Contains("dust") || raw.Contains("霾") || raw.Contains("沙")) return "霾";
            if (lower.Contains("overcast") || raw.Contains("阴")) return "阴";
            if (lower.Contains("cloud") || lower.Contains("云")) return "多云";
            if (lower.Contains("sunny") || lower.Contains("clear") || raw.Contains("晴")) return "晴";
            return raw;
        }

        private static int KmphToBeaufort(double kmph)
        {
            if (kmph < 1) return 0;
            if (kmph <= 5) return 1;
            if (kmph <= 11) return 2;
            if (kmph <= 19) return 3;
            if (kmph <= 28) return 4;
            if (kmph <= 38) return 5;
            if (kmph <= 49) return 6;
            if (kmph <= 61) return 7;
            if (kmph <= 74) return 8;
            return 9;
        }

        private static int ParseWindMaxLevel(string fl)
        {
            if (string.IsNullOrEmpty(fl)) return 0;
            int maxVal = 0;
            int cur = 0;
            bool inDigits = false;
            for (int i = 0; i < fl.Length; i++)
            {
                char ch = fl[i];
                if (ch >= '0' && ch <= '9')
                {
                    cur = cur * 10 + (ch - '0');
                    inDigits = true;
                }
                else if (inDigits)
                {
                    if (cur > maxVal) maxVal = cur;
                    cur = 0;
                    inDigits = false;
                }
            }
            if (inDigits && cur > maxVal) maxVal = cur;
            if (fl.Contains("<") && maxVal == 3)
            {
                return 2;
            }
            return maxVal;
        }

        private static string TrimRegionSuffix(string name)
        {
            if (string.IsNullOrEmpty(name)) return string.Empty;
            string s = name.Trim();
            if (s.Length > 2 && (s.EndsWith("市", StringComparison.Ordinal) || s.EndsWith("区", StringComparison.Ordinal) || s.EndsWith("县", StringComparison.Ordinal)))
            {
                return s.Substring(0, s.Length - 1);
            }
            return s;
        }

        private static string HttpGetString(string url, int timeoutMs)
        {
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "GET";
            req.Timeout = timeoutMs;
            req.ReadWriteTimeout = timeoutMs;
            req.UserAgent = "DailyWeight/0.0.0.3";
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (Stream stream = resp.GetResponseStream())
            {
                if (stream == null) return null;
                using (StreamReader reader = new StreamReader(stream, Encoding.UTF8))
                {
                    return reader.ReadToEnd();
                }
            }
        }

        private static void TryFillYesterdayFromHistory(string dataDir, WeatherSnapshot s)
        {
            if (string.IsNullOrEmpty(dataDir)) return;
            string path = Path.Combine(dataDir, "weather-history.csv");
            try
            {
                if (!File.Exists(path)) return;
                string yestKey = DateTime.Today.AddDays(-1).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                string[] lines = File.ReadAllLines(path, Encoding.UTF8);
                for (int i = lines.Length - 1; i >= 0; i--)
                {
                    string line = lines[i].Trim();
                    if (!line.StartsWith(yestKey + ",", StringComparison.Ordinal)) continue;
                    string[] parts = line.Split(',');
                    double yLow, yHigh;
                    if (parts.Length >= 4
                        && TryParseDoubleInvariant(parts[1], out yLow)
                        && TryParseDoubleInvariant(parts[2], out yHigh))
                    {
                        s.HasYesterday = true;
                        s.YesterdayLow = yLow;
                        s.YesterdayHigh = yHigh;
                        s.YesterdayType = parts[3];
                        return;
                    }
                }
            }
            catch
            {
            }
        }

        private static void SaveHistory(string dataDir, WeatherSnapshot s)
        {
            string path = Path.Combine(dataDir, "weather-history.csv");
            try
            {
                Directory.CreateDirectory(dataDir);
                SortedDictionary<string, string> rows = new SortedDictionary<string, string>(StringComparer.Ordinal);
                if (File.Exists(path))
                {
                    string[] existing = File.ReadAllLines(path, Encoding.UTF8);
                    for (int i = 0; i < existing.Length; i++)
                    {
                        string line = existing[i].Trim();
                        if (line.Length == 0 || line.StartsWith("date,", StringComparison.OrdinalIgnoreCase)) continue;
                        int comma = line.IndexOf(',');
                        if (comma > 0)
                        {
                            rows[line.Substring(0, comma).Trim()] = line;
                        }
                    }
                }

                if (s.HasYesterday)
                {
                    string yKey = s.Date.AddDays(-1).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                    rows[yKey] = yKey + ","
                        + s.YesterdayLow.ToString("0.#", CultureInfo.InvariantCulture) + ","
                        + s.YesterdayHigh.ToString("0.#", CultureInfo.InvariantCulture) + ","
                        + (s.YesterdayType ?? string.Empty).Replace(',', ' ') + ",";
                }

                string tKey = s.Date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                rows[tKey] = tKey + ","
                    + s.TodayLow.ToString("0.#", CultureInfo.InvariantCulture) + ","
                    + s.TodayHigh.ToString("0.#", CultureInfo.InvariantCulture) + ","
                    + (s.WeatherType ?? string.Empty).Replace(',', ' ') + ","
                    + (s.CurrentTemp.HasValue ? s.CurrentTemp.Value.ToString("0.#", CultureInfo.InvariantCulture) : string.Empty);

                StringBuilder sb = new StringBuilder();
                sb.AppendLine("date,low,high,type,current");
                foreach (KeyValuePair<string, string> kv in rows)
                {
                    sb.AppendLine(kv.Value);
                }
                WriteFileAtomic(path, sb.ToString());
            }
            catch
            {
            }
        }

        private static void SaveCache(string dataDir, WeatherSnapshot s)
        {
            string path = Path.Combine(dataDir, "weather-cache.txt");
            try
            {
                Directory.CreateDirectory(dataDir);
                StringBuilder sb = new StringBuilder();
                sb.AppendLine("date=" + s.Date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture));
                sb.AppendLine("city=" + SanitizeLine(s.CityDisplay));
                sb.AppendLine("type=" + SanitizeLine(s.WeatherType));
                sb.AppendLine("current=" + (s.CurrentTemp.HasValue ? s.CurrentTemp.Value.ToString("0.#", CultureInfo.InvariantCulture) : string.Empty));
                sb.AppendLine("low=" + s.TodayLow.ToString("0.#", CultureInfo.InvariantCulture));
                sb.AppendLine("high=" + s.TodayHigh.ToString("0.#", CultureInfo.InvariantCulture));
                if (s.HasYesterday)
                {
                    sb.AppendLine("y_low=" + s.YesterdayLow.ToString("0.#", CultureInfo.InvariantCulture));
                    sb.AppendLine("y_high=" + s.YesterdayHigh.ToString("0.#", CultureInfo.InvariantCulture));
                    sb.AppendLine("y_type=" + SanitizeLine(s.YesterdayType));
                }
                sb.AppendLine("humidity=" + (s.Humidity.HasValue ? s.Humidity.Value.ToString(CultureInfo.InvariantCulture) : string.Empty));
                sb.AppendLine("wind_dir=" + SanitizeLine(s.WindDir));
                sb.AppendLine("wind_level=" + SanitizeLine(s.WindLevelText));
                sb.AppendLine("wind_max=" + s.WindMaxLevel.ToString(CultureInfo.InvariantCulture));
                sb.AppendLine("aqi=" + (s.Aqi.HasValue ? s.Aqi.Value.ToString(CultureInfo.InvariantCulture) : string.Empty));
                sb.AppendLine("air_quality=" + SanitizeLine(s.AirQuality));
                sb.AppendLine("pm25=" + (s.Pm25.HasValue ? s.Pm25.Value.ToString("0.#", CultureInfo.InvariantCulture) : string.Empty));
                sb.AppendLine("fetched_at=" + s.FetchedAt.ToString("o", CultureInfo.InvariantCulture));
                sb.AppendLine("source=" + SanitizeLine(s.SourceName));
                WriteFileAtomic(path, sb.ToString());
            }
            catch
            {
            }
        }

        private static string SanitizeLine(string s)
        {
            if (string.IsNullOrEmpty(s)) return string.Empty;
            return s.Replace('\r', ' ').Replace('\n', ' ').Trim();
        }

        private static void WriteFileAtomic(string targetPath, string content)
        {
            string dir = Path.GetDirectoryName(targetPath);
            string tmp = Path.Combine(dir, Path.GetFileName(targetPath) + "." + Guid.NewGuid().ToString("N") + ".tmp");
            try
            {
                using (FileStream fs = File.Open(tmp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                using (StreamWriter writer = new StreamWriter(fs, new UTF8Encoding(false)))
                {
                    writer.Write(content);
                    writer.Flush();
                    fs.Flush(true);
                }
                if (File.Exists(targetPath))
                {
                    File.Replace(tmp, targetPath, null);
                }
                else
                {
                    File.Move(tmp, targetPath);
                }
            }
            finally
            {
                if (File.Exists(tmp))
                {
                    File.Delete(tmp);
                }
            }
        }

        private static Dictionary<string, object> GetDict(Dictionary<string, object> parent, string key)
        {
            if (parent == null) return null;
            object val;
            if (parent.TryGetValue(key, out val))
            {
                return val as Dictionary<string, object>;
            }
            return null;
        }

        private static object[] GetArray(Dictionary<string, object> parent, string key)
        {
            if (parent == null) return null;
            object val;
            if (!parent.TryGetValue(key, out val) || val == null) return null;
            object[] arr = val as object[];
            if (arr != null) return arr;
            List<object> list = val as List<object>;
            if (list != null) return list.ToArray();
            return null;
        }

        private static string GetString(Dictionary<string, object> parent, string key)
        {
            if (parent == null) return string.Empty;
            object val;
            if (!parent.TryGetValue(key, out val) || val == null) return string.Empty;
            return Convert.ToString(val, CultureInfo.InvariantCulture) ?? string.Empty;
        }

        private static bool TryGetInt(Dictionary<string, object> parent, string key, out int result)
        {
            result = 0;
            if (parent == null) return false;
            object val;
            if (!parent.TryGetValue(key, out val) || val == null) return false;
            try
            {
                result = Convert.ToInt32(val, CultureInfo.InvariantCulture);
                return true;
            }
            catch
            {
                return int.TryParse(Convert.ToString(val, CultureInfo.InvariantCulture), NumberStyles.Integer, CultureInfo.InvariantCulture, out result);
            }
        }

        private static bool TryGetDouble(Dictionary<string, object> parent, string key, out double result)
        {
            result = 0;
            if (parent == null) return false;
            object val;
            if (!parent.TryGetValue(key, out val) || val == null) return false;
            try
            {
                result = Convert.ToDouble(val, CultureInfo.InvariantCulture);
                return true;
            }
            catch
            {
                return double.TryParse(Convert.ToString(val, CultureInfo.InvariantCulture), NumberStyles.Float, CultureInfo.InvariantCulture, out result);
            }
        }

        internal static bool TryExtractNumber(string text, out double value)
        {
            value = 0;
            if (string.IsNullOrEmpty(text)) return false;
            StringBuilder sb = new StringBuilder();
            bool started = false;
            bool hasDot = false;
            for (int i = 0; i < text.Length; i++)
            {
                char ch = text[i];
                if (!started)
                {
                    if ((ch >= '0' && ch <= '9') || ch == '-')
                    {
                        sb.Append(ch);
                        started = true;
                    }
                }
                else
                {
                    if (ch >= '0' && ch <= '9')
                    {
                        sb.Append(ch);
                    }
                    else if (ch == '.' && !hasDot)
                    {
                        sb.Append(ch);
                        hasDot = true;
                    }
                    else
                    {
                        break;
                    }
                }
            }
            if (sb.Length == 0 || (sb.Length == 1 && sb[0] == '-')) return false;
            return double.TryParse(sb.ToString(), NumberStyles.Float, CultureInfo.InvariantCulture, out value);
        }

        private static string GetMap(Dictionary<string, string> map, string key, string fallback)
        {
            string v;
            return map.TryGetValue(key, out v) && !string.IsNullOrEmpty(v) ? v : fallback;
        }

        private static bool TryParseDoubleInvariant(string text, out double val)
        {
            return double.TryParse(text, NumberStyles.Float, CultureInfo.InvariantCulture, out val);
        }

        private static double? ParseNullableDouble(string text)
        {
            double v;
            if (!string.IsNullOrEmpty(text) && double.TryParse(text, NumberStyles.Float, CultureInfo.InvariantCulture, out v))
            {
                return v;
            }
            return null;
        }

        private static int? ParseNullableInt(string text)
        {
            int v;
            if (!string.IsNullOrEmpty(text) && int.TryParse(text, NumberStyles.Integer, CultureInfo.InvariantCulture, out v))
            {
                return v;
            }
            return null;
        }
    }

    internal sealed class WeatherBriefPanel : Control
    {
        private static readonly Color CardBg = Color.White;
        private static readonly Color CardBorder = Color.FromArgb(0xDC, 0xE3, 0xF0);
        private static readonly Color DividerColor = Color.FromArgb(0xE8, 0xED, 0xF5);
        private static readonly Color Ink = Color.FromArgb(0x1A, 0x1F, 0x2F);
        private static readonly Color MutedInk = Color.FromArgb(0x54, 0x60, 0x79);
        private static readonly Color AxisInk = Color.FromArgb(0x7C, 0x88, 0x9E);
        private static readonly Color Accent = Color.FromArgb(0x32, 0x49, 0xA4);

        private readonly float scale;
        private WeatherSnapshot snapshot;
        private WeatherAdvice advice;
        private bool isLoading;
        private bool hasError;
        private RectangleF refreshButtonRect;
        private bool hoverRefresh;

        public event EventHandler RefreshRequested;

        public WeatherBriefPanel(float scale)
        {
            this.scale = scale;
            SetStyle(
                ControlStyles.OptimizedDoubleBuffer |
                ControlStyles.AllPaintingInWmPaint |
                ControlStyles.UserPaint |
                ControlStyles.ResizeRedraw,
                true);
            BackColor = Color.FromArgb(0xF5, 0xF7, 0xFB);
            TabStop = false;
        }

        public void SetLoading(bool loading)
        {
            isLoading = loading;
            if (loading)
            {
                hasError = false;
            }
            Invalidate();
        }

        public void SetSnapshot(WeatherSnapshot snap)
        {
            snapshot = snap;
            advice = snap != null ? WeatherAdvisor.Analyze(snap) : null;
            isLoading = false;
            hasError = snap == null;
            Invalidate();
        }

        public void SetError()
        {
            isLoading = false;
            hasError = true;
            Invalidate();
        }

        private float S(float v)
        {
            return v * scale;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            bool hit = refreshButtonRect.Contains(e.Location);
            Cursor = hit ? Cursors.Hand : Cursors.Default;
            if (hit != hoverRefresh)
            {
                hoverRefresh = hit;
                Invalidate();
            }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (hoverRefresh)
            {
                hoverRefresh = false;
                Cursor = Cursors.Default;
                Invalidate();
            }
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left && refreshButtonRect.Contains(e.Location) && !isLoading)
            {
                EventHandler handler = RefreshRequested;
                if (handler != null)
                {
                    handler(this, EventArgs.Empty);
                }
            }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;

            RectangleF cardRect = new RectangleF(0.5f, 0.5f, Math.Max(1f, Width - 1.5f), Math.Max(1f, Height - 1.5f));
            using (GraphicsPath cardPath = CreateRoundedRectPath(cardRect, S(12f)))
            using (SolidBrush bgBrush = new SolidBrush(CardBg))
            using (Pen borderPen = new Pen(CardBorder, 1f))
            {
                g.FillPath(bgBrush, cardPath);
                g.DrawPath(borderPen, cardPath);
            }

            float padX = S(18f);
            float padY = S(12f);

            // 右上角刷新按钮（先排版以确定右侧文本可用边界）
            string btnText = isLoading ? "获取中…" : (snapshot == null && hasError ? "重试" : "刷新");
            using (Font btnFont = new Font("Microsoft YaHei UI", 8.2f))
            {
                SizeF btnSz = g.MeasureString(btnText, btnFont);
                float bw = Math.Max(S(46f), (float)Math.Ceiling(btnSz.Width) + S(16f));
                float bh = S(22f);
                refreshButtonRect = new RectangleF(Width - padX - bw, padY, bw, bh);

                Color btnBg = hoverRefresh ? Color.FromArgb(0xE8, 0xEE, 0xFA) : Color.FromArgb(0xF3, 0xF5, 0xFA);
                Color btnInk = hoverRefresh ? Accent : MutedInk;
                using (GraphicsPath bp = CreateRoundedRectPath(refreshButtonRect, S(6f)))
                using (SolidBrush bBrush = new SolidBrush(btnBg))
                using (SolidBrush tBrush = new SolidBrush(btnInk))
                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    g.FillPath(bBrush, bp);
                    g.DrawString(btnText, btnFont, tBrush, refreshButtonRect, sf);
                }
            }

            // 暂无天气数据：加载态或离线兜底态
            if (snapshot == null || advice == null)
            {
                DrawWeatherIcon(g, WeatherClimateKind.PartlyCloudy, new RectangleF(padX, (Height - S(42f)) * 0.5f, S(42f), S(42f)), true);
                float tx = padX + S(54f);
                string title = hasError ? "暂未获取到今日天气" : "正在获取今日天气…";
                string sub = hasError
                    ? "请检查网络后点击右上角“重试”，不影响正常记录体重"
                    : "稍候片刻，获取到后将自动显示昨日冷暖对比与穿衣建议";
                using (Font f1 = new Font("Microsoft YaHei UI", 11.5f, FontStyle.Bold))
                using (Font f2 = new Font("Microsoft YaHei UI", 9.0f))
                using (SolidBrush b1 = new SolidBrush(Ink))
                using (SolidBrush b2 = new SolidBrush(MutedInk))
                {
                    g.DrawString(title, f1, b1, tx, S(34f));
                    g.DrawString(sub, f2, b2, new RectangleF(tx, S(62f), Width - tx - padX, S(24f)));
                }
                return;
            }

            float leftColWidth = Math.Min(S(246f), Width * 0.36f);
            float dividerX = padX + leftColWidth;

            // 左侧区：矢量天气图标 + 温度区间 + 实时温度胶囊 + 天气地点 + 细节指标
            float iconSize = S(42f);
            RectangleF iconRect = new RectangleF(padX, S(16f), iconSize, iconSize);
            DrawWeatherIcon(g, advice.ClimateKind, iconRect, false);

            float infoX = padX + iconSize + S(12f);
            string rangeStr = Math.Round(snapshot.TodayLow).ToString("0", CultureInfo.InvariantCulture)
                + "° ~ "
                + Math.Round(snapshot.TodayHigh).ToString("0", CultureInfo.InvariantCulture) + "°";

            float curTempEndX = infoX;
            using (Font tempFont = new Font("Microsoft YaHei UI", 16.5f, FontStyle.Bold))
            using (SolidBrush inkBrush = new SolidBrush(Ink))
            {
                g.DrawString(rangeStr, tempFont, inkBrush, infoX, S(12f), StringFormat.GenericTypographic);
                SizeF tSz = g.MeasureString(rangeStr, tempFont, 400, StringFormat.GenericTypographic);
                curTempEndX = infoX + tSz.Width + S(8f);
            }

            if (snapshot.CurrentTemp.HasValue)
            {
                string curStr = "现" + snapshot.CurrentTemp.Value.ToString("0.#", CultureInfo.InvariantCulture) + "°";
                using (Font curFont = new Font("Microsoft YaHei UI", 8.0f, FontStyle.Bold))
                {
                    SizeF cSz = g.MeasureString(curStr, curFont);
                    float cw = cSz.Width + S(10f);
                    if (curTempEndX + cw < dividerX - S(8f))
                    {
                        RectangleF cRect = new RectangleF(curTempEndX, S(16f), cw, S(20f));
                        using (GraphicsPath cp = CreateRoundedRectPath(cRect, S(5f)))
                        using (SolidBrush cBg = new SolidBrush(Color.FromArgb(0xEE, 0xF2, 0xFA)))
                        using (SolidBrush cInk = new SolidBrush(Accent))
                        using (StringFormat sf = new StringFormat())
                        {
                            sf.Alignment = StringAlignment.Center;
                            sf.LineAlignment = StringAlignment.Center;
                            g.FillPath(cBg, cp);
                            g.DrawString(curStr, curFont, cInk, cRect, sf);
                        }
                    }
                }
            }

            string cityWeather = snapshot.WeatherType + " · " + snapshot.CityDisplay;
            using (Font cwFont = new Font("Microsoft YaHei UI", 9.5f, FontStyle.Bold))
            using (SolidBrush cwBrush = new SolidBrush(GetClimateAccentColor(advice.ClimateKind)))
            using (StringFormat sf = new StringFormat())
            {
                sf.Trimming = StringTrimming.EllipsisCharacter;
                sf.FormatFlags = StringFormatFlags.NoWrap;
                g.DrawString(cityWeather, cwFont, cwBrush, new RectangleF(infoX, S(44f), dividerX - infoX - S(10f), S(20f)), sf);
            }

            string metrics = BuildMetricsLine(snapshot);
            using (Font mFont = new Font("Microsoft YaHei UI", 8.2f))
            using (SolidBrush mBrush = new SolidBrush(AxisInk))
            using (StringFormat sf = new StringFormat())
            {
                sf.Trimming = StringTrimming.EllipsisCharacter;
                sf.FormatFlags = StringFormatFlags.NoWrap;
                g.DrawString(metrics, mFont, mBrush, new RectangleF(padX, S(78f), leftColWidth - S(10f), S(22f)), sf);
            }

            // 竖向分隔线
            using (Pen divPen = new Pen(DividerColor, 1f))
            {
                g.DrawLine(divPen, dividerX, S(16f), dividerX, Height - S(16f));
            }

            // 右侧区：第1行冷暖对比胶囊 + 第2行穿衣建议 + 第3行气候提醒
            float rightX = dividerX + S(16f);
            float rightW = Width - rightX - padX;

            // 第 1 行：冷暖对比胶囊（右边界避开刷新按钮）
            Color badgeBg;
            Color badgeInk;
            GetCompareColors(advice.CompareKind, out badgeBg, out badgeInk);
            float maxBadgeW = Math.Max(S(80f), refreshButtonRect.Left - rightX - S(8f));
            using (Font badgeFont = new Font("Microsoft YaHei UI", 8.8f, FontStyle.Bold))
            {
                SizeF bSz = g.MeasureString(advice.CompareBadgeText, badgeFont);
                float bw = Math.Min(maxBadgeW, (float)Math.Ceiling(bSz.Width) + S(16f));
                RectangleF badgeRect = new RectangleF(rightX, padY, bw, S(23f));
                using (GraphicsPath bp = CreateRoundedRectPath(badgeRect, S(6f)))
                using (SolidBrush bb = new SolidBrush(badgeBg))
                using (SolidBrush bt = new SolidBrush(badgeInk))
                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    sf.Trimming = StringTrimming.EllipsisCharacter;
                    sf.FormatFlags = StringFormatFlags.NoWrap;
                    g.FillPath(bb, bp);
                    g.DrawString(advice.CompareBadgeText, badgeFont, bt, new RectangleF(badgeRect.X + S(6f), badgeRect.Y, badgeRect.Width - S(12f), badgeRect.Height), sf);
                }
            }

            // 第 2 行：穿衣建议
            float row2Y = S(42f);
            float tagW = DrawTagPill(g, "穿衣", rightX, row2Y + S(1f), Color.FromArgb(0xEC, 0xF0, 0xFA), Accent);
            float clothTextX = rightX + tagW + S(8f);
            float clothTextW = Math.Max(S(60f), rightW - tagW - S(8f));
            float row2UsedHeight = S(22f);
            using (Font clothFont = new Font("Microsoft YaHei UI", 9.3f, FontStyle.Bold))
            using (SolidBrush clothBrush = new SolidBrush(Ink))
            using (StringFormat sf = new StringFormat())
            {
                sf.Trimming = StringTrimming.EllipsisCharacter;
                RectangleF clothRect = new RectangleF(clothTextX, row2Y, clothTextW, S(40f));
                g.DrawString(advice.ClothingMain, clothFont, clothBrush, clothRect, sf);
                SizeF measured = g.MeasureString(advice.ClothingMain, clothFont, (int)Math.Floor(clothTextW), sf);
                row2UsedHeight = Math.Min(S(38f), Math.Max(S(20f), measured.Height));
            }

            // 第 3 行：气候附加提醒
            float row3Y = Math.Max(S(68f), row2Y + row2UsedHeight + S(5f));
            Color tipTagBg = advice.IsAlertTip ? Color.FromArgb(0xFF, 0xF0, 0xE5) : Color.FromArgb(0xE8, 0xF5, 0xF1);
            Color tipTagInk = advice.IsAlertTip ? Color.FromArgb(0xC2, 0x57, 0x1A) : Color.FromArgb(0x1F, 0x7A, 0x63);
            Color tipTextColor = advice.IsAlertTip ? Color.FromArgb(0x9A, 0x43, 0x12) : MutedInk;

            float tipTagW = DrawTagPill(g, "提示", rightX, row3Y + S(1f), tipTagBg, tipTagInk);
            float tipTextX = rightX + tipTagW + S(8f);
            float tipTextW = Math.Max(S(60f), rightW - tipTagW - S(8f));
            float tipAvailH = Math.Max(S(18f), Height - row3Y - S(8f));
            using (Font tipFont = new Font("Microsoft YaHei UI", 8.5f))
            using (SolidBrush tipBrush = new SolidBrush(tipTextColor))
            using (StringFormat sf = new StringFormat())
            {
                sf.Trimming = StringTrimming.EllipsisCharacter;
                g.DrawString(advice.ClimateTips, tipFont, tipBrush, new RectangleF(tipTextX, row3Y, tipTextW, tipAvailH), sf);
            }
        }

        private float DrawTagPill(Graphics g, string label, float x, float y, Color bg, Color fg)
        {
            using (Font f = new Font("Microsoft YaHei UI", 7.8f, FontStyle.Bold))
            {
                SizeF sz = g.MeasureString(label, f);
                float w = (float)Math.Ceiling(sz.Width) + S(10f);
                float h = S(18f);
                RectangleF r = new RectangleF(x, y, w, h);
                using (GraphicsPath p = CreateRoundedRectPath(r, S(4f)))
                using (SolidBrush bb = new SolidBrush(bg))
                using (SolidBrush tb = new SolidBrush(fg))
                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    g.FillPath(bb, p);
                    g.DrawString(label, f, tb, r, sf);
                }
                return w;
            }
        }

        private static string BuildMetricsLine(WeatherSnapshot s)
        {
            List<string> parts = new List<string>();
            string wind = (s.WindDir ?? string.Empty) + (s.WindLevelText ?? string.Empty);
            if (!string.IsNullOrEmpty(wind)) parts.Add(wind);
            if (s.Humidity.HasValue) parts.Add("湿度" + s.Humidity.Value.ToString(CultureInfo.InvariantCulture) + "%");
            if (!string.IsNullOrEmpty(s.AirQuality)) parts.Add("空气" + s.AirQuality);
            else if (s.Aqi.HasValue) parts.Add("AQI " + s.Aqi.Value.ToString(CultureInfo.InvariantCulture));
            if (parts.Count == 0) return "已更新今日气象信息";
            return string.Join(" · ", parts.ToArray());
        }

        private static Color GetClimateAccentColor(WeatherClimateKind kind)
        {
            switch (kind)
            {
                case WeatherClimateKind.Sunny: return Color.FromArgb(0xC9, 0x6A, 0x16);
                case WeatherClimateKind.Thunderstorm:
                case WeatherClimateKind.HeavyRain: return Color.FromArgb(0x2B, 0x57, 0xB8);
                case WeatherClimateKind.LightRain: return Color.FromArgb(0x3B, 0x6D, 0xC6);
                case WeatherClimateKind.Sleet:
                case WeatherClimateKind.Snow: return Color.FromArgb(0x2F, 0x7A, 0xB5);
                case WeatherClimateKind.HazeDust: return Color.FromArgb(0xA6, 0x6A, 0x26);
                default: return Accent;
            }
        }

        private static void GetCompareColors(TempCompareKind kind, out Color bg, out Color fg)
        {
            switch (kind)
            {
                case TempCompareKind.MuchColder:
                    bg = Color.FromArgb(0xE1, 0xEE, 0xFE);
                    fg = Color.FromArgb(0x1D, 0x4E, 0xD8);
                    return;
                case TempCompareKind.SlightlyColder:
                    bg = Color.FromArgb(0xEB, 0xF3, 0xFC);
                    fg = Color.FromArgb(0x25, 0x63, 0xEB);
                    return;
                case TempCompareKind.MuchWarmer:
                    bg = Color.FromArgb(0xFF, 0xEC, 0xE2);
                    fg = Color.FromArgb(0xC2, 0x41, 0x0C);
                    return;
                case TempCompareKind.SlightlyWarmer:
                    bg = Color.FromArgb(0xFF, 0xF3, 0xE6);
                    fg = Color.FromArgb(0xD9, 0x65, 0x15);
                    return;
                case TempCompareKind.SplitCoolMorning:
                case TempCompareKind.SplitCoolNoon:
                    bg = Color.FromArgb(0xEE, 0xF0, 0xFC);
                    fg = Color.FromArgb(0x32, 0x49, 0xA4);
                    return;
                default:
                    bg = Color.FromArgb(0xF1, 0xF4, 0xF9);
                    fg = Color.FromArgb(0x47, 0x55, 0x69);
                    return;
            }
        }

        private void DrawWeatherIcon(Graphics g, WeatherClimateKind kind, RectangleF box, bool muted)
        {
            float cx = box.X + box.Width * 0.5f;
            float cy = box.Y + box.Height * 0.5f;
            float u = box.Width / 42f;

            Color sunColor = muted ? Color.FromArgb(0xB8, 0xC2, 0xD4) : Color.FromArgb(0xF5, 0x9E, 0x0B);
            Color cloudColor = muted ? Color.FromArgb(0xD0, 0xD7, 0xE5) : Color.FromArgb(0x8E, 0xA4, 0xC8);
            Color darkCloud = muted ? Color.FromArgb(0xC4, 0xCC, 0xDC) : Color.FromArgb(0x64, 0x7A, 0x9E);
            Color rainColor = Color.FromArgb(0x3B, 0x82, 0xF6);
            Color snowColor = Color.FromArgb(0x38, 0xBD, 0xF8);

            if (kind == WeatherClimateKind.Sunny)
            {
                DrawSun(g, cx, cy, 8.5f * u, 14.5f * u, sunColor);
                return;
            }
            if (kind == WeatherClimateKind.PartlyCloudy)
            {
                DrawSun(g, cx - 5.5f * u, cy - 4.5f * u, 6.2f * u, 10.5f * u, sunColor);
                DrawCloud(g, cx + 2.5f * u, cy + 4.5f * u, 1.0f * u, cloudColor);
                return;
            }
            if (kind == WeatherClimateKind.Overcast)
            {
                DrawCloud(g, cx - 2f * u, cy - 2.5f * u, 0.85f * u, Color.FromArgb(0xB2, 0xC0, 0xD8));
                DrawCloud(g, cx + 1.5f * u, cy + 2.5f * u, 1.05f * u, darkCloud);
                return;
            }
            if (kind == WeatherClimateKind.LightRain || kind == WeatherClimateKind.HeavyRain)
            {
                DrawCloud(g, cx, cy - 3.5f * u, 1.0f * u, darkCloud);
                int drops = kind == WeatherClimateKind.HeavyRain ? 3 : 2;
                using (Pen rp = new Pen(rainColor, 2.0f * u))
                {
                    rp.StartCap = LineCap.Round;
                    rp.EndCap = LineCap.Round;
                    float startX = drops == 3 ? cx - 7f * u : cx - 4f * u;
                    for (int i = 0; i < drops; i++)
                    {
                        float rx = startX + i * 7f * u;
                        g.DrawLine(rp, rx, cy + 6f * u, rx - 2.5f * u, cy + 13f * u);
                    }
                }
                return;
            }
            if (kind == WeatherClimateKind.Thunderstorm)
            {
                DrawCloud(g, cx, cy - 4f * u, 1.0f * u, darkCloud);
                PointF[] bolt = new PointF[]
                {
                    new PointF(cx + 1f * u, cy + 3f * u),
                    new PointF(cx - 4f * u, cy + 10f * u),
                    new PointF(cx + 0.5f * u, cy + 10f * u),
                    new PointF(cx - 2.5f * u, cy + 17f * u),
                    new PointF(cx + 5f * u, cy + 8.5f * u),
                    new PointF(cx + 0.5f * u, cy + 8.5f * u)
                };
                using (SolidBrush bb = new SolidBrush(sunColor))
                {
                    g.FillPolygon(bb, bolt);
                }
                return;
            }
            if (kind == WeatherClimateKind.Sleet || kind == WeatherClimateKind.Snow)
            {
                DrawCloud(g, cx, cy - 4f * u, 1.0f * u, cloudColor);
                using (SolidBrush sb = new SolidBrush(snowColor))
                {
                    float r = 2.1f * u;
                    g.FillEllipse(sb, cx - 7f * u - r, cy + 9.5f * u - r, r * 2f, r * 2f);
                    g.FillEllipse(sb, cx + 7f * u - r, cy + 9.5f * u - r, r * 2f, r * 2f);
                    if (kind == WeatherClimateKind.Snow)
                    {
                        g.FillEllipse(sb, cx - r, cy + 13.5f * u - r, r * 2f, r * 2f);
                    }
                    else
                    {
                        using (Pen rp = new Pen(rainColor, 2.0f * u))
                        {
                            rp.StartCap = LineCap.Round;
                            rp.EndCap = LineCap.Round;
                            g.DrawLine(rp, cx + 0.5f * u, cy + 6f * u, cx - 1.5f * u, cy + 13.5f * u);
                        }
                    }
                }
                return;
            }
            if (kind == WeatherClimateKind.Fog)
            {
                DrawCloud(g, cx, cy - 4f * u, 0.92f * u, cloudColor);
                using (Pen fp = new Pen(Color.FromArgb(0x94, 0xA3, 0xB8), 2.0f * u))
                {
                    fp.StartCap = LineCap.Round;
                    fp.EndCap = LineCap.Round;
                    g.DrawLine(fp, cx - 11f * u, cy + 6.5f * u, cx + 11f * u, cy + 6.5f * u);
                    g.DrawLine(fp, cx - 8f * u, cy + 11.5f * u, cx + 9f * u, cy + 11.5f * u);
                }
                return;
            }
            if (kind == WeatherClimateKind.HazeDust)
            {
                Color dust = Color.FromArgb(0xD9, 0x77, 0x06);
                using (Pen hp = new Pen(dust, 2.0f * u))
                {
                    hp.StartCap = LineCap.Round;
                    hp.EndCap = LineCap.Round;
                    g.DrawLine(hp, cx - 11f * u, cy - 6f * u, cx + 7f * u, cy - 6f * u);
                    g.DrawLine(hp, cx - 9f * u, cy, cx + 11f * u, cy);
                    g.DrawLine(hp, cx - 11f * u, cy + 6f * u, cx + 6f * u, cy + 6f * u);
                }
                using (SolidBrush db = new SolidBrush(dust))
                {
                    float r = 1.6f * u;
                    g.FillEllipse(db, cx + 10f * u - r, cy - 6f * u - r, r * 2f, r * 2f);
                    g.FillEllipse(db, cx + 9.5f * u - r, cy + 6f * u - r, r * 2f, r * 2f);
                }
                return;
            }

            // Windy
            using (Pen wp = new Pen(Color.FromArgb(0x4A, 0x6F, 0xE3), 2.2f * u))
            {
                wp.StartCap = LineCap.Round;
                wp.EndCap = LineCap.Round;
                g.DrawLine(wp, cx - 12f * u, cy - 6f * u, cx + 6f * u, cy - 6f * u);
                g.DrawArc(wp, cx + 2f * u, cy - 12f * u, 8f * u, 6f * u, 270f, 180f);
                g.DrawLine(wp, cx - 10f * u, cy + 1f * u, cx + 11f * u, cy + 1f * u);
                g.DrawLine(wp, cx - 12f * u, cy + 8f * u, cx + 4f * u, cy + 8f * u);
            }
        }

        private static void DrawSun(Graphics g, float cx, float cy, float coreR, float rayOuter, Color color)
        {
            using (SolidBrush b = new SolidBrush(color))
            using (Pen p = new Pen(color, Math.Max(1.6f, coreR * 0.24f)))
            {
                p.StartCap = LineCap.Round;
                p.EndCap = LineCap.Round;
                g.FillEllipse(b, cx - coreR, cy - coreR, coreR * 2f, coreR * 2f);
                float rayInner = coreR * 1.32f;
                for (int i = 0; i < 8; i++)
                {
                    double ang = i * Math.PI / 4.0;
                    float x1 = cx + (float)(Math.Cos(ang) * rayInner);
                    float y1 = cy + (float)(Math.Sin(ang) * rayInner);
                    float x2 = cx + (float)(Math.Cos(ang) * rayOuter);
                    float y2 = cy + (float)(Math.Sin(ang) * rayOuter);
                    g.DrawLine(p, x1, y1, x2, y2);
                }
            }
        }

        private static void DrawCloud(Graphics g, float cx, float cy, float unit, Color color)
        {
            using (SolidBrush b = new SolidBrush(color))
            {
                g.FillEllipse(b, cx - 12f * unit, cy - 3f * unit, 11f * unit, 10f * unit);
                g.FillEllipse(b, cx - 6f * unit, cy - 9f * unit, 13f * unit, 13f * unit);
                g.FillEllipse(b, cx + 2f * unit, cy - 3f * unit, 10f * unit, 10f * unit);
                g.FillRectangle(b, cx - 7f * unit, cy + 1f * unit, 14f * unit, 6f * unit);
            }
        }

        private static GraphicsPath CreateRoundedRectPath(RectangleF rect, float radius)
        {
            GraphicsPath path = new GraphicsPath();
            float d = radius * 2f;
            if (d > rect.Width) d = rect.Width;
            if (d > rect.Height) d = rect.Height;
            if (d <= 0.5f)
            {
                path.AddRectangle(rect);
                return path;
            }
            path.AddArc(rect.X, rect.Y, d, d, 180f, 90f);
            path.AddArc(rect.Right - d, rect.Y, d, d, 270f, 90f);
            path.AddArc(rect.Right - d, rect.Bottom - d, d, d, 0f, 90f);
            path.AddArc(rect.X, rect.Bottom - d, d, d, 90f, 90f);
            path.CloseFigure();
            return path;
        }
    }

    internal enum ChartRange
    {
        Days7 = 7,
        Days14 = 14,
        Days30 = 30,
        All = 0
    }

    internal sealed class WeightChartPanel : Control
    {
        private static readonly Color CardBg = Color.White;
        private static readonly Color CardBorder = Color.FromArgb(0xDC, 0xE3, 0xF0);
        private static readonly Color Ink = Color.FromArgb(0x1A, 0x1F, 0x2F);
        private static readonly Color MutedInk = Color.FromArgb(0x54, 0x60, 0x79);
        private static readonly Color AxisInk = Color.FromArgb(0x7C, 0x88, 0x9E);
        private static readonly Color GridLine = Color.FromArgb(0xE8, 0xED, 0xF5);
        private static readonly Color Accent = Color.FromArgb(0x32, 0x49, 0xA4);
        private static readonly Color AccentSoft = Color.FromArgb(0xE8, 0xEE, 0xFA);
        private static readonly Color MeanLineColor = Color.FromArgb(0x3B, 0x9A, 0x8C);
        private static readonly Color PreviewColor = Color.FromArgb(0x4A, 0x6F, 0xE3);
        private static readonly Color DownColor = Color.FromArgb(0x1F, 0x8A, 0x5B);
        private static readonly Color UpColor = Color.FromArgb(0xB9, 0x4A, 0x3E);
        private static readonly Color PillHoverBg = Color.FromArgb(0xF1, 0xF4, 0xFA);
        private static readonly Color TooltipBg = Color.FromArgb(242, 0x1E, 0x24, 0x33);

        private readonly float scale;
        private readonly List<WeightEntry> allEntries;
        private readonly RectangleF[] pillBounds = new RectangleF[4];
        private readonly ChartRange[] pillRanges = new ChartRange[]
        {
            ChartRange.Days7,
            ChartRange.Days14,
            ChartRange.Days30,
            ChartRange.All
        };
        private readonly string[] pillLabels = new string[] { "7天", "14天", "30天", "全部" };

        private ChartRange selectedRange = ChartRange.Days30;
        private bool hasPreview;
        private decimal previewKg;
        private int hoverIndex = -1;
        private int forcedHoverIndex = -1;
        private int hoverPillIndex = -1;

        private struct RenderedPoint
        {
            public DateTime Date;
            public decimal Kg;
            public double? Mean7;
            public PointF Screen;
            public bool IsPreview;
            public decimal? DeltaFromPrev;
        }

        private readonly List<RenderedPoint> renderedPoints = new List<RenderedPoint>();
        private RectangleF currentPlotRect;

        public WeightChartPanel(List<WeightEntry> entries, float scale)
        {
            this.scale = scale;
            allEntries = entries ?? new List<WeightEntry>();

            SetStyle(
                ControlStyles.OptimizedDoubleBuffer |
                ControlStyles.AllPaintingInWmPaint |
                ControlStyles.UserPaint |
                ControlStyles.ResizeRedraw,
                true);
            BackColor = Color.FromArgb(0xF5, 0xF7, 0xFB);
            TabStop = false;
        }

        public void SetPreviewToday(decimal kg)
        {
            if (kg <= 0m)
            {
                ClearPreviewToday();
                return;
            }
            if (hasPreview && previewKg == kg)
            {
                return;
            }
            hasPreview = true;
            previewKg = kg;
            Invalidate();
        }

        public void ClearPreviewToday()
        {
            if (!hasPreview)
            {
                return;
            }
            hasPreview = false;
            previewKg = 0m;
            Invalidate();
        }

        internal void SetForcedHoverIndex(int index)
        {
            forcedHoverIndex = index;
            Invalidate();
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);

            int newPill = -1;
            for (int i = 0; i < pillBounds.Length; i++)
            {
                if (pillBounds[i].Contains(e.Location))
                {
                    newPill = i;
                    break;
                }
            }

            int newHover = -1;
            if (newPill < 0 && renderedPoints.Count > 0 && currentPlotRect.Width > 0f && currentPlotRect.Height > 0f)
            {
                RectangleF expanded = new RectangleF(
                    currentPlotRect.X - 18f * scale,
                    currentPlotRect.Y - 12f * scale,
                    currentPlotRect.Width + 36f * scale,
                    currentPlotRect.Height + 24f * scale);
                if (expanded.Contains(e.Location))
                {
                    float bestDist = float.MaxValue;
                    int bestIdx = -1;
                    for (int i = 0; i < renderedPoints.Count; i++)
                    {
                        float dx = Math.Abs(e.X - renderedPoints[i].Screen.X);
                        if (dx < bestDist)
                        {
                            bestDist = dx;
                            bestIdx = i;
                        }
                    }

                    float hitThreshold = renderedPoints.Count == 1
                        ? 40f * scale
                        : Math.Max(28f * scale, currentPlotRect.Width / Math.Max(2f, renderedPoints.Count));
                    if (bestIdx >= 0 && bestDist <= hitThreshold)
                    {
                        newHover = bestIdx;
                    }
                }
            }

            Cursor = newPill >= 0 ? Cursors.Hand : Cursors.Default;
            if (newPill != hoverPillIndex || newHover != hoverIndex)
            {
                hoverPillIndex = newPill;
                hoverIndex = newHover;
                Invalidate();
            }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (hoverPillIndex != -1 || hoverIndex != -1)
            {
                hoverPillIndex = -1;
                hoverIndex = -1;
                Cursor = Cursors.Default;
                Invalidate();
            }
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left)
            {
                return;
            }
            for (int i = 0; i < pillBounds.Length; i++)
            {
                if (pillBounds[i].Contains(e.Location))
                {
                    if (selectedRange != pillRanges[i])
                    {
                        selectedRange = pillRanges[i];
                        hoverIndex = -1;
                        forcedHoverIndex = -1;
                        Invalidate();
                    }
                    return;
                }
            }
        }

        private float S(float v)
        {
            return v * scale;
        }

        private List<WeightEntry> GetVisibleEntries()
        {
            List<WeightEntry> visible = new List<WeightEntry>();
            if (allEntries.Count == 0)
            {
                return visible;
            }
            if (selectedRange == ChartRange.All)
            {
                visible.AddRange(allEntries);
                return visible;
            }

            DateTime latestDate = allEntries[allEntries.Count - 1].Date;
            if (hasPreview && DateTime.Today > latestDate)
            {
                latestDate = DateTime.Today;
            }
            DateTime cutoff = latestDate.AddDays(-((int)selectedRange - 1));
            for (int i = 0; i < allEntries.Count; i++)
            {
                if (allEntries[i].Date >= cutoff)
                {
                    visible.Add(allEntries[i]);
                }
            }
            if (visible.Count == 0)
            {
                visible.Add(allEntries[allEntries.Count - 1]);
            }
            return visible;
        }

        private bool ShouldAppendPreview()
        {
            if (!hasPreview || previewKg <= 0m)
            {
                return false;
            }
            DateTime today = DateTime.Today;
            for (int i = allEntries.Count - 1; i >= 0; i--)
            {
                if (allEntries[i].Date == today)
                {
                    return false;
                }
            }
            return true;
        }

        private double? ComputeRollingMean7(DateTime targetDate, bool includePreview, decimal todayKg)
        {
            DateTime start = targetDate.AddDays(-6);
            decimal sum = 0m;
            int count = 0;
            for (int i = 0; i < allEntries.Count; i++)
            {
                DateTime d = allEntries[i].Date;
                if (d >= start && d <= targetDate)
                {
                    sum += allEntries[i].Kg;
                    count++;
                }
            }
            if (includePreview && DateTime.Today >= start && DateTime.Today <= targetDate)
            {
                sum += todayKg;
                count++;
            }
            if (count <= 0)
            {
                return null;
            }
            return (double)(sum / count);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);

            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;

            RectangleF cardRect = new RectangleF(0.5f, 0.5f, Math.Max(1f, Width - 1.5f), Math.Max(1f, Height - 1.5f));
            float radius = S(12f);

            using (GraphicsPath cardPath = CreateRoundedRectPath(cardRect, radius))
            {
                using (SolidBrush bgBrush = new SolidBrush(CardBg))
                {
                    g.FillPath(bgBrush, cardPath);
                }
                using (Pen borderPen = new Pen(CardBorder, 1f))
                {
                    g.DrawPath(borderPen, cardPath);
                }
            }

            List<WeightEntry> visibleReal = GetVisibleEntries();
            bool appendPreview = ShouldAppendPreview();
            bool showMeanLine = visibleReal.Count >= 4;

            // 先布局右上角时间范围胶囊，拿到左侧可用空间以防摘要重叠
            float pillsLeft = DrawRangePills(g);
            float headerRightLimit = pillsLeft - S(14f);
            DrawHeaderLeft(g, visibleReal, showMeanLine, headerRightLimit);

            float topBarHeight = S(66f);
            float plotLeft = S(54f);
            float plotRight = Width - S(26f);
            float plotTop = topBarHeight + S(28f);
            float plotBottom = Height - S(36f);
            currentPlotRect = new RectangleF(
                plotLeft,
                plotTop,
                Math.Max(10f, plotRight - plotLeft),
                Math.Max(10f, plotBottom - plotTop));

            renderedPoints.Clear();

            if (visibleReal.Count == 0 && !appendPreview)
            {
                using (Font emptyFont = new Font("Microsoft YaHei UI", 10.5f))
                using (SolidBrush emptyBrush = new SolidBrush(AxisInk))
                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    g.DrawString("暂无历史记录，保存今天后将展示体重变化折线图", emptyFont, emptyBrush, currentPlotRect, sf);
                }
                return;
            }

            // 组装绘制点序列（真实历史点 + 可选实时预览点）
            for (int i = 0; i < visibleReal.Count; i++)
            {
                RenderedPoint rp = new RenderedPoint();
                rp.Date = visibleReal[i].Date;
                rp.Kg = visibleReal[i].Kg;
                rp.IsPreview = false;
                rp.Mean7 = showMeanLine ? ComputeRollingMean7(rp.Date, false, 0m) : null;
                rp.DeltaFromPrev = i > 0 ? (decimal?)(visibleReal[i].Kg - visibleReal[i - 1].Kg) : FindPreviousRealDelta(visibleReal[i].Date, visibleReal[i].Kg);
                renderedPoints.Add(rp);
            }

            if (appendPreview)
            {
                RenderedPoint pp = new RenderedPoint();
                pp.Date = DateTime.Today;
                pp.Kg = previewKg;
                pp.IsPreview = true;
                pp.Mean7 = showMeanLine ? ComputeRollingMean7(pp.Date, true, previewKg) : null;
                if (visibleReal.Count > 0)
                {
                    pp.DeltaFromPrev = previewKg - visibleReal[visibleReal.Count - 1].Kg;
                }
                else if (allEntries.Count > 0)
                {
                    pp.DeltaFromPrev = previewKg - allEntries[allEntries.Count - 1].Kg;
                }
                renderedPoints.Add(pp);
            }

            // 计算 Y 轴范围
            double dataMin = double.MaxValue;
            double dataMax = double.MinValue;
            for (int i = 0; i < renderedPoints.Count; i++)
            {
                double val = (double)renderedPoints[i].Kg;
                if (val < dataMin) dataMin = val;
                if (val > dataMax) dataMax = val;
                if (renderedPoints[i].Mean7.HasValue)
                {
                    double mv = renderedPoints[i].Mean7.Value;
                    if (mv < dataMin) dataMin = mv;
                    if (mv > dataMax) dataMax = mv;
                }
            }

            double yMin;
            double yMax;
            double yStep;
            ComputeNiceYScale(dataMin, dataMax, out yMin, out yMax, out yStep);

            // 绘制 Y 轴单位 "kg" 与水平网格线
            DrawYAxisAndGrid(g, topBarHeight, yMin, yMax, yStep);

            // 映射坐标
            DateTime xMinDate = renderedPoints[0].Date;
            DateTime xMaxDate = renderedPoints[renderedPoints.Count - 1].Date;
            double totalDays = (xMaxDate - xMinDate).TotalDays;

            for (int i = 0; i < renderedPoints.Count; i++)
            {
                RenderedPoint rp = renderedPoints[i];
                float sx;
                if (renderedPoints.Count == 1 || totalDays <= 0.0001)
                {
                    sx = currentPlotRect.Left + currentPlotRect.Width * 0.5f;
                }
                else
                {
                    double ratio = (rp.Date - xMinDate).TotalDays / totalDays;
                    sx = currentPlotRect.Left + (float)(ratio * currentPlotRect.Width);
                }

                double yRatio = ((double)rp.Kg - yMin) / Math.Max(0.0001, yMax - yMin);
                float sy = currentPlotRect.Bottom - (float)(yRatio * currentPlotRect.Height);
                rp.Screen = new PointF(sx, sy);
                renderedPoints[i] = rp;
            }

            // 绘制 X 轴日期标签
            DrawXAxisLabels(g);

            // 拆出真实点与预览点
            int realCount = appendPreview ? renderedPoints.Count - 1 : renderedPoints.Count;

            // 面积渐变填充（仅真实折线，至少 2 个点）
            if (realCount >= 2)
            {
                using (GraphicsPath areaPath = new GraphicsPath())
                {
                    areaPath.AddLine(renderedPoints[0].Screen.X, currentPlotRect.Bottom, renderedPoints[0].Screen.X, renderedPoints[0].Screen.Y);
                    for (int i = 1; i < realCount; i++)
                    {
                        areaPath.AddLine(renderedPoints[i - 1].Screen, renderedPoints[i].Screen);
                    }
                    areaPath.AddLine(renderedPoints[realCount - 1].Screen.X, renderedPoints[realCount - 1].Screen.Y, renderedPoints[realCount - 1].Screen.X, currentPlotRect.Bottom);
                    areaPath.CloseFigure();

                    RectangleF gradRect = new RectangleF(
                        currentPlotRect.X,
                        currentPlotRect.Y,
                        Math.Max(1f, currentPlotRect.Width),
                        Math.Max(1f, currentPlotRect.Height));
                    using (LinearGradientBrush areaBrush = new LinearGradientBrush(
                        gradRect,
                        Color.FromArgb(36, Accent.R, Accent.G, Accent.B),
                        Color.FromArgb(0, Accent.R, Accent.G, Accent.B),
                        LinearGradientMode.Vertical))
                    {
                        g.FillPath(areaBrush, areaPath);
                    }
                }
            }

            // 7 日滚动均值虚线
            if (showMeanLine && realCount >= 2)
            {
                List<PointF> meanPts = new List<PointF>();
                for (int i = 0; i < realCount; i++)
                {
                    if (renderedPoints[i].Mean7.HasValue)
                    {
                        double mv = renderedPoints[i].Mean7.Value;
                        double ratio = (mv - yMin) / Math.Max(0.0001, yMax - yMin);
                        float my = currentPlotRect.Bottom - (float)(ratio * currentPlotRect.Height);
                        meanPts.Add(new PointF(renderedPoints[i].Screen.X, my));
                    }
                }
                if (meanPts.Count >= 2)
                {
                    using (Pen meanPen = new Pen(MeanLineColor, S(1.6f)))
                    {
                        meanPen.DashPattern = new float[] { 4f, 3f };
                        meanPen.LineJoin = LineJoin.Round;
                        g.DrawLines(meanPen, meanPts.ToArray());
                    }
                }
            }

            // 主折线（真实点）
            if (realCount >= 2)
            {
                PointF[] mainPts = new PointF[realCount];
                for (int i = 0; i < realCount; i++)
                {
                    mainPts[i] = renderedPoints[i].Screen;
                }
                using (Pen linePen = new Pen(Accent, S(2.3f)))
                {
                    linePen.LineJoin = LineJoin.Round;
                    linePen.StartCap = LineCap.Round;
                    linePen.EndCap = LineCap.Round;
                    g.DrawLines(linePen, mainPts);
                }
            }

            // 实时预览虚线连接
            if (appendPreview && realCount >= 1)
            {
                PointF p1 = renderedPoints[realCount - 1].Screen;
                PointF p2 = renderedPoints[renderedPoints.Count - 1].Screen;
                using (Pen previewPen = new Pen(PreviewColor, S(2.0f)))
                {
                    previewPen.DashPattern = new float[] { 4f, 3f };
                    previewPen.StartCap = LineCap.Round;
                    previewPen.EndCap = LineCap.Round;
                    g.DrawLine(previewPen, p1, p2);
                }
            }

            int activeHover = forcedHoverIndex >= 0 && forcedHoverIndex < renderedPoints.Count
                ? forcedHoverIndex
                : hoverIndex;

            // 绘制数据点
            float dotRadius = S(3.3f);
            for (int i = 0; i < realCount; i++)
            {
                PointF pt = renderedPoints[i].Screen;
                bool isLastReal = (i == realCount - 1) && !appendPreview;
                if (isLastReal)
                {
                    float glowR = S(7.5f);
                    using (SolidBrush glowBrush = new SolidBrush(Color.FromArgb(42, Accent.R, Accent.G, Accent.B)))
                    {
                        g.FillEllipse(glowBrush, pt.X - glowR, pt.Y - glowR, glowR * 2f, glowR * 2f);
                    }
                    float lastR = S(4.2f);
                    using (SolidBrush accentBrush = new SolidBrush(Accent))
                    {
                        g.FillEllipse(accentBrush, pt.X - lastR, pt.Y - lastR, lastR * 2f, lastR * 2f);
                    }
                    float innerR = S(1.6f);
                    using (SolidBrush whiteBrush = new SolidBrush(Color.White))
                    {
                        g.FillEllipse(whiteBrush, pt.X - innerR, pt.Y - innerR, innerR * 2f, innerR * 2f);
                    }
                }
                else
                {
                    using (SolidBrush whiteBrush = new SolidBrush(Color.White))
                    using (Pen dotPen = new Pen(Accent, S(1.8f)))
                    {
                        g.FillEllipse(whiteBrush, pt.X - dotRadius, pt.Y - dotRadius, dotRadius * 2f, dotRadius * 2f);
                        g.DrawEllipse(dotPen, pt.X - dotRadius, pt.Y - dotRadius, dotRadius * 2f, dotRadius * 2f);
                    }
                }
            }

            // 最新真实点静态数值小标（无预览且未悬停在末尾附近时显示）
            if (realCount > 0 && !appendPreview && activeHover < 0)
            {
                bool preferBelow = realCount >= 2 && renderedPoints[realCount - 2].Screen.Y < renderedPoints[realCount - 1].Screen.Y;
                DrawEndPointBadge(g, renderedPoints[realCount - 1].Screen, renderedPoints[realCount - 1].Kg.ToString("0.##", CultureInfo.InvariantCulture), Accent, preferBelow);
            }

            // 实时输入预览点与标签
            if (appendPreview)
            {
                RenderedPoint pp = renderedPoints[renderedPoints.Count - 1];
                float pr = S(4.6f);
                float pGlow = S(8.5f);
                using (SolidBrush glowBrush = new SolidBrush(Color.FromArgb(42, PreviewColor.R, PreviewColor.G, PreviewColor.B)))
                {
                    g.FillEllipse(glowBrush, pp.Screen.X - pGlow, pp.Screen.Y - pGlow, pGlow * 2f, pGlow * 2f);
                }
                using (SolidBrush whiteBrush = new SolidBrush(Color.White))
                using (Pen pPen = new Pen(PreviewColor, S(2.2f)))
                {
                    g.FillEllipse(whiteBrush, pp.Screen.X - pr, pp.Screen.Y - pr, pr * 2f, pr * 2f);
                    g.DrawEllipse(pPen, pp.Screen.X - pr, pp.Screen.Y - pr, pr * 2f, pr * 2f);
                }
                bool preferBelow = realCount >= 1 && renderedPoints[realCount - 1].Screen.Y < pp.Screen.Y;
                DrawEndPointBadge(g, pp.Screen, "今天 " + pp.Kg.ToString("0.##", CultureInfo.InvariantCulture), PreviewColor, preferBelow);
            }

            // 鼠标悬停指示线与 Tooltip
            if (activeHover >= 0 && activeHover < renderedPoints.Count)
            {
                DrawHoverTooltip(g, activeHover);
            }
        }

        private decimal? FindPreviousRealDelta(DateTime date, decimal currentKg)
        {
            for (int i = allEntries.Count - 1; i >= 0; i--)
            {
                if (allEntries[i].Date < date)
                {
                    return currentKg - allEntries[i].Kg;
                }
            }
            return null;
        }

        private float DrawRangePills(Graphics g)
        {
            float pillHeight = S(26f);
            float padX = S(11f);
            float gap = S(5f);
            float top = S(16f);
            float rightEdge = Width - S(20f);

            using (Font normalFont = new Font("Microsoft YaHei UI", 8.8f))
            using (Font boldFont = new Font("Microsoft YaHei UI", 8.8f, FontStyle.Bold))
            {
                float[] widths = new float[pillLabels.Length];
                float totalWidth = 0f;
                for (int i = 0; i < pillLabels.Length; i++)
                {
                    SizeF sz = g.MeasureString(pillLabels[i], boldFont);
                    widths[i] = (float)Math.Ceiling(sz.Width) + padX * 2f;
                    totalWidth += widths[i];
                }
                totalWidth += gap * (pillLabels.Length - 1);

                float x = rightEdge - totalWidth;
                float leftMost = x;

                for (int i = 0; i < pillLabels.Length; i++)
                {
                    RectangleF rect = new RectangleF(x, top, widths[i], pillHeight);
                    pillBounds[i] = rect;
                    bool isSelected = selectedRange == pillRanges[i];
                    bool isHover = hoverPillIndex == i;

                    if (isSelected || isHover)
                    {
                        using (GraphicsPath p = CreateRoundedRectPath(rect, S(6f)))
                        using (SolidBrush b = new SolidBrush(isSelected ? AccentSoft : PillHoverBg))
                        {
                            g.FillPath(b, p);
                        }
                    }

                    using (SolidBrush tb = new SolidBrush(isSelected ? Accent : (isHover ? Ink : MutedInk)))
                    using (StringFormat sf = new StringFormat())
                    {
                        sf.Alignment = StringAlignment.Center;
                        sf.LineAlignment = StringAlignment.Center;
                        g.DrawString(pillLabels[i], isSelected ? boldFont : normalFont, tb, rect, sf);
                    }

                    x += widths[i] + gap;
                }

                return leftMost;
            }
        }

        private void DrawHeaderLeft(Graphics g, List<WeightEntry> visibleReal, bool showMeanLine, float rightLimit)
        {
            float left = S(22f);
            float titleTop = S(15f);

            float legendX;
            using (Font titleFont = new Font("Microsoft YaHei UI", 12.5f, FontStyle.Bold))
            using (SolidBrush inkBrush = new SolidBrush(Ink))
            {
                string title = "体重变化";
                g.DrawString(title, titleFont, inkBrush, left, titleTop);
                SizeF titleSize = g.MeasureString(title, titleFont);
                legendX = left + titleSize.Width + S(12f);
            }

            // 迷你图例
            using (Font legendFont = new Font("Microsoft YaHei UI", 8.5f))
            using (SolidBrush mutedBrush = new SolidBrush(MutedInk))
            {
                float lineY = titleTop + S(10f);
                if (legendX + S(62f) < rightLimit)
                {
                    using (Pen p = new Pen(Accent, S(2.2f)))
                    {
                        g.DrawLine(p, legendX, lineY, legendX + S(14f), lineY);
                    }
                    g.DrawString("每日", legendFont, mutedBrush, legendX + S(18f), titleTop + S(3f));
                    legendX += S(54f);
                }

                if (showMeanLine && legendX + S(76f) < rightLimit)
                {
                    using (Pen mp = new Pen(MeanLineColor, S(1.8f)))
                    {
                        mp.DashPattern = new float[] { 3.5f, 2.5f };
                        g.DrawLine(mp, legendX, lineY, legendX + S(14f), lineY);
                    }
                    g.DrawString("7日均值", legendFont, mutedBrush, legendX + S(18f), titleTop + S(3f));
                }
            }

            // 统计摘要行
            float subTop = S(42f);
            if (visibleReal.Count == 0)
            {
                using (Font subFont = new Font("Microsoft YaHei UI", 9.0f))
                using (SolidBrush mutedBrush = new SolidBrush(MutedInk))
                {
                    g.DrawString("记录首笔体重后将自动生成趋势统计", subFont, mutedBrush, left, subTop);
                }
                return;
            }

            WeightEntry first = visibleReal[0];
            WeightEntry latest = visibleReal[visibleReal.Count - 1];
            decimal minKg = first.Kg;
            decimal maxKg = first.Kg;
            for (int i = 1; i < visibleReal.Count; i++)
            {
                if (visibleReal[i].Kg < minKg) minKg = visibleReal[i].Kg;
                if (visibleReal[i].Kg > maxKg) maxKg = visibleReal[i].Kg;
            }

            decimal diff = latest.Kg - first.Kg;
            string latestText = "最新 " + latest.Kg.ToString("0.##", CultureInfo.InvariantCulture) + " kg";
            string deltaPrefix = "  ·  变化 ";
            string deltaValue = (diff > 0m ? "+" : string.Empty) + diff.ToString("0.##", CultureInfo.InvariantCulture) + " kg";
            Color deltaColor = diff < 0m ? DownColor : (diff > 0m ? UpColor : MutedInk);

            double? mean7Latest = visibleReal.Count >= 3 ? ComputeRollingMean7(latest.Date, false, 0m) : null;
            string meanText = mean7Latest.HasValue
                ? "  ·  7日均 " + mean7Latest.Value.ToString("0.0", CultureInfo.InvariantCulture) + " kg"
                : string.Empty;
            string rangeText = "  ·  范围 " + minKg.ToString("0.##", CultureInfo.InvariantCulture) + "–" + maxKg.ToString("0.##", CultureInfo.InvariantCulture) + " kg";

            using (Font subFont = new Font("Microsoft YaHei UI", 9.0f))
            using (Font subBoldFont = new Font("Microsoft YaHei UI", 9.0f, FontStyle.Bold))
            using (SolidBrush inkBrush = new SolidBrush(Ink))
            using (SolidBrush mutedBrush = new SolidBrush(MutedInk))
            using (SolidBrush deltaBrush = new SolidBrush(deltaColor))
            {
                float curX = left;
                curX += DrawSegment(g, latestText, subBoldFont, inkBrush, curX, subTop, rightLimit);
                if (visibleReal.Count >= 2)
                {
                    curX += DrawSegment(g, deltaPrefix, subFont, mutedBrush, curX, subTop, rightLimit);
                    curX += DrawSegment(g, deltaValue, subBoldFont, deltaBrush, curX, subTop, rightLimit);
                }
                if (meanText.Length > 0)
                {
                    curX += DrawSegment(g, meanText, subFont, mutedBrush, curX, subTop, rightLimit);
                }
                if (visibleReal.Count >= 2)
                {
                    DrawSegment(g, rangeText, subFont, mutedBrush, curX, subTop, rightLimit);
                }
            }
        }

        private float DrawSegment(Graphics g, string text, Font font, Brush brush, float x, float y, float maxX)
        {
            SizeF sz = g.MeasureString(text, font, 1000, StringFormat.GenericTypographic);
            if (x + sz.Width > maxX)
            {
                return 0f;
            }
            g.DrawString(text, font, brush, x, y, StringFormat.GenericTypographic);
            return sz.Width;
        }

        private static void ComputeNiceYScale(double dataMin, double dataMax, out double yMin, out double yMax, out double step)
        {
            double span = dataMax - dataMin;
            if (span < 0.2)
            {
                double mid = (dataMin + dataMax) * 0.5;
                yMin = Math.Floor((mid - 1.0) * 2.0) / 2.0;
                yMax = Math.Ceiling((mid + 1.0) * 2.0) / 2.0;
                step = 0.5;
                return;
            }

            double paddedMin = dataMin - span * 0.16;
            double paddedMax = dataMax + span * 0.16;
            double rawStep = (paddedMax - paddedMin) / 4.0;

            double[] steps = new double[] { 0.5, 1.0, 2.0, 5.0, 10.0, 20.0 };
            step = steps[steps.Length - 1];
            for (int i = 0; i < steps.Length; i++)
            {
                if (rawStep <= steps[i])
                {
                    step = steps[i];
                    break;
                }
            }

            yMin = Math.Floor(paddedMin / step) * step;
            yMax = Math.Ceiling(paddedMax / step) * step;
            if (yMax - yMin < step * 2.0)
            {
                yMax = yMin + step * 2.0;
            }
        }

        private void DrawYAxisAndGrid(Graphics g, float topBarHeight, double yMin, double yMax, double step)
        {
            using (Font axisFont = new Font("Microsoft YaHei UI", 8.5f))
            using (SolidBrush axisBrush = new SolidBrush(AxisInk))
            using (Pen gridPen = new Pen(GridLine, 1f))
            using (StringFormat rightFmt = new StringFormat())
            {
                gridPen.DashPattern = new float[] { 3f, 3f };
                rightFmt.Alignment = StringAlignment.Far;
                rightFmt.LineAlignment = StringAlignment.Center;

                g.DrawString("kg", axisFont, axisBrush, new RectangleF(S(6f), topBarHeight + S(2f), currentPlotRect.Left - S(14f), S(16f)), rightFmt);

                int count = (int)Math.Round((yMax - yMin) / step);
                if (count < 2) count = 2;
                if (count > 8) count = 8;

                string fmt = step < 1.0 ? "0.0" : "0.#";
                for (int i = 0; i <= count; i++)
                {
                    double val = yMin + i * step;
                    double ratio = (val - yMin) / Math.Max(0.0001, yMax - yMin);
                    float y = currentPlotRect.Bottom - (float)(ratio * currentPlotRect.Height);

                    g.DrawLine(gridPen, currentPlotRect.Left, y, currentPlotRect.Right, y);
                    RectangleF labelRect = new RectangleF(S(6f), y - S(10f), currentPlotRect.Left - S(14f), S(20f));
                    g.DrawString(val.ToString(fmt, CultureInfo.InvariantCulture), axisFont, axisBrush, labelRect, rightFmt);
                }
            }
        }

        private void DrawXAxisLabels(Graphics g)
        {
            if (renderedPoints.Count == 0)
            {
                return;
            }

            using (Font axisFont = new Font("Microsoft YaHei UI", 8.5f))
            using (SolidBrush axisBrush = new SolidBrush(AxisInk))
            using (StringFormat centerFmt = new StringFormat())
            {
                centerFmt.Alignment = StringAlignment.Center;
                centerFmt.LineAlignment = StringAlignment.Near;

                float y = currentPlotRect.Bottom + S(9f);
                List<int> indices = new List<int>();
                if (renderedPoints.Count == 1)
                {
                    indices.Add(0);
                }
                else
                {
                    float minGap = S(58f);
                    int lastIdx = renderedPoints.Count - 1;
                    float lastX = renderedPoints[lastIdx].Screen.X;

                    indices.Add(0);
                    float prevAcceptedX = renderedPoints[0].Screen.X;

                    for (int i = 1; i < lastIdx; i++)
                    {
                        float x = renderedPoints[i].Screen.X;
                        if (x - prevAcceptedX >= minGap && lastX - x >= minGap)
                        {
                            indices.Add(i);
                            prevAcceptedX = x;
                        }
                    }

                    if (lastX - prevAcceptedX >= S(42f))
                    {
                        indices.Add(lastIdx);
                    }
                    else if (indices.Count > 1)
                    {
                        indices[indices.Count - 1] = lastIdx;
                    }
                    else
                    {
                        indices.Add(lastIdx);
                    }
                }

                float halfLabel = S(24f);
                for (int k = 0; k < indices.Count; k++)
                {
                    int idx = indices[k];
                    string txt = renderedPoints[idx].IsPreview
                        ? "今天"
                        : renderedPoints[idx].Date.ToString("MM-dd", CultureInfo.InvariantCulture);
                    float cx = renderedPoints[idx].Screen.X;
                    if (cx - halfLabel < S(12f))
                    {
                        cx = S(12f) + halfLabel;
                    }
                    if (cx + halfLabel > Width - S(10f))
                    {
                        cx = Width - S(10f) - halfLabel;
                    }
                    RectangleF r = new RectangleF(cx - halfLabel, y, halfLabel * 2f, S(20f));
                    g.DrawString(txt, axisFont, axisBrush, r, centerFmt);
                }
            }
        }

        private void DrawEndPointBadge(Graphics g, PointF pt, string text, Color color, bool preferBelow)
        {
            using (Font badgeFont = new Font("Microsoft YaHei UI", 8.5f, FontStyle.Bold))
            {
                SizeF sz = g.MeasureString(text, badgeFont);
                float bw = sz.Width + S(10f);
                float bh = sz.Height + S(4f);
                float bx = pt.X - bw * 0.5f;
                float by = preferBelow ? (pt.Y + S(12f)) : (pt.Y - bh - S(12f));

                if (bx + bw > currentPlotRect.Right + S(10f))
                {
                    bx = currentPlotRect.Right + S(10f) - bw;
                }
                if (bx < currentPlotRect.Left)
                {
                    bx = currentPlotRect.Left;
                }
                if (preferBelow && by + bh > currentPlotRect.Bottom - S(4f))
                {
                    by = pt.Y - bh - S(12f);
                }
                else if (!preferBelow && by < currentPlotRect.Top - S(12f))
                {
                    by = pt.Y + S(12f);
                }

                RectangleF rect = new RectangleF(bx, by, bw, bh);
                using (GraphicsPath p = CreateRoundedRectPath(rect, S(5f)))
                using (SolidBrush bg = new SolidBrush(Color.FromArgb(245, 255, 255, 255)))
                using (Pen border = new Pen(Color.FromArgb(90, color.R, color.G, color.B), 1f))
                using (SolidBrush tb = new SolidBrush(color))
                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    g.FillPath(bg, p);
                    g.DrawPath(border, p);
                    g.DrawString(text, badgeFont, tb, rect, sf);
                }
            }
        }

        private void DrawHoverTooltip(Graphics g, int index)
        {
            RenderedPoint rp = renderedPoints[index];

            // 纵向参考虚线
            using (Pen guidePen = new Pen(Color.FromArgb(0xC2, 0xCD, 0xE0), 1f))
            {
                guidePen.DashPattern = new float[] { 3f, 3f };
                g.DrawLine(guidePen, rp.Screen.X, currentPlotRect.Top, rp.Screen.X, currentPlotRect.Bottom);
            }

            // 放大高亮点
            Color ptColor = rp.IsPreview ? PreviewColor : Accent;
            float outerR = S(8.5f);
            float innerR = S(5.0f);
            using (SolidBrush glow = new SolidBrush(Color.FromArgb(55, ptColor.R, ptColor.G, ptColor.B)))
            using (SolidBrush core = new SolidBrush(ptColor))
            using (Pen whiteRing = new Pen(Color.White, S(2f)))
            {
                g.FillEllipse(glow, rp.Screen.X - outerR, rp.Screen.Y - outerR, outerR * 2f, outerR * 2f);
                g.FillEllipse(core, rp.Screen.X - innerR, rp.Screen.Y - innerR, innerR * 2f, innerR * 2f);
                g.DrawEllipse(whiteRing, rp.Screen.X - innerR, rp.Screen.Y - innerR, innerR * 2f, innerR * 2f);
            }

            string[] weekNames = new string[] { "周日", "周一", "周二", "周三", "周四", "周五", "周六" };
            string dateStr = rp.Date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) + " " + weekNames[(int)rp.Date.DayOfWeek] + (rp.IsPreview ? " (预览)" : string.Empty);
            string weightStr = "体重  " + rp.Kg.ToString("0.##", CultureInfo.InvariantCulture) + " kg";
            string deltaStr;
            Color deltaColor;
            if (!rp.DeltaFromPrev.HasValue)
            {
                deltaStr = "较上次  首条记录";
                deltaColor = Color.FromArgb(0xCB, 0xD5, 0xE1);
            }
            else
            {
                decimal d = rp.DeltaFromPrev.Value;
                deltaStr = "较上次  " + (d > 0m ? "+" : string.Empty) + d.ToString("0.##", CultureInfo.InvariantCulture) + " kg";
                deltaColor = d < 0m
                    ? Color.FromArgb(0x6E, 0xE7, 0xB7)
                    : (d > 0m ? Color.FromArgb(0xFC, 0xA5, 0xA5) : Color.FromArgb(0xCB, 0xD5, 0xE1));
            }
            string meanStr = rp.Mean7.HasValue
                ? "7日均值  " + rp.Mean7.Value.ToString("0.0", CultureInfo.InvariantCulture) + " kg"
                : null;

            using (Font dateFont = new Font("Microsoft YaHei UI", 8.5f))
            using (Font mainFont = new Font("Microsoft YaHei UI", 10.0f, FontStyle.Bold))
            using (Font subFont = new Font("Microsoft YaHei UI", 8.8f))
            {
                float padX = S(12f);
                float padY = S(9f);
                float lineGap = S(3f);

                SizeF s1 = g.MeasureString(dateStr, dateFont);
                SizeF s2 = g.MeasureString(weightStr, mainFont);
                SizeF s3 = g.MeasureString(deltaStr, subFont);
                SizeF s4 = meanStr != null ? g.MeasureString(meanStr, subFont) : SizeF.Empty;

                float tipW = Math.Max(Math.Max(s1.Width, s2.Width), Math.Max(s3.Width, s4.Width)) + padX * 2f;
                float tipH = padY * 2f + s1.Height + lineGap + s2.Height + lineGap + s3.Height + (meanStr != null ? lineGap + s4.Height : 0f);

                float tipX = rp.Screen.X + S(14f);
                if (tipX + tipW > Width - S(12f))
                {
                    tipX = rp.Screen.X - S(14f) - tipW;
                }
                if (tipX < S(12f))
                {
                    tipX = S(12f);
                }

                float tipY = rp.Screen.Y - tipH * 0.5f;
                if (tipY < currentPlotRect.Top)
                {
                    tipY = currentPlotRect.Top;
                }
                if (tipY + tipH > currentPlotRect.Bottom)
                {
                    tipY = Math.Max(currentPlotRect.Top, currentPlotRect.Bottom - tipH);
                }

                RectangleF tipRect = new RectangleF(tipX, tipY, tipW, tipH);
                using (GraphicsPath p = CreateRoundedRectPath(tipRect, S(8f)))
                using (SolidBrush bg = new SolidBrush(TooltipBg))
                {
                    g.FillPath(bg, p);
                }

                float cy = tipY + padY;
                float cx = tipX + padX;
                using (SolidBrush dateBrush = new SolidBrush(Color.FromArgb(0xA9, 0xB6, 0xCE)))
                using (SolidBrush whiteBrush = new SolidBrush(Color.White))
                using (SolidBrush deltaBrush = new SolidBrush(deltaColor))
                using (SolidBrush meanBrush = new SolidBrush(Color.FromArgb(0x8C, 0xD8, 0xCE)))
                {
                    g.DrawString(dateStr, dateFont, dateBrush, cx, cy);
                    cy += s1.Height + lineGap;
                    g.DrawString(weightStr, mainFont, whiteBrush, cx, cy);
                    cy += s2.Height + lineGap;
                    g.DrawString(deltaStr, subFont, deltaBrush, cx, cy);
                    if (meanStr != null)
                    {
                        cy += s3.Height + lineGap;
                        g.DrawString(meanStr, subFont, meanBrush, cx, cy);
                    }
                }
            }
        }

        private static GraphicsPath CreateRoundedRectPath(RectangleF rect, float radius)
        {
            GraphicsPath path = new GraphicsPath();
            float d = radius * 2f;
            if (d > rect.Width) d = rect.Width;
            if (d > rect.Height) d = rect.Height;
            if (d <= 0.5f)
            {
                path.AddRectangle(rect);
                return path;
            }
            path.AddArc(rect.X, rect.Y, d, d, 180f, 90f);
            path.AddArc(rect.Right - d, rect.Y, d, d, 270f, 90f);
            path.AddArc(rect.Right - d, rect.Bottom - d, d, d, 0f, 90f);
            path.AddArc(rect.X, rect.Bottom - d, d, d, 90f, 90f);
            path.CloseFigure();
            return path;
        }
    }

    internal sealed class WeightWindow : Form
    {
        private const string UiFont = "Microsoft YaHei UI";
        private static readonly Color Ink = Color.FromArgb(26, 31, 47);
        private static readonly Color MutedInk = Color.FromArgb(84, 96, 121);
        private static readonly Color Accent = Color.FromArgb(50, 73, 164);
        private static readonly Color ErrorInk = Color.FromArgb(155, 43, 54);

        private readonly WeightRecord record;
        private readonly bool viewMode;
        private readonly Panel content = new Panel();
        private readonly TextBox input = new TextBox();
        private readonly Label status = new Label();
        private WeatherBriefPanel weatherPanel;
        private WeightChartPanel chart;
        private bool saved;
        private volatile bool closingOrDisposed;
        private int fetchGeneration;

        public WeightWindow(WeightRecord record)
            : this(record, false)
        {
        }

        internal WeightWindow(WeightRecord record, bool viewMode)
        {
            this.record = record;
            this.viewMode = viewMode;
            Text = viewMode ? "体重记录" : "输入今天的体重";
            AccessibleName = Text;
            AutoScaleMode = AutoScaleMode.None;
            StartPosition = FormStartPosition.Manual;
            FormBorderStyle = FormBorderStyle.None;
            Bounds = Screen.PrimaryScreen.Bounds;
            BackColor = Color.FromArgb(245, 247, 251);
            ForeColor = Ink;
            KeyPreview = true;
            TopMost = true;
        }

        protected override void OnLoad(EventArgs e)
        {
            using (Graphics g = CreateGraphics())
            {
                CreateContent(g.DpiX / 96f);
            }
            Controls.Add(content);
            if (!viewMode)
            {
                ActiveControl = input;
            }
            ClientSizeChanged += OnWindowClientSizeChanged;
            CenterContent();
            StartInitialWeatherLoad();
            base.OnLoad(e);
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            Activate();
            if (!viewMode)
            {
                input.Focus();
            }
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            base.OnFormClosing(e);
            if (!viewMode && !saved && e.CloseReason != CloseReason.WindowsShutDown)
            {
                e.Cancel = true;
                if (status.Text.Length == 0)
                {
                    status.Text = "请先保存今天的体重。";
                }
                input.Focus();
                return;
            }
            closingOrDisposed = true;
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                closingOrDisposed = true;
            }
            base.Dispose(disposing);
        }

        internal void SetForcedHoverIndex(int index)
        {
            if (chart != null)
            {
                chart.SetForcedHoverIndex(index);
            }
        }

        internal void SetInputTextForPreview(string text)
        {
            if (!viewMode)
            {
                input.Text = text ?? string.Empty;
                input.SelectionStart = input.Text.Length;
            }
        }

        internal void SetWeatherForPreview(WeatherSnapshot snapshot)
        {
            Interlocked.Increment(ref fetchGeneration);
            if (weatherPanel != null)
            {
                weatherPanel.SetSnapshot(snapshot);
            }
        }

        private void StartInitialWeatherLoad()
        {
            if (weatherPanel == null)
            {
                return;
            }
            WeatherSnapshot cached = WeatherService.LoadTodayCache(record.Folder);
            if (cached != null)
            {
                weatherPanel.SetSnapshot(cached);
                TimeSpan age = DateTime.Now - cached.FetchedAt;
                if (age.TotalMinutes >= 0.0 && age.TotalMinutes <= 20.0)
                {
                    return;
                }
                TriggerWeatherRefresh(false);
                return;
            }

            weatherPanel.SetLoading(true);
            TriggerWeatherRefresh(true);
        }

        private void TriggerWeatherRefresh(bool retryOnBootFailure)
        {
            if (closingOrDisposed || weatherPanel == null)
            {
                return;
            }
            int gen = Interlocked.Increment(ref fetchGeneration);
            string dataDir = record.Folder;
            WeatherConfig config = WeatherConfig.Load(dataDir);

            ThreadPool.QueueUserWorkItem(delegate
            {
                int[] delays = retryOnBootFailure ? new int[] { 0, 2500, 5000 } : new int[] { 0 };
                WeatherSnapshot result = null;
                for (int i = 0; i < delays.Length; i++)
                {
                    if (closingOrDisposed || Thread.VolatileRead(ref fetchGeneration) != gen)
                    {
                        return;
                    }
                    if (delays[i] > 0)
                    {
                        Thread.Sleep(delays[i]);
                    }
                    if (closingOrDisposed || Thread.VolatileRead(ref fetchGeneration) != gen)
                    {
                        return;
                    }
                    result = WeatherService.FetchLive(config, dataDir);
                    if (result != null)
                    {
                        break;
                    }
                }

                if (closingOrDisposed || Thread.VolatileRead(ref fetchGeneration) != gen || !IsHandleCreated)
                {
                    return;
                }

                try
                {
                    BeginInvoke((MethodInvoker)delegate
                    {
                        if (closingOrDisposed || IsDisposed || weatherPanel == null || Thread.VolatileRead(ref fetchGeneration) != gen)
                        {
                            return;
                        }
                        if (result != null)
                        {
                            weatherPanel.SetSnapshot(result);
                        }
                        else
                        {
                            weatherPanel.SetLoading(false);
                            if (WeatherService.LoadTodayCache(dataDir) == null)
                            {
                                weatherPanel.SetError();
                            }
                        }
                    });
                }
                catch
                {
                }
            });
        }

        private void OnWindowClientSizeChanged(object sender, EventArgs e)
        {
            CenterContent();
        }

        private static int ScaleInt(int value, float scale)
        {
            return (int)Math.Round(value * scale);
        }

        private void CreateContent(float scale)
        {
            List<WeightEntry> entries = record.ReadEntries();
            int chartWidth = Math.Min(ScaleInt(760, scale), Math.Max(ScaleInt(440, scale), ClientSize.Width - ScaleInt(48, scale)));
            int entryWidth = Math.Min(ScaleInt(460, scale), chartWidth);
            int entryX = (chartWidth - entryWidth) / 2;

            int topSectionHeight;
            if (viewMode)
            {
                topSectionHeight = ScaleInt(72, scale);
                decimal todayKg;
                bool hasToday = record.TryGetToday(out todayKg);
                string titleText = hasToday
                    ? "今日已记录 " + todayKg.ToString("0.##", CultureInfo.InvariantCulture) + " kg"
                    : "体重记录";

                string[] weekNames = new string[] { "周日", "周一", "周二", "周三", "周四", "周五", "周六" };
                string subtitleText = DateTime.Today.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)
                    + " " + weekNames[(int)DateTime.Today.DayOfWeek]
                    + " · 共 " + entries.Count.ToString(CultureInfo.InvariantCulture) + " 天记录";

                Label titleLabel = new Label();
                titleLabel.Text = titleText;
                titleLabel.Font = new Font(UiFont, 24f, FontStyle.Bold);
                titleLabel.ForeColor = Ink;
                titleLabel.TextAlign = ContentAlignment.MiddleLeft;
                titleLabel.Bounds = new Rectangle(0, 0, chartWidth - ScaleInt(118, scale), ScaleInt(44, scale));

                Label subLabel = new Label();
                subLabel.Text = subtitleText;
                subLabel.Font = new Font(UiFont, 10.5f);
                subLabel.ForeColor = MutedInk;
                subLabel.TextAlign = ContentAlignment.MiddleLeft;
                subLabel.Bounds = new Rectangle(0, ScaleInt(46, scale), chartWidth - ScaleInt(118, scale), ScaleInt(24, scale));

                Button closeButton = new Button();
                closeButton.Text = "关闭";
                closeButton.AccessibleName = "关闭";
                closeButton.UseVisualStyleBackColor = false;
                closeButton.BackColor = Accent;
                closeButton.ForeColor = Color.White;
                closeButton.FlatStyle = FlatStyle.Flat;
                closeButton.Font = new Font(UiFont, 12f, FontStyle.Bold);
                closeButton.TabIndex = 0;
                closeButton.Bounds = new Rectangle(chartWidth - ScaleInt(98, scale), ScaleInt(15, scale), ScaleInt(98, scale), ScaleInt(42, scale));
                closeButton.FlatAppearance.BorderSize = 0;
                closeButton.Click += delegate { Close(); };
                AcceptButton = closeButton;
                CancelButton = closeButton;

                content.Controls.AddRange(new Control[] { titleLabel, subLabel, closeButton });
            }
            else
            {
                topSectionHeight = ScaleInt(208, scale);

                Label titleLabel = new Label();
                titleLabel.Text = Text;
                titleLabel.Font = new Font(UiFont, 30f, FontStyle.Bold);
                titleLabel.TextAlign = ContentAlignment.MiddleLeft;
                titleLabel.Bounds = new Rectangle(entryX, 0, entryWidth, ScaleInt(54, scale));

                finalPanelSetup(scale, entryX, entryWidth, titleLabel);
            }

            int weatherGap = viewMode ? ScaleInt(14, scale) : ScaleInt(16, scale);
            int weatherHeight = ScaleInt(118, scale);
            weatherPanel = new WeatherBriefPanel(scale);
            weatherPanel.Bounds = new Rectangle(0, topSectionHeight + weatherGap, chartWidth, weatherHeight);
            weatherPanel.RefreshRequested += delegate
            {
                weatherPanel.SetLoading(true);
                TriggerWeatherRefresh(false);
            };

            int chartGap = ScaleInt(14, scale);
            int maxChartHeight = viewMode ? ScaleInt(390, scale) : ScaleInt(340, scale);
            int minChartHeight = ScaleInt(240, scale);
            int availHeight = ClientSize.Height - (topSectionHeight + weatherGap + weatherHeight + chartGap) - ScaleInt(40, scale);
            int chartHeight = Math.Max(minChartHeight, Math.Min(maxChartHeight, availHeight));

            chart = new WeightChartPanel(entries, scale);
            chart.Bounds = new Rectangle(0, topSectionHeight + weatherGap + weatherHeight + chartGap, chartWidth, chartHeight);

            content.Size = new Size(chartWidth, topSectionHeight + weatherGap + weatherHeight + chartGap + chartHeight);
            content.Controls.Add(weatherPanel);
            content.Controls.Add(chart);
        }

        private void finalPanelSetup(float scale, int entryX, int entryWidth, Label titleLabel)
        {
            finalFieldContainer fieldSetup = new finalFieldContainer();
            fieldSetup.field = new Panel();
            Panel field = fieldSetup.field;
            field.BackColor = Color.White;
            field.TabIndex = 0;
            field.Bounds = new Rectangle(entryX, ScaleInt(70, scale), entryWidth, ScaleInt(72, scale));

            input.Name = "weight";
            input.AccessibleName = "体重，单位 kg";
            input.BorderStyle = BorderStyle.None;
            input.Font = new Font(UiFont, 27f);
            input.BackColor = Color.White;
            input.ForeColor = Ink;
            input.Bounds = new Rectangle(
                ScaleInt(18, scale),
                (field.Height - input.PreferredHeight) / 2,
                entryWidth - ScaleInt(92, scale),
                input.PreferredHeight);
            input.TextChanged += OnInputTextChanged;
            input.GotFocus += delegate { field.Invalidate(); };
            input.LostFocus += delegate { field.Invalidate(); };
            field.Paint += delegate(object sender, PaintEventArgs args)
            {
                Color c = input.Focused ? Accent : Color.FromArgb(183, 194, 216);
                using (Pen p = new Pen(c))
                {
                    args.Graphics.DrawRectangle(p, 0, 0, field.Width - 1, field.Height - 1);
                }
            };
            field.Controls.Add(input);

            Label unitLabel = new Label();
            unitLabel.Text = "kg";
            unitLabel.ForeColor = Color.FromArgb(84, 96, 121);
            unitLabel.Font = new Font(UiFont, 15f);
            unitLabel.TextAlign = ContentAlignment.MiddleCenter;
            unitLabel.Bounds = new Rectangle(
                entryWidth - ScaleInt(68, scale),
                ScaleInt(2, scale),
                ScaleInt(49, scale),
                field.Height - ScaleInt(4, scale));
            field.Controls.Add(unitLabel);

            Button saveButton = new Button();
            saveButton.Text = "保存";
            saveButton.AccessibleName = "保存体重";
            saveButton.UseVisualStyleBackColor = false;
            saveButton.BackColor = Accent;
            saveButton.ForeColor = Color.White;
            saveButton.FlatStyle = FlatStyle.Flat;
            saveButton.Font = new Font(UiFont, 13f, FontStyle.Bold);
            saveButton.TabIndex = 1;
            saveButton.Bounds = new Rectangle(entryX + entryWidth - ScaleInt(106, scale), ScaleInt(162, scale), ScaleInt(106, scale), ScaleInt(44, scale));
            saveButton.FlatAppearance.BorderSize = 0;
            saveButton.Click += delegate { Save(); };
            AcceptButton = saveButton;

            status.Font = new Font(UiFont, 11f);
            status.ForeColor = ErrorInk;
            status.TextAlign = ContentAlignment.MiddleLeft;
            status.Bounds = new Rectangle(entryX, ScaleInt(162, scale), entryWidth - ScaleInt(119, scale), ScaleInt(44, scale));

            content.Controls.AddRange(new Control[] { titleLabel, field, saveButton, status });
        }

        private sealed class finalFieldContainer
        {
            public Panel field;
        }

        private void OnInputTextChanged(object sender, EventArgs e)
        {
            status.Text = string.Empty;
            if (chart != null)
            {
                decimal preview;
                if (WeightRecord.TryParseWeight(input.Text, out preview))
                {
                    chart.SetPreviewToday(preview);
                }
                else
                {
                    chart.ClearPreviewToday();
                }
            }
        }

        private void CenterContent()
        {
            content.Location = new Point(
                Math.Max(0, (ClientSize.Width - content.Width) / 2),
                Math.Max(0, (ClientSize.Height - content.Height) / 2));
        }

        private void Save()
        {
            decimal kg;
            if (!WeightRecord.TryParseWeight(input.Text, out kg))
            {
                status.Text = "请输入大于 0 的数字。";
                input.Focus();
                input.SelectAll();
                return;
            }

            try
            {
                record.SaveToday(kg);
            }
            catch (IOException)
            {
                ShowSaveError();
                return;
            }
            catch (UnauthorizedAccessException)
            {
                ShowSaveError();
                return;
            }

            saved = true;
            Close();
        }

        private void ShowSaveError()
        {
            status.Text = "保存失败，请重试。";
            input.Focus();
        }
    }

    public static class StartupHandoff
    {
        private delegate bool EnumWindowsCallback(IntPtr window, IntPtr parameter);

        private static readonly TimeSpan RemainingWindowWaitLimit = TimeSpan.FromSeconds(45);

        public static string CaptureIfNeeded()
        {
            if (new WeightRecord().HasToday())
            {
                return null;
            }

            List<string> windows = new List<string>();
            EnumWindowsCallback callback = delegate(IntPtr window, IntPtr unused)
            {
                if (IsCloseCandidate(window))
                {
                    uint pid;
                    GetWindowThreadProcessId(window, out pid);
                    if (pid != 0)
                    {
                        windows.Add(
                            window.ToInt64().ToString("X", CultureInfo.InvariantCulture)
                            + ":"
                            + pid.ToString("X", CultureInfo.InvariantCulture));
                    }
                }
                return true;
            };

            if (!EnumWindows(callback, IntPtr.Zero))
            {
                throw new Win32Exception();
            }

            if (windows.Count != 0)
            {
                return string.Join(",", windows);
            }
            return "-";
        }

        internal static bool WaitForWindows(string captured, WeightRecord record)
        {
            List<KeyValuePair<IntPtr, uint>> pending = new List<KeyValuePair<IntPtr, uint>>();
            if (captured != "-")
            {
                string[] parts = captured.Split(new char[] { ',' });
                for (int i = 0; i < parts.Length; i++)
                {
                    string[] pair = parts[i].Split(new char[] { ':' });
                    long hwndVal;
                    uint pidVal;
                    if (pair.Length != 2
                        || !long.TryParse(pair[0], NumberStyles.HexNumber, CultureInfo.InvariantCulture, out hwndVal)
                        || !uint.TryParse(pair[1], NumberStyles.HexNumber, CultureInfo.InvariantCulture, out pidVal))
                    {
                        return false;
                    }
                    pending.Add(new KeyValuePair<IntPtr, uint>(new IntPtr(hwndVal), pidVal));
                }
            }

            Stopwatch sw = Stopwatch.StartNew();
            while (!record.HasToday())
            {
                pending.RemoveAll(delegate(KeyValuePair<IntPtr, uint> window)
                {
                    uint pid;
                    GetWindowThreadProcessId(window.Key, out pid);
                    if (pid != window.Value)
                    {
                        return true;
                    }
                    return !IsWindowVisible(window.Key);
                });

                if ((pending.Count == 0 || sw.Elapsed >= RemainingWindowWaitLimit) && IsInputDesktop())
                {
                    return true;
                }

                Thread.Sleep(500);
            }

            return false;
        }

        private static bool IsCloseCandidate(IntPtr window)
        {
            if (!IsWindowVisible(window) || (GetWindowLong(window, -16) & 0x48000000) != 0)
            {
                return false;
            }

            int exStyle = GetWindowLong(window, -20);
            bool isAppWindow = (exStyle & 0x40000) != 0;
            if ((exStyle & 0x80) != 0 || (!isAppWindow && ((exStyle & 0x8000000) != 0 || GetWindow(window, 4) != IntPtr.Zero)))
            {
                return false;
            }

            int cloaked;
            if (DwmGetWindowAttribute(window, 14, out cloaked, 4) == 0 && cloaked != 0)
            {
                return false;
            }

            StringBuilder sb = new StringBuilder(256);
            GetClassName(window, sb, sb.Capacity);
            string className = sb.ToString();
            if (className != null && (className == "Progman" || className == "WorkerW" || className == "Shell_TrayWnd" || className == "Shell_SecondaryTrayWnd"))
            {
                return false;
            }
            return true;
        }

        private static bool IsInputDesktop()
        {
            int flag;
            int needed;
            if (GetUserObjectInformation(GetThreadDesktop(GetCurrentThreadId()), 6, out flag, 4, out needed))
            {
                return flag != 0;
            }
            return false;
        }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool EnumWindows(EnumWindowsCallback callback, IntPtr parameter);

        [DllImport("user32.dll")]
        private static extern bool IsWindowVisible(IntPtr window);

        [DllImport("user32.dll", EntryPoint = "GetWindowLongW")]
        private static extern int GetWindowLong(IntPtr window, int index);

        [DllImport("user32.dll")]
        private static extern IntPtr GetWindow(IntPtr window, uint command);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int GetClassName(IntPtr window, StringBuilder name, int size);

        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);

        [DllImport("dwmapi.dll")]
        private static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out int value, int size);

        [DllImport("kernel32.dll")]
        private static extern uint GetCurrentThreadId();

        [DllImport("user32.dll")]
        private static extern IntPtr GetThreadDesktop(uint threadId);

        [DllImport("user32.dll", EntryPoint = "GetUserObjectInformationW")]
        private static extern bool GetUserObjectInformation(IntPtr handle, int index, out int value, int size, out int needed);
    }
}
