using TaskWatch.Core;
using Xunit;

namespace TaskWatch.Tests;

public class TaskbarLayoutTests
{
    private static readonly PixelRect Monitor = new(0, 0, 1920, 1080);
    private static readonly PixelRect Bottom = new(0, 1032, 1920, 1080);
    private static readonly PixelRect Tray = new(1700, 1032, 1920, 1080);

    [Theory]
    [InlineData(0, 1032, 1920, 1080, TaskbarEdge.Bottom)]
    [InlineData(0, 0, 1920, 48, TaskbarEdge.Top)]
    [InlineData(0, 0, 62, 1080, TaskbarEdge.Left)]
    [InlineData(1858, 0, 1920, 1080, TaskbarEdge.Right)]
    [InlineData(0, 1078, 1920, 1126, TaskbarEdge.Bottom)] // 自動的に隠す: 2 ピクセルだけ見えている
    [InlineData(0, -46, 1920, 2, TaskbarEdge.Top)]
    public void タスクバーのある端を判定する(int left, int top, int right, int bottom, TaskbarEdge expected) =>
        Assert.Equal(expected, TaskbarLayout.DetectEdge(new PixelRect(left, top, right, bottom), Monitor));

    [Fact]
    public void 引っ込んでいるタスクバーを見分ける()
    {
        Assert.False(TaskbarLayout.IsHidden(Bottom, Monitor));
        Assert.True(TaskbarLayout.IsHidden(new PixelRect(0, 1078, 1920, 1126), Monitor));
        Assert.True(TaskbarLayout.IsHidden(new PixelRect(-60, 0, 2, 1080), Monitor));
    }

    [Fact]
    public void 既定では通知領域のすぐ隣に置く()
    {
        var widget = TaskbarLayout.PlaceWidget(Bottom, Tray, TaskbarEdge.Bottom, 260, WidgetAnchor.Tray, 0);
        Assert.Equal(new PixelRect(1440, 1032, 1700, 1080), widget);
    }

    [Fact]
    public void 縦置きのタスクバーでは通知領域の上に置く()
    {
        var taskbar = new PixelRect(0, 0, 62, 1080);
        var tray = new PixelRect(0, 900, 62, 1080);
        var widget = TaskbarLayout.PlaceWidget(taskbar, tray, TaskbarEdge.Left, 120, WidgetAnchor.Tray, 10);
        Assert.Equal(new PixelRect(0, 770, 62, 890), widget);
    }

    [Theory]
    [InlineData(WidgetAnchor.Tray, 5000, 0)]
    [InlineData(WidgetAnchor.Start, 5000, 1440)]
    [InlineData(WidgetAnchor.Start, 12, 12)]
    public void 保存した位置が画面に入らなくてもタスクバー内に収める(WidgetAnchor anchor, int offset, int expectedLeft)
    {
        var widget = TaskbarLayout.PlaceWidget(Bottom, Tray, TaskbarEdge.Bottom, 260, anchor, offset);
        Assert.Equal(expectedLeft, widget.Left);
    }

    [Fact]
    public void 通知領域が見つからないときや位置がおかしいときはタスクバーの端に寄せる()
    {
        Assert.Equal(1920, TaskbarLayout.PlaceWidget(Bottom, null, TaskbarEdge.Bottom, 260, WidgetAnchor.Tray, 0).Right);
        Assert.Equal(1920, TaskbarLayout.PlaceWidget(
            Bottom, new PixelRect(0, 0, 0, 0), TaskbarEdge.Bottom, 260, WidgetAnchor.Tray, 0).Right);
    }

    [Theory]
    [InlineData(1300, WidgetAnchor.Tray, 140)]
    [InlineData(40, WidgetAnchor.Start, 40)]
    [InlineData(0, WidgetAnchor.Start, 0)]
    [InlineData(1440, WidgetAnchor.Tray, 0)]
    public void ドラッグした位置は近いほうの端から測り_同じ場所に戻せる(int left, WidgetAnchor anchor, int offset)
    {
        var dragged = PixelRect.FromSize(left, 1032, 260, 48);
        var result = TaskbarLayout.ToAnchor(Bottom, Tray, TaskbarEdge.Bottom, dragged);
        Assert.Equal((anchor, offset), result);
        Assert.Equal(dragged, TaskbarLayout.PlaceWidget(
            Bottom, Tray, TaskbarEdge.Bottom, 260, result.Anchor, result.Offset));
    }

    [Theory]
    [InlineData(TaskbarEdge.Bottom, 0, 1032, 1920, 1080, 1440, 1032, 1700, 1080, 1410, 632)]
    [InlineData(TaskbarEdge.Top, 0, 0, 1920, 48, 1440, 0, 1700, 48, 1410, 48)]
    [InlineData(TaskbarEdge.Left, 0, 0, 62, 1080, 0, 700, 62, 820, 62, 560)]
    [InlineData(TaskbarEdge.Right, 1858, 0, 1920, 1080, 1858, 700, 1920, 820, 1538, 560)]
    [InlineData(TaskbarEdge.Bottom, 0, 1032, 1920, 1080, 1800, 1032, 1920, 1080, 1600, 632)] // 右端からはみ出さない
    [InlineData(TaskbarEdge.Bottom, 0, 1032, 1920, 1080, 0, 1032, 120, 1080, 0, 632)]        // 左端からはみ出さない
    public void パネルはタスクバーの内側に_画面からはみ出さずに開く(
        TaskbarEdge edge, int l, int t, int r, int b, int tl, int tt, int tr, int tb, int left, int top)
    {
        var panel = TaskbarLayout.PlacePanel(
            Monitor, new PixelRect(l, t, r, b), edge, new PixelRect(tl, tt, tr, tb), 320, 400);
        Assert.Equal(PixelRect.FromSize(left, top, 320, 400), panel);
    }
}
