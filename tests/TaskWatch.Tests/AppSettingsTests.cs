using System;
using System.Globalization;
using TaskWatch.Core;
using Xunit;

namespace TaskWatch.Tests;

public class AppSettingsTests
{
    [Fact]
    public void 保存した内容をそのまま読み戻せる()
    {
        var saved = new AppSettings
        {
            TimerDuration = new TimeSpan(1, 2, 3),
            ShowTimer = false,
            ShowStopwatch = true,
            SideBySide = true,
            PlaySound = false,
            Anchor = WidgetAnchor.Start,
            Offset = 123.4,
        };

        var loaded = AppSettings.Parse(saved.ToString());

        Assert.Equal(saved.TimerDuration, loaded.TimerDuration);
        Assert.False(loaded.ShowTimer);
        Assert.True(loaded.ShowStopwatch);
        Assert.True(loaded.SideBySide);
        Assert.False(loaded.PlaySound);
        Assert.Equal(WidgetAnchor.Start, loaded.Anchor);
        Assert.Equal(123.4, loaded.Offset);
    }

    [Fact]
    public void 小数点にカンマを使う地域でも読み戻せる()
    {
        var original = CultureInfo.CurrentCulture;
        try
        {
            CultureInfo.CurrentCulture = new CultureInfo("de-DE");
            Assert.Equal(12.5, AppSettings.Parse(new AppSettings { Offset = 12.5 }.ToString()).Offset);
        }
        finally
        {
            CultureInfo.CurrentCulture = original;
        }
    }

    [Theory]
    [InlineData("")]
    [InlineData("こわれたファイル\n===\n=5\nTimerDuration\nTimerDuration=abc\nUnknown=1")]
    [InlineData("TimerDuration=0\nShowTimer=yes\nPlaySound=\nAnchor=Middle\nOffset=-5")]
    [InlineData("TimerDuration=99999999999999\nOffset=NaN")]
    public void 壊れた設定は既定値になる(string text)
    {
        var settings = AppSettings.Parse(text);
        Assert.Equal(TimeSpan.FromMinutes(5), settings.TimerDuration);
        Assert.True(settings.ShowTimer);
        Assert.True(settings.ShowStopwatch);
        Assert.False(settings.SideBySide);
        Assert.True(settings.PlaySound);
        Assert.Equal(WidgetAnchor.Tray, settings.Anchor);
        Assert.Equal(0, settings.Offset);
    }

    [Fact]
    public void 両方とも非表示の設定は両方表示に直す()
    {
        var settings = AppSettings.Parse("ShowTimer=False\r\nShowStopwatch=False\r\n");
        Assert.True(settings.ShowTimer);
        Assert.True(settings.ShowStopwatch);
    }
}
