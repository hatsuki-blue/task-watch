using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using TaskWatch.Core;
using TaskWatch.Shell;
using TaskWatch.ViewModels;

namespace TaskWatch.Views;

/// <summary>
/// タスクバーに重ねて表示するウィンドウ。
/// タスクバーを所有者にすることで、常にタスクバーのすぐ手前に表示される。
/// 全画面のアプリを使っているときは、タスクバーと一緒に後ろへ隠れる。
/// </summary>
public partial class WidgetWindow : Window
{
    public static readonly DependencyProperty CellOrientationProperty = DependencyProperty.Register(
        nameof(CellOrientation), typeof(Orientation), typeof(WidgetWindow),
        new PropertyMetadata(Orientation.Horizontal));

    private readonly AppSettings _settings;
    private readonly TimerViewModel _timer;
    private TaskbarInfo _taskbar;
    private IntPtr _handle;
    private int _wheelDelta;

    // ドラッグ中の状態
    private Native.POINT _pressedAt;
    private PixelRect _pressedBounds;
    private bool _isDragging;

    internal WidgetWindow(
        TaskbarInfo taskbar, AppSettings settings, TimerViewModel timer, StopwatchViewModel stopwatch)
    {
        _taskbar = taskbar;
        _settings = settings;
        _timer = timer;
        InitializeComponent();
        TimerCell.Content = timer;
        StopwatchCell.Content = stopwatch;
        TaskbarHandle = taskbar.Handle;
        new WindowInteropHelper(this).Owner = taskbar.Handle;

        Cells.SizeChanged += (_, _) => UpdateBounds();
        MouseRightButtonUp += (_, _) => MenuRequested?.Invoke();
        UpdateVisibleCells();
    }

    /// <summary>時間の部分がクリックされたときに発生する。</summary>
    internal event Action<CellViewModel>? CellClicked;

    internal event Action? MenuRequested;

    /// <summary>ドラッグで位置が変わったときに発生する。</summary>
    internal event Action? Moved;

    /// <summary>このウィンドウを所有しているタスクバー。</summary>
    internal IntPtr TaskbarHandle { get; }

    /// <summary>区画の中身を並べる向き。</summary>
    public Orientation CellOrientation
    {
        get => (Orientation)GetValue(CellOrientationProperty);
        set => SetValue(CellOrientationProperty, value);
    }

    /// <summary>設定に合わせて、タイマーとストップウォッチのどちらを見せるかを切り替える。</summary>
    internal void UpdateVisibleCells()
    {
        TimerCell.Visibility = _settings.ShowTimer ? Visibility.Visible : Visibility.Collapsed;
        StopwatchCell.Visibility = _settings.ShowStopwatch ? Visibility.Visible : Visibility.Collapsed;
    }

    /// <summary>タスクバーの現在の状態に合わせて、大きさと位置を直す。</summary>
    internal void Follow(TaskbarInfo taskbar)
    {
        _taskbar = taskbar;
        UpdateBounds();

        var visibility = taskbar.IsHidden ? Visibility.Hidden : Visibility.Visible;
        if (Visibility != visibility) Visibility = visibility;
    }

    /// <summary>画面上での区画の位置を調べる。その区画が表示されていなければウィジェット全体の位置を返す。</summary>
    internal PixelRect GetCellBounds(CellViewModel cell)
    {
        var element = cell == TimerCell.Content ? TimerCell : StopwatchCell;
        if (!element.IsVisible) return GetBounds();
        var topLeft = element.PointToScreen(new Point(0, 0));
        var bottomRight = element.PointToScreen(new Point(element.ActualWidth, element.ActualHeight));
        return new PixelRect((int)topLeft.X, (int)topLeft.Y, (int)bottomRight.X, (int)bottomRight.Y);
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        _handle = new WindowInteropHelper(this).Handle;
        // クリックしても手前のアプリからフォーカスを奪わず、Alt+Tab にも出さない
        int style = Native.GetWindowLong(_handle, Native.GWL_EXSTYLE);
        Native.SetWindowLong(_handle, Native.GWL_EXSTYLE,
            style | Native.WS_EX_NOACTIVATE | Native.WS_EX_TOOLWINDOW);
        HwndSource.FromHwnd(_handle)!.AddHook(WndProc);
        UpdateBounds();
    }

    protected override void OnDpiChanged(DpiScale oldDpi, DpiScale newDpi)
    {
        base.OnDpiChanged(oldDpi, newDpi);
        Dispatcher.BeginInvoke(new Action(UpdateBounds), DispatcherPriority.Loaded);
    }

    private static IntPtr WndProc(IntPtr hwnd, int message, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (message != Native.WM_MOUSEACTIVATE) return IntPtr.Zero;
        handled = true;
        return (IntPtr)Native.MA_NOACTIVATE;
    }

    private void UpdateBounds()
    {
        if (_handle == IntPtr.Zero || _isDragging) return;

        double scale = VisualTreeHelper.GetDpi(this).DpiScaleX;
        bool vertical = _taskbar.IsVertical;
        double thickness = (vertical ? _taskbar.Bounds.Width : _taskbar.Bounds.Height) / scale;
        Cells.Orientation = CellOrientation = vertical ? Orientation.Vertical : Orientation.Horizontal;
        Cells.Width = vertical ? thickness : double.NaN;
        Cells.Height = vertical ? double.NaN : thickness;
        Cells.UpdateLayout();

        int length = (int)Math.Ceiling((vertical ? Cells.ActualHeight : Cells.ActualWidth) * scale);
        if (length <= 0) return;
        MoveTo(TaskbarLayout.PlaceWidget(
            _taskbar.Bounds, _taskbar.Tray, _taskbar.Edge, length,
            _settings.Anchor, (int)Math.Round(_settings.Offset * scale)));
    }

    private PixelRect GetBounds() =>
        Native.GetWindowRect(_handle, out var rect) ? rect.ToPixelRect() : default;

    private void MoveTo(PixelRect bounds)
    {
        if (bounds.Equals(GetBounds())) return;
        Native.SetWindowPos(_handle, IntPtr.Zero, bounds.Left, bounds.Top, bounds.Width, bounds.Height,
            Native.SWP_NOZORDER | Native.SWP_NOACTIVATE);
    }

    private void OnTimeMouseDown(object sender, MouseButtonEventArgs e)
    {
        Native.GetCursorPos(out _pressedAt);
        _pressedBounds = GetBounds();
        ((UIElement)sender).CaptureMouse();
    }

    private void OnTimeMouseMove(object sender, MouseEventArgs e)
    {
        if (((UIElement)sender).IsMouseCaptured) Drag();
    }

    /// <summary>押した位置からある程度動いていれば、その分だけウィジェットを動かす。</summary>
    private void Drag()
    {
        // ウィンドウ自体が動くので、ウィンドウ内の座標ではなく画面上の座標で比べる
        Native.GetCursorPos(out var cursor);
        bool vertical = _taskbar.IsVertical;
        int delta = vertical ? cursor.Y - _pressedAt.Y : cursor.X - _pressedAt.X;
        double scale = VisualTreeHelper.GetDpi(this).DpiScaleX;
        if (!_isDragging && Math.Abs(delta) < SystemParameters.MinimumHorizontalDragDistance * 2 * scale) return;

        _isDragging = true;
        int taskbarStart = vertical ? _taskbar.Bounds.Top : _taskbar.Bounds.Left;
        int start = (vertical ? _pressedBounds.Top : _pressedBounds.Left) + delta;
        MoveTo(TaskbarLayout.PlaceWidget(
            _taskbar.Bounds, _taskbar.Tray, _taskbar.Edge,
            vertical ? _pressedBounds.Height : _pressedBounds.Width, WidgetAnchor.Start, start - taskbarStart));
    }

    private void OnTimeMouseUp(object sender, MouseButtonEventArgs e)
    {
        var element = (FrameworkElement)sender;
        if (!element.IsMouseCaptured) return;
        Drag(); // 素早く動かすと移動の通知が間引かれるので、最後に離した位置に合わせる
        element.ReleaseMouseCapture();

        if (!_isDragging)
        {
            CellClicked?.Invoke((CellViewModel)element.DataContext);
            return;
        }

        _isDragging = false;
        var (anchor, offset) = TaskbarLayout.ToAnchor(_taskbar.Bounds, _taskbar.Tray, _taskbar.Edge, GetBounds());
        _settings.Anchor = anchor;
        _settings.Offset = offset / VisualTreeHelper.GetDpi(this).DpiScaleX;
        UpdateBounds();
        Moved?.Invoke();
    }

    private void OnTimeMouseWheel(object sender, MouseWheelEventArgs e)
    {
        if (((FrameworkElement)sender).DataContext != _timer) return;
        // タッチパッドは細かい量に分けて送ってくるので、1 目盛り分たまるごとに 1 分動かす
        _wheelDelta += e.Delta;
        int steps = _wheelDelta / Mouse.MouseWheelDeltaForOneLine;
        _wheelDelta %= Mouse.MouseWheelDeltaForOneLine;
        if (steps != 0) _timer.AddMinutes(steps);
    }
}
