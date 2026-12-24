using System;
using TaskWatch.Core;
using Xunit;

namespace TaskWatch.Tests;

public class TimeTextTests
{
    [Theory]
    [InlineData(300, "05:00")]
    [InlineData(299.999, "05:00")]
    [InlineData(299, "04:59")]
    [InlineData(0.001, "00:01")]
    [InlineData(0, "00:00")]
    [InlineData(3600, "1:00:00")]
    [InlineData(3599.5, "1:00:00")]
    [InlineData(359999, "99:59:59")]
    public void タイマーは秒を切り上げて表示する(double seconds, string expected) =>
        Assert.Equal(expected, TimeText.Countdown(TimeSpan.FromMilliseconds(seconds * 1000)));

    [Theory]
    [InlineData(0, "00:00", ".0", ".00")]
    [InlineData(12.349, "00:12", ".3", ".34")]
    [InlineData(59.999, "00:59", ".9", ".99")]
    [InlineData(3661.05, "1:01:01", ".0", ".05")]
    [InlineData(360000, "100:00:00", ".0", ".00")]
    public void ストップウォッチは端数を切り捨てて表示する(double seconds, string main, string tenths, string hundredths)
    {
        var elapsed = TimeSpan.FromMilliseconds(seconds * 1000);
        Assert.Equal(main, TimeText.Elapsed(elapsed));
        Assert.Equal(tenths, TimeText.Tenths(elapsed));
        Assert.Equal(hundredths, TimeText.Hundredths(elapsed));
    }

    [Theory]
    [InlineData(300, "5分")]
    [InlineData(90, "1分30秒")]
    [InlineData(5400, "1時間30分")]
    [InlineData(3605, "1時間5秒")]
    [InlineData(45, "45秒")]
    [InlineData(0, "0秒")]
    [InlineData(359999, "99時間59分59秒")]
    public void 言葉での表記(int seconds, string expected) =>
        Assert.Equal(expected, TimeText.InWords(TimeSpan.FromSeconds(seconds)));
}
