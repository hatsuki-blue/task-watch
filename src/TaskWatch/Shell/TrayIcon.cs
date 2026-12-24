using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;

namespace TaskWatch.Shell;

/// <summary>通知領域のアイコン。デスクトップ通知もここから出す。</summary>
internal sealed class TrayIcon : IDisposable
{
    private const int CallbackMessage = Native.WM_APP + 1;
    private const int WS_POPUP = unchecked((int)0x80000000);

    private readonly string _tip;
    private readonly HwndSource _window;
    private readonly int _taskbarCreated = Native.RegisterWindowMessage("TaskbarCreated");
    private readonly IntPtr _smallIcon = LoadAppIcon(Native.SM_CXSMICON);
    private readonly IntPtr _largeIcon = LoadAppIcon(Native.SM_CXICON);
    private bool _hasNotification;

    public TrayIcon(string tip)
    {
        _tip = tip;
        // TaskbarCreated はトップレベルのウィンドウにしか届かないので、メッセージ専用ではなく見えないウィンドウを使う
        _window = new HwndSource(new HwndSourceParameters("TaskWatch.Tray") { WindowStyle = WS_POPUP })
        {
            RootVisual = new FrameworkElement(),
        };
        _window.AddHook(WndProc);
        Add();
    }

    public event Action? Clicked;
    public event Action? MenuRequested;
    public event Action? NotificationClicked;

    /// <summary>アイコンに紐付いた見えないウィンドウ。メニューを開く間のフォーカスの置き場所にも使う。</summary>
    public IntPtr WindowHandle => _window.Handle;

    /// <summary>デスクトップ通知を出す。音はアプリ側で鳴らすので、通知音は付けない。</summary>
    public void Notify(string title, string text)
    {
        var data = CreateData(Native.NIF_INFO);
        data.InfoTitle = title;
        data.Info = text;
        data.InfoFlags = Native.NIIF_USER | Native.NIIF_LARGE_ICON | Native.NIIF_NOSOUND;
        data.BalloonIcon = _largeIcon;
        Native.Shell_NotifyIcon(Native.NIM_MODIFY, ref data);
        _hasNotification = true;
    }

    /// <summary>出した通知がまだ画面に残っていれば消す。</summary>
    public void ClearNotification()
    {
        if (!_hasNotification) return;
        _hasNotification = false;
        var data = CreateData(Native.NIF_INFO); // 本文が空だと、表示中の通知を消す指示になる
        Native.Shell_NotifyIcon(Native.NIM_MODIFY, ref data);
    }

    public void Dispose()
    {
        var data = CreateData(0);
        Native.Shell_NotifyIcon(Native.NIM_DELETE, ref data);
        _window.Dispose();
        Native.DestroyIcon(_smallIcon);
        Native.DestroyIcon(_largeIcon);
    }

    private void Add()
    {
        var data = CreateData(Native.NIF_MESSAGE | Native.NIF_ICON | Native.NIF_TIP | Native.NIF_SHOWTIP);
        data.CallbackMessage = CallbackMessage;
        data.Icon = _smallIcon;
        data.Tip = _tip;
        Native.Shell_NotifyIcon(Native.NIM_ADD, ref data);

        data.Version = Native.NOTIFYICON_VERSION_4;
        Native.Shell_NotifyIcon(Native.NIM_SETVERSION, ref data);
    }

    private Native.NOTIFYICONDATA CreateData(int flags) => new()
    {
        Size = Marshal.SizeOf<Native.NOTIFYICONDATA>(),
        Window = _window.Handle,
        Id = 1,
        Flags = flags,
        Tip = "",
        Info = "",
        InfoTitle = "",
    };

    private IntPtr WndProc(IntPtr hwnd, int message, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (message == _taskbarCreated)
        {
            Add(); // Explorer が再起動するとアイコンが消えるので登録し直す
        }
        else if (message == CallbackMessage)
        {
            handled = true;
            switch ((int)(lParam.ToInt64() & 0xFFFF))
            {
                case Native.NIN_SELECT:
                case Native.NIN_KEYSELECT:
                    Clicked?.Invoke();
                    break;
                case Native.WM_CONTEXTMENU:
                    MenuRequested?.Invoke();
                    break;
                case Native.NIN_BALLOONUSERCLICK:
                    NotificationClicked?.Invoke();
                    break;
            }
        }
        return IntPtr.Zero;
    }

    private static IntPtr LoadAppIcon(int metric)
    {
        const int applicationIconId = 32512; // C# コンパイラーがアプリのアイコンに付ける番号
        int size = Native.GetSystemMetrics(metric);
        return Native.LoadImage(
            Native.GetModuleHandle(null), (IntPtr)applicationIconId, Native.IMAGE_ICON, size, size, 0);
    }
}
