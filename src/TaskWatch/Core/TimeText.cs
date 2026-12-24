using System;
using System.Text;

namespace TaskWatch.Core;

/// <summary>時間を画面表示用の文字列にする。</summary>
public static class TimeText
{
    /// <summary>
    /// タイマーの残り時間。1 秒未満を切り上げるので、開始直後は設定した時間がそのまま見え、
    /// 00:00 になった瞬間が時間切れになる。
    /// </summary>
    public static string Countdown(TimeSpan remaining) =>
        Clock((remaining.Ticks + TimeSpan.TicksPerSecond - 1) / TimeSpan.TicksPerSecond);

    /// <summary>ストップウォッチの経過時間（秒まで）。</summary>
    public static string Elapsed(TimeSpan elapsed) => Clock(elapsed.Ticks / TimeSpan.TicksPerSecond);

    /// <summary>1/10 秒の桁（".3" の形）。</summary>
    public static string Tenths(TimeSpan elapsed) => $".{elapsed.Milliseconds / 100}";

    /// <summary>1/100 秒までの桁（".34" の形）。</summary>
    public static string Hundredths(TimeSpan elapsed) => $".{elapsed.Milliseconds / 10:00}";

    /// <summary>「1時間30分」のような言葉での表記。</summary>
    public static string InWords(TimeSpan duration)
    {
        var text = new StringBuilder();
        int hours = (int)duration.TotalHours;
        if (hours > 0) text.Append(hours).Append("時間");
        if (duration.Minutes > 0) text.Append(duration.Minutes).Append('分');
        if (duration.Seconds > 0 || text.Length == 0) text.Append(duration.Seconds).Append('秒');
        return text.ToString();
    }

    private static string Clock(long seconds)
    {
        long hours = seconds / 3600;
        long minutes = seconds / 60 % 60;
        return hours > 0
            ? $"{hours}:{minutes:00}:{seconds % 60:00}"
            : $"{minutes:00}:{seconds % 60:00}";
    }
}
