using System;
using System.Globalization;
using System.Text;

namespace TaskWatch.Core;

/// <summary>ウィジェットの位置をタスクバーのどちら側から測るか。</summary>
public enum WidgetAnchor
{
    /// <summary>通知領域の隣から測る。</summary>
    Tray,
    /// <summary>タスクバーの先頭（左端または上端）から測る。</summary>
    Start,
}

/// <summary>アプリの設定。「名前=値」を 1 行ずつ並べたテキストとして保存する。</summary>
public sealed class AppSettings
{
    public TimeSpan TimerDuration { get; set; } = TimeSpan.FromMinutes(5);
    public bool ShowTimer { get; set; } = true;
    public bool ShowStopwatch { get; set; } = true;

    /// <summary>タイマーとストップウォッチを 2 段に重ねず、横に並べて大きく表示するか。</summary>
    public bool SideBySide { get; set; }

    public bool PlaySound { get; set; } = true;
    public WidgetAnchor Anchor { get; set; } = WidgetAnchor.Tray;

    /// <summary>基準の端からの距離。画面の拡大率に左右されないよう 96 DPI 換算で持つ。</summary>
    public double Offset { get; set; }

    /// <summary>保存された設定を読む。壊れた行や知らない名前は無視して既定値を使う。</summary>
    public static AppSettings Parse(string text)
    {
        var settings = new AppSettings();
        foreach (var line in text.Split('\n'))
        {
            int separator = line.IndexOf('=');
            if (separator < 0) continue;
            var value = line.Substring(separator + 1).Trim();
            switch (line.Substring(0, separator).Trim())
            {
                case nameof(TimerDuration):
                    if (int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out int seconds)
                        && seconds > 0 && seconds <= CountdownTimer.MaxDuration.TotalSeconds)
                        settings.TimerDuration = TimeSpan.FromSeconds(seconds);
                    break;
                case nameof(ShowTimer):
                    if (bool.TryParse(value, out bool showTimer)) settings.ShowTimer = showTimer;
                    break;
                case nameof(ShowStopwatch):
                    if (bool.TryParse(value, out bool showStopwatch)) settings.ShowStopwatch = showStopwatch;
                    break;
                case nameof(SideBySide):
                    if (bool.TryParse(value, out bool sideBySide)) settings.SideBySide = sideBySide;
                    break;
                case nameof(PlaySound):
                    if (bool.TryParse(value, out bool playSound)) settings.PlaySound = playSound;
                    break;
                case nameof(Anchor):
                    if (value == nameof(WidgetAnchor.Start)) settings.Anchor = WidgetAnchor.Start;
                    break;
                case nameof(Offset):
                    if (double.TryParse(value, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out double offset)
                        && offset < 100000)
                        settings.Offset = offset;
                    break;
            }
        }

        // 両方とも非表示だと操作できなくなるため、その場合は両方表示する
        if (!settings.ShowTimer && !settings.ShowStopwatch) settings.ShowTimer = settings.ShowStopwatch = true;
        return settings;
    }

    public override string ToString()
    {
        var text = new StringBuilder();
        void Add(string name, object value) =>
            text.Append(name).Append('=').Append(Convert.ToString(value, CultureInfo.InvariantCulture)).Append("\r\n");

        Add(nameof(TimerDuration), (int)TimerDuration.TotalSeconds);
        Add(nameof(ShowTimer), ShowTimer);
        Add(nameof(ShowStopwatch), ShowStopwatch);
        Add(nameof(SideBySide), SideBySide);
        Add(nameof(PlaySound), PlaySound);
        Add(nameof(Anchor), Anchor);
        Add(nameof(Offset), Math.Round(Offset, 1));
        return text.ToString();
    }
}
