using System;
using System.Runtime.InteropServices;
using TaskWatch.Core;

namespace TaskWatch.Shell;

/// <summary>ある時点でのタスクバーの状態。</summary>
internal sealed class TaskbarInfo
{
    private TaskbarInfo(
        IntPtr handle, IntPtr trayHandle, PixelRect bounds, PixelRect? tray, PixelRect monitor, bool isTopmost)
    {
        Handle = handle;
        TrayHandle = trayHandle;
        Bounds = bounds;
        Tray = tray;
        Monitor = monitor;
        Edge = TaskbarLayout.DetectEdge(bounds, monitor);
        IsVisible = isTopmost && !TaskbarLayout.IsHidden(bounds, monitor);
    }

    public IntPtr Handle { get; }

    /// <summary>通知領域（時計やアイコンが並ぶ部分）のウィンドウ。</summary>
    public IntPtr TrayHandle { get; }

    public PixelRect Bounds { get; }
    public PixelRect? Tray { get; }
    public PixelRect Monitor { get; }
    public TaskbarEdge Edge { get; }

    /// <summary>
    /// 画面に見えているか。「自動的に隠す」で引っ込んでいるときと、全画面のアプリの後ろにあるときは false。
    /// </summary>
    public bool IsVisible { get; }

    public bool IsVertical => TaskbarLayout.IsVertical(Edge);

    /// <summary>現在の状態を調べる。Explorer の再起動中などでタスクバーがなければ null を返す。</summary>
    public static TaskbarInfo? Read()
    {
        var handle = Native.FindWindow("Shell_TrayWnd", null);
        if (handle == IntPtr.Zero || !Native.GetWindowRect(handle, out var rect)) return null;

        var bounds = rect.ToPixelRect();
        if (bounds.Width <= 0 || bounds.Height <= 0) return null;

        var trayHandle = Native.FindWindowEx(handle, IntPtr.Zero, "TrayNotifyWnd", null);
        PixelRect? tray = trayHandle != IntPtr.Zero && Native.GetWindowRect(trayHandle, out var trayRect)
            ? trayRect.ToPixelRect()
            : null;

        // Explorer は、全画面のアプリが手前にある間だけタスクバーの最前面表示をやめる
        bool isTopmost = (Native.GetWindowLong(handle, Native.GWL_EXSTYLE) & Native.WS_EX_TOPMOST) != 0;

        return new TaskbarInfo(handle, trayHandle, bounds, tray, FindMonitor(handle, bounds), isTopmost);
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
