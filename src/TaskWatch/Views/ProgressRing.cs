using System;
using System.Windows;
using System.Windows.Media;

namespace TaskWatch.Views;

/// <summary>残り時間の割合を示す円。時計の針と同じように、真上から時計回りに消えていく。</summary>
public sealed class ProgressRing : FrameworkElement
{
    public static readonly DependencyProperty ValueProperty = Register(nameof(Value), 0.0);
    public static readonly DependencyProperty ThicknessProperty = Register(nameof(Thickness), 6.0);
    public static readonly DependencyProperty StrokeProperty = Register<Brush?>(nameof(Stroke), null);
    public static readonly DependencyProperty TrackProperty = Register<Brush?>(nameof(Track), null);

    /// <summary>割合（0〜1）。</summary>
    public double Value
    {
        get => (double)GetValue(ValueProperty);
        set => SetValue(ValueProperty, value);
    }

    public double Thickness
    {
        get => (double)GetValue(ThicknessProperty);
        set => SetValue(ThicknessProperty, value);
    }

    public Brush? Stroke
    {
        get => (Brush?)GetValue(StrokeProperty);
        set => SetValue(StrokeProperty, value);
    }

    /// <summary>円全体の下地の色。</summary>
    public Brush? Track
    {
        get => (Brush?)GetValue(TrackProperty);
        set => SetValue(TrackProperty, value);
    }

    protected override void OnRender(DrawingContext context)
    {
        var center = new Point(ActualWidth / 2, ActualHeight / 2);
        double radius = (Math.Min(ActualWidth, ActualHeight) - Thickness) / 2;
        if (radius <= 0) return;

        context.DrawEllipse(null, new Pen(Track, Thickness), center, radius, radius);
        if (Value <= 0) return;

        var pen = new Pen(Stroke, Thickness) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
        if (Value >= 1)
        {
            context.DrawEllipse(null, pen, center, radius, radius);
            return;
        }

        double angle = (1 - Value) * 2 * Math.PI; // 消えた部分の終わり。残りはここから真上まで
        var arc = new StreamGeometry();
        using (var path = arc.Open())
        {
            path.BeginFigure(
                new Point(center.X + radius * Math.Sin(angle), center.Y - radius * Math.Cos(angle)),
                isFilled: false, isClosed: false);
            path.ArcTo(
                new Point(center.X, center.Y - radius), new Size(radius, radius), 0,
                isLargeArc: Value > 0.5, SweepDirection.Clockwise, isStroked: true, isSmoothJoin: true);
        }
        context.DrawGeometry(null, pen, arc);
    }

    private static DependencyProperty Register<T>(string name, T defaultValue) => DependencyProperty.Register(
        name, typeof(T), typeof(ProgressRing),
        new FrameworkPropertyMetadata(defaultValue, FrameworkPropertyMetadataOptions.AffectsRender));
}
