using System;
using System.Threading;

namespace TaskWatch.Shell;

/// <summary>二重起動を防ぐ。2 つ目を起動すると、すでに動いているほうに知らせる。</summary>
internal sealed class SingleInstance : IDisposable
{
    private readonly Mutex _mutex;
    private readonly EventWaitHandle _signal =
        new(false, EventResetMode.AutoReset, @"Local\TaskWatch.Activate");
    private RegisteredWaitHandle? _wait;

    public SingleInstance()
    {
        _mutex = new Mutex(false, @"Local\TaskWatch", out bool created);
        IsFirst = created;
    }

    public bool IsFirst { get; }

    /// <summary>すでに動いているほうに、もう一度起動されたことを知らせる。</summary>
    public void NotifyFirst()
    {
        const int anyProcess = -1;
        Native.AllowSetForegroundWindow(anyProcess); // 相手がパネルを手前に出せるようにする
        _signal.Set();
    }

    /// <summary>もう一度起動されたときの処理を登録する。別のスレッドから呼ばれる。</summary>
    public void OnNotified(Action action) =>
        _wait = ThreadPool.RegisterWaitForSingleObject(
            _signal, (_, _) => action(), null, Timeout.Infinite, executeOnlyOnce: false);

    public void Dispose()
    {
        _wait?.Unregister(null);
        _signal.Dispose();
        _mutex.Dispose();
    }
}
