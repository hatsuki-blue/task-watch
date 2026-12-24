using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using TaskWatch.Core;
using TaskWatch.Shell;
using TaskWatch.ViewModels;

namespace TaskWatch.Views;

/// <summary>ウィジェットの区画の並べ方。</summary>
public enum CellLayout
{
    /// <summary>横に並べて大きく表示する。</summary>
    Wide,
    /// <summary>2 段に重ねて幅を抑える。</summary>
    Compact,
    /// <summary>縦置きの細いタスクバー用。時間の下にボタンを置く。</summary>
    Narrow,
}

/// <summary>
/// タスクバーに重ねて表示するウィンドウ。
/// タスクバーを所有者にすることで、スタートメニューを開いたときなども一緒に手前へ出る。
/// </summary>
public partial class WidgetWindow : Window
{
    public static readonly DependencyProperty CellLayoutProperty = DependencyProperty.Register(
        nameof(CellLayout), typeof(CellLayout), typeof(WidgetWindow), new PropertyMetadata(CellLayout.Wide));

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
        ApplySettings();
    }

    /// <summary>時間の部分がクリックされたときに発生する。</summary>
    internal event Action<CellViewModel>? CellClicked;

    internal event Action? MenuRequested;

    /// <summary>ドラッグで位置が変わったときに発生する。</summary>
    internal event Action? Moved;

    /// <summary>このウィンドウを所有しているタスクバー。</summary>
    internal IntPtr TaskbarHandle { get; }

    public CellLayout CellLayout
    {
        get => (CellLayout)GetValue(CellLayoutProperty);
        set => SetValue(CellLayoutProperty, value);
    }

    /// <summary>表示する区画や並べ方の設定を反映する。</summary>
    internal void ApplySettings()
    {
        TimerCell.Visibility = _settings.ShowTimer ? Visibility.Visible : Visibility.Collapsed;
        StopwatchCell.Visibility = _settings.ShowStopwatch ? Visibility.Visible : Visibility.Collapsed;
        UpdateBounds();
    }

    /// <summary>タスクバーの現在の状態に合わせて、大きさと位置を直す。</summary>
    internal void Follow(TaskbarInfo taskbar)
    {
        _taskbar = taskbar;
        UpdateBounds();

        var visibility = taskbar.IsHidden ? Visibility.Hidden : Visibility.Visible;
        if (Visibility != visibility) Visibility = visibility;
        StayInFrontOfTaskbar();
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
        ArrangeCells(vertical, (vertical ? _taskbar.Bounds.Width : _taskbar.Bounds.Height) / scale);

        int length = (int)Math.Ceiling((vertical ? Cells.ActualHeight : Cells.ActualWidth) * scale);
        if (length <= 0) return;
        MoveTo(TaskbarLayout.PlaceWidget(
            _taskbar.Bounds, _taskbar.Tray, _taskbar.Edge, length,
            _settings.Anchor, (int)Math.Round(_settings.Offset * scale)));
    }

    /// <summary>タスクバーの向きと太さに合わせて、区画の並べ方を決める。</summary>
    private void ArrangeCells(bool vertical, double thickness)
    {
        const double standardThickness = 40; // Windows 10 の標準。これより細いと 2 段の文字が入らない
        CellLayout = vertical ? CellLayout.Narrow
            : _settings.ShowTimer && _settings.ShowStopwatch && !_settings.SideBySide && thickness >= standardThickness
                ? CellLayout.Compact
            : CellLayout.Wide;

        Cells.Orientation = CellLayout == CellLayout.Wide ? Orientation.Horizontal : Orientation.Vertical;
        Cells.Width = vertical ? thickness : double.NaN;
        Cells.Height = vertical ? double.NaN : thickness;
        // Windows 11 の太めのタスクバーでは、上下を少し空けて 2 段の間隔を詰める
        double inset = CellLayout == CellLayout.Compact && thickness > standardThickness ? 2 : 0;
        TimerCell.Margin = new Thickness(0, inset, 0, 0);
        TimerCell.Height = StopwatchCell.Height =
            CellLayout == CellLayout.Compact ? thickness / 2 - inset : double.NaN;
        Cells.UpdateLayout();
    }

    /// <summary>
    /// 重なり順を、タスクバーのすぐ手前に揃える。Explorer は全画面のアプリが出入りすると、
    /// タスクバーだけを後ろに下げたり最前面に戻したりして、所有しているウィンドウを置き去りにする。
    /// </summary>
    private void StayInFrontOfTaskbar()
    {
        IntPtr previous = IntPtr.Zero;
        bool found = false;
        Native.EnumWindows((hwnd, _) =>
        {
            if (hwnd == TaskbarHandle) found = true;
            else previous = hwnd;
            return !found;
        }, IntPtr.Zero);

        // スタートメニューが開いている間は、タスクバーごと特別な階層に移されて列挙されない。そのままでよい
        if (!found || previous == _handle) return;
        Native.SetWindowPos(_handle, previous == IntPtr.Zero ? Native.HWND_TOPMOST : previous, 0, 0, 0, 0,
            Native.SWP_NOMOVE | Native.SWP_NOSIZE | Native.SWP_NOACTIVATE | Native.SWP_NOOWNERZORDER);
    }

    private PixelRect GetBounds() =>
        Native.GetWindowRect(_handle, out var rect) ? rect.ToPixelRect() : default;

    private void MoveTo(PixelRect bounds)
    {
        if (bounds.Equals(GetBounds())) return;
        Native.SetWindowPos(_handle, IntPtr.Zero, bounds.Left, bounds.Top, bounds.Width, bounds.Height,
            Native.SWP_NOZORDER | Native.SWP_NOACTIVATE);
    }

    /// <summary>説明の吹き出しを、もう片方の区画に重ならないようウィジェットの外側に出す。</summary>
    private void OnToolTipOpening(object sender, ToolTipEventArgs e)
    {
        var element = (UIElement)sender;
        ToolTipService.SetPlacementTarget(element, this);
        ToolTipService.SetPlacement(element, PlacementMode.Top);
        ToolTipService.SetHorizontalOffset(element, element.TranslatePoint(default, this).X);
        ToolTipService.SetVerticalOffset(element, -4);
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
        bool isClick = !_isDragging;
        element.ReleaseMouseCapture();
        if (isClick) CellClicked?.Invoke((CellViewModel)element.DataContext);
    }

    /// <summary>ドラッグを終える。ボタンを離したときのほか、画面のロックなどで中断されたときにも呼ばれる。</summary>
    private void OnTimeLostMouseCapture(object sender, MouseEventArgs e)
    {
        if (!_isDragging) return;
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
