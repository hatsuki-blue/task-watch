using System;
using System.Diagnostics;

namespace TaskWatch.Core;

/// <summary>経過時間を測るための、巻き戻らない時計。</summary>
public interface IClock
{
    TimeSpan Now { get; }
}

/// <summary>
/// 高精度カウンターを使う時計。PC の時刻が変更されても影響を受けず、
/// スリープしていた時間も経過時間に含まれる。
/// </summary>
public sealed class SystemClock : IClock
{
    private readonly Stopwatch _stopwatch = Stopwatch.StartNew();

    public TimeSpan Now => _stopwatch.Elapsed;
}
