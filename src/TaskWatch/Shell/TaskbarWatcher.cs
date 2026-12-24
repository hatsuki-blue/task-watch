using System;
using System.Windows.Threading;

namespace TaskWatch.Shell;

/// <summary>
/// タスクバーの動きを見張る。位置と重なり順の変化はイベントですぐに受け取り、
/// Explorer の再起動や設定の変更のように取りこぼすものは 1 秒ごとの確認で拾う。
/// </summary>
internal sealed class TaskbarWatcher : IDisposable
{
    private readonly DispatcherTimer _timer = new() { Interval = TimeSpan.FromSeconds(1) };
    private readonly Native.WinEventProc _callback; // 登録中に解放されないよう保持しておく
    private readonly IntPtr _desktop = Native.GetDesktopWindow();
    private IntPtr _hook;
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
        Check();
        _timer.Start();
    }

    public void Dispose()
    {
        _timer.Stop();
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
        _hook = Native.SetWinEventHook(
            Native.EVENT_OBJECT_REORDER, Native.EVENT_OBJECT_LOCATIONCHANGE,
            IntPtr.Zero, _callback, processId, threadId, Native.WINEVENT_OUTOFCONTEXT);
    }

    private void Unhook()
    {
        if (_hook != IntPtr.Zero) Native.UnhookWinEvent(_hook);
        _hook = IntPtr.Zero;
        _hookedTaskbar = IntPtr.Zero;
    }

    private void OnWinEvent(
        IntPtr hook, uint eventType, IntPtr hwnd, int objectId, int childId, uint threadId, uint time)
    {
        // 重なり順の変化は、親であるデスクトップの「並べ替え」として届く
        bool isChange = eventType == Native.EVENT_OBJECT_REORDER ? hwnd == _desktop
            : eventType == Native.EVENT_OBJECT_LOCATIONCHANGE && objectId == Native.OBJID_WINDOW
                && Current != null && (hwnd == Current.Handle || hwnd == Current.TrayHandle);
        if (isChange) Check();
    }
}
