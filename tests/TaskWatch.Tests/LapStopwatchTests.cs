using System;
using System.Linq;
using TaskWatch.Core;
using Xunit;

namespace TaskWatch.Tests;

public class LapStopwatchTests
{
    private readonly FakeClock _clock = new();
    private readonly LapStopwatch _stopwatch;

    public LapStopwatchTests() => _stopwatch = new LapStopwatch(_clock);

    private static TimeSpan Seconds(double value) => TimeSpan.FromSeconds(value);

    [Fact]
    public void 計測した時間だけが積み上がる()
    {
        _stopwatch.Toggle();
        _clock.Advance(1.5);
        _stopwatch.Toggle();
        _clock.Advance(100);
        Assert.Equal(Seconds(1.5), _stopwatch.Elapsed);

        _stopwatch.Toggle();
        _clock.Advance(2);
        Assert.Equal(Seconds(3.5), _stopwatch.Elapsed);
        Assert.True(_stopwatch.IsRunning);
    }

    [Fact]
    public void 計測中に開始を重ねても経過時間は失われない()
    {
        _stopwatch.Start();
        _clock.Advance(3);
        _stopwatch.Start();
        _clock.Advance(1);
        Assert.Equal(Seconds(4), _stopwatch.Elapsed);
    }

    [Fact]
    public void ラップは直前からの時間と合計を記録する()
    {
        _stopwatch.Start();
        _clock.Advance(4);
        _stopwatch.AddLap();
        _clock.Advance(3);
        _stopwatch.Pause();
        _clock.Advance(50);
        _stopwatch.Start();
        _clock.Advance(1);
        _stopwatch.AddLap();

        Assert.Equal(new[] { 1, 2 }, _stopwatch.Laps.Select(lap => lap.Number));
        Assert.Equal(new[] { Seconds(4), Seconds(4) }, _stopwatch.Laps.Select(lap => lap.Time));
        Assert.Equal(new[] { Seconds(4), Seconds(8) }, _stopwatch.Laps.Select(lap => lap.Total));
    }

    [Fact]
    public void 止まっているときはラップを記録しない()
    {
        Assert.Null(_stopwatch.AddLap());
        _stopwatch.Start();
        _stopwatch.Pause();
        Assert.Null(_stopwatch.AddLap());
        Assert.Empty(_stopwatch.Laps);
    }

    [Fact]
    public void リセットすると時間もラップも消える()
    {
        _stopwatch.Start();
        _clock.Advance(5);
        _stopwatch.AddLap();
        _stopwatch.Reset();
        _clock.Advance(5);
        Assert.False(_stopwatch.IsRunning);
        Assert.Equal(TimeSpan.Zero, _stopwatch.Elapsed);
        Assert.Empty(_stopwatch.Laps);
    }
}
