using System.Windows.Media;

namespace TaskWatch.Views;

/// <summary>16×16 の座標で描いたアイコンの形。</summary>
public sealed class IconData
{
    public IconData(string path, bool isSolid = false)
    {
        Geometry = Geometry.Parse(path);
        Geometry.Freeze();
        IsSolid = isSolid;
    }

    public Geometry Geometry { get; }

    /// <summary>塗りつぶすか。false なら線だけで描く。</summary>
    public bool IsSolid { get; }
}

/// <summary>アイコンの一覧。Windows のバージョンごとのアイコンフォントの違いを避けるため、自前の図形を使う。</summary>
public static class Icons
{
    public static readonly IconData Play = new("M5.5,3.8 L12,8 L5.5,12.2 Z", isSolid: true);
    public static readonly IconData Pause = new("M4.8,3.8 H6.3 V12.2 H4.8 Z M9.7,3.8 H11.2 V12.2 H9.7 Z", isSolid: true);
    public static readonly IconData Stop = new("M4.5,4.5 H11.5 V11.5 H4.5 Z", isSolid: true);
    public static readonly IconData Reset = new("M3.7,9.8 A4.8,4.8 0 1 0 4.6,5 L2.8,6.8 M2.8,3.6 V6.8 H6");
    public static readonly IconData Lap = new("M4.5,13.5 V2.8 H12 L10.2,5.6 L12,8.4 H4.5");
    public static readonly IconData Timer = new(
        "M4.2,2.5 H11.8 M4.2,13.5 H11.8 "
        + "M5.3,2.5 V4.6 C5.3,6.4 8,6.9 8,8 C8,9.1 5.3,9.6 5.3,11.4 V13.5 "
        + "M10.7,2.5 V4.6 C10.7,6.4 8,6.9 8,8 C8,9.1 10.7,9.6 10.7,11.4 V13.5");
    public static readonly IconData Stopwatch = new(
        "M3.1,9 A4.9,4.9 0 1 1 12.9,9 A4.9,4.9 0 1 1 3.1,9 M8,9 V6.2 M6.4,1.8 H9.6 M12.2,4 L13,4.8");
    public static readonly IconData More = new(
        "M3,8 A0.6,0.6 0 1 1 4.2,8 A0.6,0.6 0 1 1 3,8 Z "
        + "M7.4,8 A0.6,0.6 0 1 1 8.6,8 A0.6,0.6 0 1 1 7.4,8 Z "
        + "M11.8,8 A0.6,0.6 0 1 1 13,8 A0.6,0.6 0 1 1 11.8,8 Z", isSolid: true);
    public static readonly IconData Up = new("M4,10 L8,6 L12,10");
    public static readonly IconData Down = new("M4,6 L8,10 L12,6");
    public static readonly IconData Check = new("M3.5,8.4 L6.6,11.5 L12.5,4.8");
}
