using System;

namespace TaskWatch.Core;

public enum CountdownState
{
    /// <summary>開始待ち。時間を設定できる。</summary>
    Ready,
    Running,
    Paused,
    /// <summary>時間切れ。リセットか延長されるまでこの状態のまま。</summary>
    Finished,
}

/// <summary>カウントダウンタイマー。</summary>
public sealed class CountdownTimer
{
    public static readonly TimeSpan MaxDuration = new(99, 59, 59);

    private readonly IClock _clock;
    private TimeSpan _remaining; // 計測中は _since の時点での残り時間
    private TimeSpan _since;
    private TimeSpan _total;     // 延長分も含めた全体の長さ。進み具合の計算に使う

    public CountdownTimer(IClock clock, TimeSpan duration)
    {
        _clock = clock;
        SetDuration(duration);
    }

    /// <summary>時間切れになったときに 1 度だけ発生する。</summary>
    public event EventHandler? Finished;

    public CountdownState State { get; private set; } = CountdownState.Ready;

    /// <summary>設定時間。リセットするとこの長さに戻る。</summary>
    public TimeSpan Duration { get; private set; }

    public TimeSpan Remaining => State == CountdownState.Running
        ? Clamp(_remaining - (_clock.Now - _since))
        : _remaining;

    /// <summary>残り時間の割合。1 から始まり、時間切れで 0 になる。</summary>
    public double Progress => _total > TimeSpan.Zero ? (double)Remaining.Ticks / _total.Ticks : 0;

    /// <summary>設定時間を変える。開始待ちのときだけ有効。</summary>
    public void SetDuration(TimeSpan duration)
    {
        if (State != CountdownState.Ready) return;
        Duration = Clamp(duration);
        _remaining = _total = Duration;
    }

    /// <summary>開始、一時停止、再開を切り替える。時間切れのときはリセットする。</summary>
    public void Toggle()
    {
        switch (State)
        {
            case CountdownState.Running: Pause(); break;
            case CountdownState.Finished: Reset(); break;
            default: Start(); break;
        }
    }

    public void Start()
    {
        if (State is CountdownState.Running or CountdownState.Finished) return;
        if (_remaining <= TimeSpan.Zero) return;
        _since = _clock.Now;
        State = CountdownState.Running;
    }

    public void Pause()
    {
        Update();
        if (State != CountdownState.Running) return;
        _remaining = Remaining;
        State = CountdownState.Paused;
    }

    public void Reset()
    {
        State = CountdownState.Ready;
        _remaining = _total = Duration;
    }

    /// <summary>
    /// 残り時間を延ばす。設定時間は変えないので、リセットすれば元の長さに戻る。
    /// 時間切れのあとに呼ぶと、延ばした分だけもう一度計り始める。
    /// </summary>
    public void Extend(TimeSpan amount)
    {
        if (amount <= TimeSpan.Zero || State == CountdownState.Ready) return;

        var before = Remaining;
        _remaining = Clamp(before + amount);
        _since = _clock.Now;

        if (State == CountdownState.Finished)
        {
            _total = _remaining;
            State = CountdownState.Running;
        }
        else
        {
            _total += _remaining - before;
        }
    }

    /// <summary>時間切れになったかを確かめる。計測中は定期的に呼び出す。</summary>
    public void Update()
    {
        if (State != CountdownState.Running || Remaining > TimeSpan.Zero) return;
        _remaining = TimeSpan.Zero;
        State = CountdownState.Finished;
        Finished?.Invoke(this, EventArgs.Empty);
    }

    private static TimeSpan Clamp(TimeSpan value) =>
        value < TimeSpan.Zero ? TimeSpan.Zero : value > MaxDuration ? MaxDuration : value;
}
