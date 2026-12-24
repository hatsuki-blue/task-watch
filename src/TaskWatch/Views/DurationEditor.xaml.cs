using System;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using TaskWatch.Core;

namespace TaskWatch.Views;

/// <summary>時間、分、秒を入力する欄。キー入力、上下ボタン、上下キー、マウスホイールで変えられる。</summary>
public partial class DurationEditor : UserControl
{
    public static readonly DependencyProperty ValueProperty = DependencyProperty.Register(
        nameof(Value), typeof(TimeSpan), typeof(DurationEditor),
        new FrameworkPropertyMetadata(
            TimeSpan.Zero, FrameworkPropertyMetadataOptions.BindsTwoWayByDefault,
            (editor, _) => ((DurationEditor)editor).ShowValue()));

    private readonly TextBox[] _fields;
    private bool _isUpdating;

    public DurationEditor()
    {
        InitializeComponent();
        _fields = new[] { Hours, Minutes, Seconds };
        foreach (var field in _fields)
        {
            field.TextChanged += (_, _) => ReadValue();
            field.GotKeyboardFocus += (_, _) => field.SelectAll();
            field.LostKeyboardFocus += (_, _) => ShowValue(); // 「90 分」と入力されたら「1 時間 30 分」に直す
            field.PreviewMouseLeftButtonDown += OnFieldMouseDown;
            field.PreviewTextInput += (_, e) => e.Handled = !e.Text.All(IsDigit);
            field.PreviewKeyDown += OnFieldKeyDown;
            DataObject.AddPastingHandler(field, OnPasting);
        }
        ShowValue();
    }

    public TimeSpan Value
    {
        get => (TimeSpan)GetValue(ValueProperty);
        set => SetValue(ValueProperty, value);
    }

    /// <summary>すぐに打ち込めるように、分の欄を選択する。</summary>
    public void FocusMinutes() => Minutes.Focus();

    private void ShowValue()
    {
        if (_isUpdating) return;
        _isUpdating = true;
        Hours.Text = ((int)Value.TotalHours).ToString("00", CultureInfo.InvariantCulture);
        Minutes.Text = Value.Minutes.ToString("00", CultureInfo.InvariantCulture);
        Seconds.Text = Value.Seconds.ToString("00", CultureInfo.InvariantCulture);
        _isUpdating = false;
    }

    private void ReadValue()
    {
        if (_isUpdating) return;
        _isUpdating = true; // 入力の途中で欄を書き換えない
        Value = new TimeSpan(Parse(Hours), Parse(Minutes), Parse(Seconds));
        _isUpdating = false;
    }

    private static int Parse(TextBox field) =>
        int.TryParse(field.Text, NumberStyles.None, CultureInfo.InvariantCulture, out int value) ? value : 0;

    private static bool IsDigit(char c) => c is >= '0' and <= '9';

    private void Step(object source, int direction)
    {
        var column = (FrameworkElement)source;
        var step = TimeSpan.FromSeconds(int.Parse((string)column.Tag, CultureInfo.InvariantCulture) * direction);
        var value = Value + step;
        if (value >= TimeSpan.Zero && value <= CountdownTimer.MaxDuration) Value = value;
    }

    private void OnUp(object sender, RoutedEventArgs e) => Step(((FrameworkElement)sender).Parent, 1);

    private void OnDown(object sender, RoutedEventArgs e) => Step(((FrameworkElement)sender).Parent, -1);

    private void OnMouseWheel(object sender, MouseWheelEventArgs e)
    {
        Step(sender, Math.Sign(e.Delta));
        e.Handled = true;
    }

    private void OnFieldKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key is not (Key.Up or Key.Down)) return;
        Step(((FrameworkElement)sender).Parent, e.Key == Key.Up ? 1 : -1);
        ((TextBox)sender).SelectAll();
        e.Handled = true;
    }

    private static void OnFieldMouseDown(object sender, MouseButtonEventArgs e)
    {
        // 最初のクリックでは全体を選択し、そのまま打てば置き換わるようにする
        var field = (TextBox)sender;
        if (field.IsKeyboardFocusWithin) return;
        field.Focus();
        e.Handled = true;
    }

    private static void OnPasting(object sender, DataObjectPastingEventArgs e)
    {
        if (e.DataObject.GetData(DataFormats.UnicodeText) is not string text || !text.All(IsDigit)) e.CancelCommand();
    }
}
