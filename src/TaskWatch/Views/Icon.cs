using System;
using System.Windows;
using System.Windows.Documents;
using System.Windows.Media;

namespace TaskWatch.Views;

/// <summary>アイコンを文字色で描く要素。</summary>
public sealed class Icon : FrameworkElement
{
    private const double GridSize = 16;

    public static readonly DependencyProperty DataProperty = DependencyProperty.Register(
        nameof(Data), typeof(IconData), typeof(Icon),
        new FrameworkPropertyMetadata(null, FrameworkPropertyMetadataOptions.AffectsRender));

    // 親の文字色をそのまま受け継ぐ
    public static readonly DependencyProperty ForegroundProperty = TextElement.ForegroundProperty.AddOwner(
        typeof(Icon),
        new FrameworkPropertyMetadata(
            Brushes.Black,
            FrameworkPropertyMetadataOptions.Inherits | FrameworkPropertyMetadataOptions.AffectsRender));

    public Icon()
    {
        Width = Height = GridSize;
        IsHitTestVisible = false;
    }

    public IconData? Data
    {
        get => (IconData?)GetValue(DataProperty);
        set => SetValue(DataProperty, value);
    }

    public Brush Foreground
    {
        get => (Brush)GetValue(ForegroundProperty);
        set => SetValue(ForegroundProperty, value);
    }

    protected override void OnRender(DrawingContext context)
    {
        if (Data == null) return;
        double scale = Math.Min(ActualWidth, ActualHeight) / GridSize;
        var pen = new Pen(Foreground, Data.IsSolid ? 1 : 1.2)
        {
            LineJoin = PenLineJoin.Round,
            StartLineCap = PenLineCap.Round,
            EndLineCap = PenLineCap.Round,
        };
        context.PushTransform(new ScaleTransform(scale, scale));
        context.DrawGeometry(Data.IsSolid ? Foreground : null, pen, Data.Geometry);
        context.Pop();
    }
}
