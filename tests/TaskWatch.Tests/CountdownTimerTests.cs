using System;
using TaskWatch.Core;
using Xunit;

namespace TaskWatch.Tests;

public class CountdownTimerTests
{
    private readonly FakeClock _clock = new();
    private readonly CountdownTimer _timer;
    private int _finishedCount;

    public CountdownTimerTests()
    {
        _timer = new CountdownTimer(_clock, Seconds(60));
        _timer.Finished += (_, _) => _finishedCount++;
    }

    private static TimeSpan Seconds(double value) => TimeSpan.FromSeconds(value);

    private void Advance(double seconds)
    {
        _clock.Advance(seconds);
        _timer.Update();
    }

    [Fact]
    public void 開始すると残り時間が減る()
    {
        Advance(10);
        Assert.Equal(Seconds(60), _timer.Remaining);

        _timer.Start();
        Advance(15);
        Assert.Equal(Seconds(45), _timer.Remaining);
        Assert.Equal(0.75, _timer.Progress, 6);
    }

    [Fact]
    public void 一時停止中は減らず_再開すると続きから減る()
    {
        _timer.Toggle();
        Advance(20);
        _timer.Toggle();
        Assert.Equal(CountdownState.Paused, _timer.State);

        Advance(1000);
        Assert.Equal(Seconds(40), _timer.Remaining);

        _timer.Toggle();
        Advance(10);
        Assert.Equal(Seconds(30), _timer.Remaining);
    }

    [Fact]
    public void 時間切れは一度だけ通知され_残りは0で止まる()
    {
        _timer.Start();
        Advance(59.9);
        Assert.Equal(0, _finishedCount);

        Advance(0.1);
        Advance(100);
        Assert.Equal(CountdownState.Finished, _timer.State);
        Assert.Equal(TimeSpan.Zero, _timer.Remaining);
        Assert.Equal(1, _finishedCount);
    }

    [Fact]
    public void スリープなどで時間が飛んでも時間切れになる()
    {
        _timer.Start();
        Advance(100000);
        Assert.Equal(CountdownState.Finished, _timer.State);
        Assert.Equal(1, _finishedCount);
    }

    [Fact]
    public void 時間切れの直後に一時停止しても時間切れとして扱う()
    {
        _timer.Start();
        _clock.Advance(61); // Update が呼ばれる前に一時停止ボタンが押された場合
        _timer.Pause();
        Assert.Equal(CountdownState.Finished, _timer.State);
        Assert.Equal(1, _finishedCount);
    }

    [Fact]
    public void 時間切れのあとの切り替えはリセットになり_もう一度使える()
    {
        _timer.Start();
        Advance(60);
        _timer.Toggle();
        Assert.Equal(CountdownState.Ready, _timer.State);
        Assert.Equal(Seconds(60), _timer.Remaining);

        _timer.Toggle();
        Advance(60);
        Assert.Equal(2, _finishedCount);
    }

    [Fact]
    public void リセットすると設定時間に戻る()
    {
        _timer.Start();
        Advance(30);
        _timer.Reset();
        Advance(30);
        Assert.Equal(CountdownState.Ready, _timer.State);
        Assert.Equal(Seconds(60), _timer.Remaining);
    }

    [Fact]
    public void 計測中や一時停止中は設定時間を変えられない()
    {
        _timer.Start();
        _timer.SetDuration(Seconds(5));
        Assert.Equal(Seconds(60), _timer.Duration);
        _timer.Pause();
        _timer.SetDuration(Seconds(5));
        Assert.Equal(Seconds(60), _timer.Duration);
        Assert.Equal(Seconds(60), _timer.Remaining);
    }

    [Fact]
    public void 計測中に延長しても設定時間は変わらない()
    {
        _timer.Start();
        Advance(30);
        _timer.Extend(Seconds(60));
        Assert.Equal(Seconds(90), _timer.Remaining);
        Assert.Equal(0.75, _timer.Progress, 6); // 全体 120 秒のうち残り 90 秒

        Advance(10);
        Assert.Equal(Seconds(80), _timer.Remaining);
        _timer.Reset();
        Assert.Equal(Seconds(60), _timer.Remaining);
    }

    [Fact]
    public void 一時停止中に延長しても止まったまま()
    {
        _timer.Start();
        Advance(30);
        _timer.Pause();
        _timer.Extend(Seconds(60));
        Advance(10);
        Assert.Equal(CountdownState.Paused, _timer.State);
        Assert.Equal(Seconds(90), _timer.Remaining);
    }

    [Fact]
    public void 時間切れのあとに延長すると延ばした分を計り直す()
    {
        _timer.Start();
        Advance(75);
        _timer.Extend(Seconds(30));
        Assert.Equal(CountdownState.Running, _timer.State);
        Assert.Equal(Seconds(30), _timer.Remaining);
        Assert.Equal(1, _timer.Progress, 6);

        Advance(30);
        Assert.Equal(2, _finishedCount);
    }

    [Fact]
    public void 開始待ちのときの延長は無視される()
    {
        _timer.Extend(Seconds(30));
        Assert.Equal(Seconds(60), _timer.Remaining);
        Assert.Equal(CountdownState.Ready, _timer.State);
    }

    [Fact]
    public void 時間が0のときは開始しない()
    {
        _timer.SetDuration(TimeSpan.Zero);
        _timer.Start();
        Assert.Equal(CountdownState.Ready, _timer.State);
        Assert.Equal(0, _timer.Progress);
    }

    [Fact]
    public void 範囲外の時間は上限と下限に収める()
    {
        _timer.SetDuration(TimeSpan.FromDays(100));
        Assert.Equal(CountdownTimer.MaxDuration, _timer.Duration);
        _timer.SetDuration(Seconds(-1));
        Assert.Equal(TimeSpan.Zero, _timer.Duration);
    }
}
