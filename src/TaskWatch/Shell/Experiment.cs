// 一時的: スタートメニューが開いているときにフォーカスを移す方法を比べる
using System;
using System.Runtime.InteropServices;
using System.Threading;
namespace TaskWatch.Shell;
internal static class Experiment
{
    public static readonly int Mode = int.TryParse(Environment.GetEnvironmentVariable("TW_MODE"), out int mode) ? mode : 0;
    [DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, IntPtr extra);
    [DllImport("user32.dll")] public static extern void SwitchToThisWindow(IntPtr hwnd, bool altTab);
    [DllImport("user32.dll")] public static extern uint SendInput(uint count, INPUT[] inputs, int size);
    [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int X, Y; public uint Data, Flags, Time; public IntPtr Extra; }
    [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint Type; public MOUSEINPUT Mouse; }
    public static void SetNoActivate(IntPtr hwnd, bool on)
    {
        int style = Native.GetWindowLong(hwnd, Native.GWL_EXSTYLE);
        int changed = on ? style | Native.WS_EX_NOACTIVATE : style & ~Native.WS_EX_NOACTIVATE;
        if (changed != style) Native.SetWindowLong(hwnd, Native.GWL_EXSTYLE, changed);
    }
    public static void BeforeActivate(IntPtr hwnd)
    {
        var before = Native.GetForegroundWindow();
        if (Native.IsOwnWindow(before)) return;
        switch (Mode)
        {
            case 4: SendInput(1, new INPUT[1], Marshal.SizeOf<INPUT>()); break;
            case 5: keybd_event(0x12, 0, 0, IntPtr.Zero); keybd_event(0x12, 0, 2, IntPtr.Zero); break;
            case 6: SwitchToThisWindow(hwnd, true); break;
            case 7:
                keybd_event(0x1B, 0, 0, IntPtr.Zero); keybd_event(0x1B, 0, 2, IntPtr.Zero);
                for (int i = 0; i < 50 && Native.GetForegroundWindow() == before; i++) Thread.Sleep(10);
                break;
        }
    }
}
