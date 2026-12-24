using System.Windows;
using System.Windows.Media;
using Microsoft.Win32;

namespace TaskWatch.Shell;

/// <summary>タスクバーの明暗と Windows のアクセントカラーに合わせて、画面の色を決める。</summary>
internal static class Theme
{
    private static string? _applied;

    /// <summary>Windows の設定を読み直し、変わっていれば色を差し替える。</summary>
    public static void Refresh(ResourceDictionary resources)
    {
        bool highContrast = SystemParameters.HighContrast;
        bool light = Registry.GetValue(
            @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
            "SystemUsesLightTheme", null) is 1;
        var accent = ReadAccent(light);

        var key = $"{highContrast} {light} {accent} {SystemColors.WindowColor} {SystemColors.HighlightColor}";
        if (key == _applied) return;
        _applied = key;

        void Set(string name, Color color)
        {
            var brush = new SolidColorBrush(color);
            brush.Freeze();
            resources[name] = brush;
        }

        Color Pick(uint lightColor, uint darkColor) => Argb(light ? lightColor : darkColor);

        // アラームの色はどのテーマでも共通
        Set("Alarm", Argb(0xFFC42B1C));
        Set("OnAlarm", Colors.White);

        if (highContrast)
        {
            Set("Text", SystemColors.WindowTextColor);
            Set("TextDim", SystemColors.WindowTextColor);
            Set("TextFaint", SystemColors.GrayTextColor);
            Set("BarPlate", SystemColors.WindowColor);
            Set("BarHover", SystemColors.WindowColor);
            Set("BarPressed", SystemColors.WindowColor);
            Set("Surface", SystemColors.WindowColor);
            Set("SurfaceBorder", SystemColors.WindowTextColor);
            Set("Control", SystemColors.WindowColor);
            Set("ControlHover", SystemColors.WindowColor);
            Set("ControlPressed", SystemColors.WindowColor);
            Set("ControlBorder", SystemColors.WindowTextColor);
            Set("Track", SystemColors.GrayTextColor);
            Set("Accent", SystemColors.HighlightColor);
            Set("OnAccent", SystemColors.HighlightTextColor);
            return;
        }

        Set("Text", Pick(0xE4000000, 0xFFFFFFFF));
        Set("TextDim", Pick(0x9E000000, 0xC5FFFFFF));
        Set("TextFaint", Pick(0x72000000, 0x87FFFFFF));
        Set("BarPlate", Pick(0xD9EEEEEE, 0xD91C1C1C)); // Windows 11 の標準のタスクバーと同じ色
        Set("BarHover", Pick(0x99FFFFFF, 0x18FFFFFF));
        Set("BarPressed", Pick(0x66FFFFFF, 0x0CFFFFFF));
        Set("Surface", Pick(0xFFF9F9F9, 0xFF2C2C2C));
        Set("SurfaceBorder", Pick(0x1F000000, 0x24FFFFFF));
        Set("Control", Pick(0xFFFFFFFF, 0x0FFFFFFF));
        Set("ControlHover", Pick(0xFFF1F1F1, 0x1CFFFFFF));
        Set("ControlPressed", Pick(0xFFE8E8E8, 0x08FFFFFF));
        Set("ControlBorder", Pick(0x1F000000, 0x14FFFFFF));
        Set("Track", Pick(0x1A000000, 0x1FFFFFFF));
        Set("Accent", accent);
        Set("OnAccent", light ? Colors.White : Colors.Black);
    }

    /// <summary>
    /// アクセントカラーを読む。Windows 標準の画面と同じように、暗い配色では明るめ、
    /// 明るい配色では暗めの色を選んで読みやすくする。
    /// </summary>
    private static Color ReadAccent(bool light)
    {
        const int light2 = 1, dark1 = 4; // 色は明るい順に 4 バイト (RGBA) ずつ並んでいる
        int offset = (light ? dark1 : light2) * 4;
        return Registry.GetValue(
            @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent",
            "AccentPalette", null) is byte[] palette && palette.Length >= offset + 3
            ? Color.FromRgb(palette[offset], palette[offset + 1], palette[offset + 2])
            : Argb(light ? 0xFF0067C0 : 0xFF4CC2FF);
    }

    private static Color Argb(uint value) =>
        Color.FromArgb((byte)(value >> 24), (byte)(value >> 16), (byte)(value >> 8), (byte)value);
}
