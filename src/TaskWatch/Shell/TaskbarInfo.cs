using System;
using System.Runtime.InteropServices;
using TaskWatch.Core;

namespace TaskWatch.Shell;

/// <summary>ある時点でのタスクバーの状態。</summary>
internal sealed class TaskbarInfo
{
    private TaskbarInfo(IntPtr handle, PixelRect bounds)
    {
        Handle = handle;
        Bounds = bounds;
        TrayHandle = Native.FindWindowEx(handle, IntPtr.Zero, "TrayNotifyWnd", null);
        Tray = TrayHandle != IntPtr.Zero && Native.GetWindowRect(TrayHandle, out var tray) ? tray.ToPixelRect() : null;
        Monitor = FindMonitor(handle, bounds);
        Edge = TaskbarLayout.DetectEdge(bounds, Monitor);

        // 手前から順に列挙する。特別な階層に移されているウィンドウは出てこない
        bool found = false;
        IntPtr previous = IntPtr.Zero;
        Native.EnumWindows((hwnd, _) =>
        {
            if (hwnd == handle) found = true;
            else previous = hwnd;
            return !found;
        }, IntPtr.Zero);
        IsRaised = !found;
        WindowInFront = previous;
    }

    public IntPtr Handle { get; }

    /// <summary>通知領域（時計やアイコンが並ぶ部分）のウィンドウ。</summary>
    public IntPtr TrayHandle { get; }

    public PixelRect Bounds { get; }
    public PixelRect? Tray { get; }
    public PixelRect Monitor { get; }
    public TaskbarEdge Edge { get; }

    /// <summary>
    /// スタートメニューが開いている間など、普通のウィンドウより手前にある特別な階層に移されているか。
    /// </summary>
    public bool IsRaised { get; }

    /// <summary>
    /// 重なり順で、タスクバーのすぐ手前にあるウィンドウ。タスクバーがいちばん手前なら 0。
    /// <see cref="IsRaised"/> の間は意味を持たない。
    /// </summary>
    public IntPtr WindowInFront { get; }

    public bool IsVertical => TaskbarLayout.IsVertical(Edge);
    public bool IsHidden => TaskbarLayout.IsHidden(Bounds, Monitor);

    /// <summary>現在の状態を調べる。Explorer の再起動中などでタスクバーがなければ null を返す。</summary>
    public static TaskbarInfo? Read()
    {
        var handle = Native.FindWindow("Shell_TrayWnd", null);
        if (handle == IntPtr.Zero || !Native.GetWindowRect(handle, out var rect)) return null;

        var bounds = rect.ToPixelRect();
        return bounds.Width > 0 && bounds.Height > 0 ? new TaskbarInfo(handle, bounds) : null;
    }

    private static PixelRect FindMonitor(IntPtr taskbar, PixelRect bounds)
    {
        // 「自動的に隠す」で引っ込んだタスクバーは大部分が隣のモニターに重なることがある。
        // 通常あるはずのメインモニターに少しでもかかっていれば、そちらを優先する。
        var primary = GetBounds(Native.MonitorFromPoint(default, Native.MONITOR_DEFAULTTOPRIMARY));
        bool onPrimary = bounds.Left < primary.Right && bounds.Right > primary.Left
            && bounds.Top < primary.Bottom && bounds.Bottom > primary.Top;
        return onPrimary
            ? primary
            : GetBounds(Native.MonitorFromWindow(taskbar, Native.MONITOR_DEFAULTTONEAREST));
    }

    private static PixelRect GetBounds(IntPtr monitor)
    {
        var info = new Native.MONITORINFO { Size = Marshal.SizeOf<Native.MONITORINFO>() };
        Native.GetMonitorInfo(monitor, ref info);
        return info.Monitor.ToPixelRect();
    }
}
