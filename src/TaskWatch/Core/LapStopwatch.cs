using System;
using System.Collections.Generic;

namespace TaskWatch.Core;

/// <summary>ラップの記録。</summary>
public sealed class Lap
{
    public Lap(int number, TimeSpan time, TimeSpan total)
    {
        Number = number;
        Time = time;
        Total = total;
    }

    public int Number { get; }

    /// <summary>直前のラップからの時間。</summary>
    public TimeSpan Time { get; }

    /// <summary>計測開始からの時間。</summary>
    public TimeSpan Total { get; }
}

/// <summary>ラップを記録できるストップウォッチ。</summary>
public sealed class LapStopwatch
{
    private readonly IClock _clock;
    private readonly List<Lap> _laps = new();
    private TimeSpan _elapsed; // 計測中は _since の時点での経過時間
    private TimeSpan _since;

    public LapStopwatch(IClock clock) => _clock = clock;

    public bool IsRunning { get; private set; }

    public TimeSpan Elapsed => IsRunning ? _elapsed + (_clock.Now - _since) : _elapsed;

    public IReadOnlyList<Lap> Laps => _laps;

    public void Toggle()
    {
        if (IsRunning) Pause();
        else Start();
    }

    public void Start()
    {
        if (IsRunning) return;
        _since = _clock.Now;
        IsRunning = true;
    }

    public void Pause()
    {
        _elapsed = Elapsed;
        IsRunning = false;
    }

    public void Reset()
    {
        IsRunning = false;
        _elapsed = TimeSpan.Zero;
        _laps.Clear();
    }

    /// <summary>ラップを記録する。計測中でなければ何もせず null を返す。</summary>
    public Lap? AddLap()
    {
        if (!IsRunning) return null;
        var total = Elapsed;
        var previous = _laps.Count > 0 ? _laps[_laps.Count - 1].Total : TimeSpan.Zero;
        var lap = new Lap(_laps.Count + 1, total - previous, total);
        _laps.Add(lap);
        return lap;
    }
}
