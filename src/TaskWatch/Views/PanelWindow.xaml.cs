using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using TaskWatch.Core;
using TaskWatch.Shell;
using TaskWatch.ViewModels;

namespace TaskWatch.Views;

/// <summary>タスクバーの上に開く操作パネル。ほかの場所をクリックすると閉じる。</summary>
public partial class PanelWindow : Window
{
    private readonly TimerViewModel _timer;
    private readonly StopwatchViewModel _stopwatch;
    private readonly Size _size; // 拡大率 100% での大きさ
    private IntPtr _previousWindow;
    private int _closedAt;

    public PanelWindow(TimerViewModel timer, StopwatchViewModel stopwatch)
    {
        _timer = timer;
        _stopwatch = stopwatch;
        InitializeComponent();
        _size = new Size(Width, Height);
        TimerView.DataContext = timer;
        StopwatchView.DataContext = stopwatch;
        Buttons.DataContext = timer;
        TimerTab.Checked += (_, _) => Buttons.DataContext = timer;
        StopwatchTab.Checked += (_, _) => Buttons.DataContext = stopwatch;
    }

    /// <summary>設定のメニューを開くボタンが押されたときに発生する。</summary>
    internal event Action<UIElement>? MenuRequested;

    /// <summary>メニューを開いている間など、フォーカスを失っても閉じないようにするか。</summary>
    internal bool KeepsOpen { get; set; }

    /// <summary>
    /// たった今、別の場所のクリックで閉じたか。通知領域のアイコンを押したときは、パネルが閉じてから
    /// クリックが届くので、これを見て開き直しを防ぐ。
    /// </summary>
    internal bool WasJustClosed => unchecked(Environment.TickCount - _closedAt) is >= 0 and < 300;

    private CellViewModel ActiveTab => TimerTab.IsChecked == true ? _timer : _stopwatch;

    /// <summary>指定したタブが見えていれば閉じ、そうでなければ開く。</summary>
    internal void Toggle(TaskbarInfo taskbar, PixelRect target, CellViewModel tab)
    {
        if (IsVisible && ActiveTab == tab) Dismiss();
        else Open(taskbar, target, tab);
    }

    /// <summary>タスクバーの内側に、<paramref name="target"/> と中心を揃えて開く。</summary>
    internal void Open(TaskbarInfo taskbar, PixelRect target, CellViewModel tab)
    {
        bool wasVisible = IsVisible;
        if (!wasVisible) _previousWindow = Native.GetForegroundWindow();
        (tab == _timer ? TimerTab : StopwatchTab).IsChecked = true;
        Place(taskbar, target);
        if (Experiment.Mode == 3) ShowActivated = !taskbar.IsRaised;
        Show();
        Activate();
        UpdateLayout();

        // スタートメニューが開いている間は、パネルの中を押すまでフォーカスを移せない。
        // 閉じたときにスタートメニューへ戻さないようにし、入力できるように見せることもしない
        bool hasFocus = Native.GetForegroundWindow() == new WindowInteropHelper(this).Handle;
        if (!hasFocus) _previousWindow = IntPtr.Zero;
        if (hasFocus && tab == _timer && _timer.IsEditable) Editor.FocusMinutes();
        else if (hasFocus || Experiment.Mode != 3) Root.Focus();

        if (!wasVisible && SystemParameters.ClientAreaAnimation) PlayOpenAnimation();
    }

    protected override void OnDeactivated(EventArgs e)
    {
        base.OnDeactivated(e);
        if (KeepsOpen || !IsVisible) return;
        _closedAt = Environment.TickCount;
        Hide();
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        // Alt+F4 で閉じられても、次に開けるように隠すだけにする
        e.Cancel = true;
        Hide();
        base.OnClosing(e);
    }

    protected override void OnPreviewKeyDown(KeyEventArgs e)
    {
        base.OnPreviewKeyDown(e);
        bool control = Keyboard.Modifiers == ModifierKeys.Control;
        switch (e.Key)
        {
            case Key.Escape:
                Dismiss();
                break;
            case Key.Tab when control:
                (ActiveTab == _timer ? StopwatchTab : TimerTab).IsChecked = true;
                Root.Focus();
                break;
            case Key.Enter or Key.Space when Keyboard.FocusedElement is not ButtonBase:
                if (e.IsRepeat || !ActiveTab.CanUsePrimary) return;
                ActiveTab.PrimaryCommand.Execute(null);
                Root.Focus();
                break;
            case Key.L when _stopwatch.IsRunning && ActiveTab == _stopwatch:
                if (!e.IsRepeat) _stopwatch.SecondaryCommand.Execute(null);
                break;
            default:
                return;
        }
        e.Handled = true;
    }

    /// <summary>位置と大きさを決める。隠れている間に拡大率が変わっていることもあるので、開くたびに行う。</summary>
    private void Place(TaskbarInfo taskbar, PixelRect target)
    {
        var handle = new WindowInteropHelper(this).EnsureHandle();
        double scale;
        do
        {
            scale = VisualTreeHelper.GetDpi(this).DpiScaleX;
            var bounds = TaskbarLayout.PlacePanel(
                taskbar.Monitor, taskbar.Bounds, taskbar.Edge, target,
                (int)Math.Round(_size.Width * scale), (int)Math.Round(_size.Height * scale));
            Native.SetWindowPos(handle, IntPtr.Zero, bounds.Left, bounds.Top, bounds.Width, bounds.Height,
                Native.SWP_NOZORDER | Native.SWP_NOACTIVATE);
        }
        while (VisualTreeHelper.GetDpi(this).DpiScaleX != scale); // 移った先のモニターで変わったら置き直す
    }

    /// <summary>閉じて、直前まで使っていたアプリに入力を戻す。</summary>
    private void Dismiss()
    {
        Hide();
        Native.SetForegroundWindow(_previousWindow);
    }

    private void PlayOpenAnimation()
    {
        var length = new Duration(TimeSpan.FromMilliseconds(160));
        var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
        Root.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, length) { EasingFunction = ease });
        Slide.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(12, 0, length) { EasingFunction = ease });
    }

    private void OnMenuClick(object sender, RoutedEventArgs e) => MenuRequested?.Invoke(MenuButton);

    private async void OnCopyClick(object sender, RoutedEventArgs e)
    {
        try
        {
            Clipboard.SetDataObject(_stopwatch.LapsAsText(), copy: true);
        }
        catch (ExternalException)
        {
            // ほかのアプリがクリップボードを使用中。もう一度押してもらえるよう、表示はそのままにする
            return;
        }
        CopyButton.Content = "コピーしました";
        await Task.Delay(1500);
        CopyButton.Content = "ラップをコピー";
    }
}
