using System;

namespace TaskWatch.Core;

/// <summary>画面上の長方形（物理ピクセル）。</summary>
public readonly struct PixelRect : IEquatable<PixelRect>
{
    public PixelRect(int left, int top, int right, int bottom)
    {
        Left = left;
        Top = top;
        Right = right;
        Bottom = bottom;
    }

    public int Left { get; }
    public int Top { get; }
    public int Right { get; }
    public int Bottom { get; }
    public int Width => Right - Left;
    public int Height => Bottom - Top;

    public static PixelRect FromSize(int left, int top, int width, int height) =>
        new(left, top, left + width, top + height);

    public bool Equals(PixelRect other) =>
        Left == other.Left && Top == other.Top && Right == other.Right && Bottom == other.Bottom;

    public override bool Equals(object? obj) => obj is PixelRect other && Equals(other);

    public override int GetHashCode() => (Left * 397 ^ Top) * 397 ^ (Right * 397 ^ Bottom);

    public override string ToString() => $"({Left},{Top})-({Right},{Bottom})";
}

public enum TaskbarEdge { Left, Top, Right, Bottom }

/// <summary>タスクバーに合わせて、ウィジェットと操作パネルの位置を計算する。</summary>
public static class TaskbarLayout
{
    public static bool IsVertical(TaskbarEdge edge) => edge is TaskbarEdge.Left or TaskbarEdge.Right;

    /// <summary>
    /// タスクバーが画面のどの端にあるかを調べる。「自動的に隠す」で大部分が画面外に出ていても判定できる。
    /// </summary>
    public static TaskbarEdge DetectEdge(PixelRect taskbar, PixelRect monitor)
    {
        if (taskbar.Width >= taskbar.Height)
            return taskbar.Top + taskbar.Bottom < monitor.Top + monitor.Bottom ? TaskbarEdge.Top : TaskbarEdge.Bottom;
        return taskbar.Left + taskbar.Right < monitor.Left + monitor.Right ? TaskbarEdge.Left : TaskbarEdge.Right;
    }

    /// <summary>「自動的に隠す」で画面外に引っ込んでいるか。</summary>
    public static bool IsHidden(PixelRect taskbar, PixelRect monitor)
    {
        int width = Math.Min(taskbar.Right, monitor.Right) - Math.Max(taskbar.Left, monitor.Left);
        int height = Math.Min(taskbar.Bottom, monitor.Bottom) - Math.Max(taskbar.Top, monitor.Top);
        return width < taskbar.Width / 4 || height < taskbar.Height / 4;
    }

    /// <summary>ウィジェットの位置を求める。通知領域やタスクバーの外にははみ出さない。</summary>
    /// <param name="length">タスクバーに沿った方向のウィジェットの長さ</param>
    /// <param name="offset">基準の端からの距離</param>
    public static PixelRect PlaceWidget(
        PixelRect taskbar, PixelRect? tray, TaskbarEdge edge, int length, WidgetAnchor anchor, int offset)
    {
        var (start, end) = FreeRange(taskbar, tray, edge);
        int position = anchor == WidgetAnchor.Start ? start + offset : end - offset - length;
        position = Math.Max(start, Math.Min(position, end - length));

        return IsVertical(edge)
            ? PixelRect.FromSize(taskbar.Left, position, taskbar.Width, length)
            : PixelRect.FromSize(position, taskbar.Top, length, taskbar.Height);
    }

    /// <summary>ドラッグで置かれた位置を、近いほうの端からの距離に直す。</summary>
    public static (WidgetAnchor Anchor, int Offset) ToAnchor(
        PixelRect taskbar, PixelRect? tray, TaskbarEdge edge, PixelRect widget)
    {
        var (start, end) = FreeRange(taskbar, tray, edge);
        int fromStart = (IsVertical(edge) ? widget.Top : widget.Left) - start;
        int fromEnd = end - (IsVertical(edge) ? widget.Bottom : widget.Right);
        return fromStart < fromEnd
            ? (WidgetAnchor.Start, Math.Max(0, fromStart))
            : (WidgetAnchor.Tray, Math.Max(0, fromEnd));
    }

    /// <summary>
    /// 操作パネルの位置を求める。タスクバーの内側に、<paramref name="target"/> と中心を揃えて置く。
    /// </summary>
    public static PixelRect PlacePanel(
        PixelRect monitor, PixelRect taskbar, TaskbarEdge edge, PixelRect target, int width, int height)
    {
        int left = target.Left + (target.Width - width) / 2;
        int top = target.Top + (target.Height - height) / 2;
        switch (edge)
        {
            case TaskbarEdge.Left: left = taskbar.Right; break;
            case TaskbarEdge.Top: top = taskbar.Bottom; break;
            case TaskbarEdge.Right: left = taskbar.Left - width; break;
            default: top = taskbar.Top - height; break;
        }

        left = Math.Max(monitor.Left, Math.Min(left, monitor.Right - width));
        top = Math.Max(monitor.Top, Math.Min(top, monitor.Bottom - height));
        return PixelRect.FromSize(left, top, width, height);
    }

    private static (int Start, int End) FreeRange(PixelRect taskbar, PixelRect? tray, TaskbarEdge edge)
    {
        bool vertical = IsVertical(edge);
        int start = vertical ? taskbar.Top : taskbar.Left;
        int end = vertical ? taskbar.Bottom : taskbar.Right;
        if (tray is { } t)
        {
            int trayStart = vertical ? t.Top : t.Left;
            // 起動直後の Explorer は通知領域の位置を (0,0) などと返すことがあるので、妥当な値だけを使う
            if (trayStart > start && trayStart < end) end = trayStart;
        }
        return (start, end);
    }
}
