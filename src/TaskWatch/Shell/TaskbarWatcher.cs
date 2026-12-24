using System;
using System.Windows.Threading;

namespace TaskWatch.Shell;

/// <summary>
/// タスクバーの動きを見張る。位置の変化やアプリの切り替えはイベントですぐに受け取り、
/// Explorer の再起動や設定の変更のように取りこぼすものは 1 秒ごとの確認で拾う。
/// </summary>
internal sealed class TaskbarWatcher : IDisposable
{
    private readonly DispatcherTimer _timer = new() { Interval = TimeSpan.FromSeconds(1) };
    private readonly Native.WinEventProc _callback; // 登録中に解放されないよう保持しておく
    private IntPtr _foregroundHook;
    private IntPtr _taskbarHook;
    private IntPtr _hookedTaskbar;

    public TaskbarWatcher()
    {
        _callback = OnWinEvent;
        _timer.Tick += (_, _) => Check();
    }

    /// <summary>直近に調べた状態。タスクバーがなければ null。</summary>
    public TaskbarInfo? Current { get; private set; }

    /// <summary>状態を調べ直すたびに発生する。変化がなくても発生する。</summary>
    public event Action? Checked;

    public void Start()
    {
        _foregroundHook = Native.SetWinEventHook(
            Native.EVENT_SYSTEM_FOREGROUND, Native.EVENT_SYSTEM_FOREGROUND,
            IntPtr.Zero, _callback, 0, 0, Native.WINEVENT_OUTOFCONTEXT);
        Check();
        _timer.Start();
    }

    public void Dispose()
    {
        _timer.Stop();
        Native.UnhookWinEvent(_foregroundHook);
        Unhook();
    }

    private void Check()
    {
        Current = TaskbarInfo.Read();
        var handle = Current?.Handle ?? IntPtr.Zero;
        if (handle != _hookedTaskbar)
        {
            Unhook();
            Hook(handle);
        }
        Checked?.Invoke();
    }

    private void Hook(IntPtr taskbar)
    {
        _hookedTaskbar = taskbar;
        if (taskbar == IntPtr.Zero) return;
        uint threadId = Native.GetWindowThreadProcessId(taskbar, out uint processId);
        _taskbarHook = Native.SetWinEventHook(
            Native.EVENT_OBJECT_LOCATIONCHANGE, Native.EVENT_OBJECT_LOCATIONCHANGE,
            IntPtr.Zero, _callback, processId, threadId, Native.WINEVENT_OUTOFCONTEXT);
    }

    private void Unhook()
    {
        if (_taskbarHook != IntPtr.Zero) Native.UnhookWinEvent(_taskbarHook);
        _taskbarHook = IntPtr.Zero;
        _hookedTaskbar = IntPtr.Zero;
    }

    private void OnWinEvent(
        IntPtr hook, uint eventType, IntPtr hwnd, int objectId, int childId, uint threadId, uint time)
    {
        if (eventType == Native.EVENT_SYSTEM_FOREGROUND) Check();
        else if (objectId == Native.OBJID_WINDOW && Current != null
            && (hwnd == Current.Handle || hwnd == Current.TrayHandle)) Check();
    }
}
