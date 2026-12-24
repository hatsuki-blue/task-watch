using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Threading;
using TaskWatch.Core;
using TaskWatch.Shell;
using TaskWatch.ViewModels;
using TaskWatch.Views;

namespace TaskWatch;

/// <summary>計時、タスクバー上の表示、操作パネル、通知を組み合わせて、アプリ全体を動かす。</summary>
internal sealed class AppController : IDisposable
{
    private readonly bool _isFirstRun;
    private readonly AppSettings _settings;
    private readonly TimerViewModel _timer;
    private readonly StopwatchViewModel _stopwatch;
    private readonly PanelWindow _panel;
    private readonly TaskbarWatcher _taskbar = new();
    private readonly TrayIcon _tray = new("Task Watch");
    private readonly AlarmSound _alarm = new();
    private readonly DispatcherTimer _refreshTimer = new(DispatcherPriority.Normal);
    private readonly DispatcherTimer _saveTimer = new() { Interval = TimeSpan.FromSeconds(1) };
    private WidgetWindow? _widget;
    private ContextMenu? _menu;
    private IntPtr _windowBeforeMenu;
    private bool _wasRaised;

    public AppController()
    {
        var saved = SettingsFile.Load();
        _isFirstRun = saved == null;
        _settings = saved ?? new AppSettings();

        Theme.Refresh(Application.Current.Resources);

        var clock = new SystemClock();
        _timer = new TimerViewModel(new CountdownTimer(clock, _settings.TimerDuration), clock);
        _stopwatch = new StopwatchViewModel(new LapStopwatch(clock), clock);
        _panel = new PanelWindow(_timer, _stopwatch);

        _timer.StateChanged += (_, _) => OnTimerChanged();
        _timer.Finished += (_, _) => OnTimerFinished();
        _stopwatch.StateChanged += (_, _) => UpdateRefreshTimer();
        _panel.MenuRequested += button => OpenMenu(button);
        _panel.IsVisibleChanged += (_, _) => UpdateRefreshTimer();
        _tray.Clicked += OnTrayClicked;
        _tray.MenuRequested += () => OpenMenu(null);
        _tray.NotificationClicked += OpenPanel;
        _taskbar.Checked += OnTaskbarChecked;
        _refreshTimer.Tick += (_, _) => Refresh();
        _saveTimer.Tick += (_, _) => SaveNow();
    }

    public void Start()
    {
        Autostart.UpdatePath();
        _taskbar.Start();
        if (!_isFirstRun) return;

        // 初めて使うときは、どこに表示されたか分かるようにパネルを開いて見せる
        SaveNow();
        OpenPanel();
    }

    public void Dispose()
    {
        SaveNow();
        _refreshTimer.Stop();
        _taskbar.Dispose();
        _alarm.Dispose();
        _tray.Dispose();
    }

    /// <summary>操作パネルを開く。すでに開いていれば手前に出す。</summary>
    public void OpenPanel()
    {
        var tab = DefaultTab;
        if (_taskbar.Current is { } taskbar) _panel.Open(taskbar, GetTarget(taskbar, tab), tab);
    }

    /// <summary>通知領域のアイコンなどから開いたときに見せるタブ。動いているほうを優先する。</summary>
    private CellViewModel DefaultTab =>
        _timer.NextChange != null || _timer.IsFinished ? _timer
        : _stopwatch.IsRunning || !_settings.ShowTimer ? _stopwatch
        : _timer;

    private PixelRect GetTarget(TaskbarInfo taskbar, CellViewModel tab) =>
        _widget?.GetCellBounds(tab) ?? taskbar.Tray ?? taskbar.Bounds;

    // ---- タスクバーへの追従 ----

    private void OnTaskbarChecked()
    {
        Theme.Refresh(Application.Current.Resources);

        if (_taskbar.Current is not { } taskbar) return;
        if (_widget != null && _widget.TaskbarHandle != taskbar.Handle) _widget.Close();
        // スタートメニューが開いている間は、タスクバーをウィジェットの所有者にできないので、閉じるまで待つ
        if (_widget == null && !taskbar.IsRaised) CreateWidget(taskbar);
        _widget?.Follow(taskbar);

        // スタートメニューが開いている間に出したパネルやメニューには、フォーカスを移せない。
        // ほかの場所を押しても閉じないので、スタートメニューと一緒に閉じる
        if (_wasRaised && !taskbar.IsRaised)
        {
            if (Experiment.Mode == 1)
            {
                var delay = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(300) };
                delay.Tick += (_, _) => { delay.Stop(); CloseUnfocused(); };
                delay.Start();
            }
            else CloseUnfocused();
        }
        _wasRaised = taskbar.IsRaised;
    }

    /// <summary>フォーカスがほかのアプリにあれば、開いたままになっているパネルとメニューを閉じる。</summary>
    private void CloseUnfocused()
    {
        Native.GetWindowThreadProcessId(Native.GetForegroundWindow(), out uint processId);
        if (processId == Native.GetCurrentProcessId()) return;
        if (Experiment.Mode == 2)
            Native.SetWindowPos(new System.Windows.Interop.WindowInteropHelper(_panel).Handle, IntPtr.Zero, 0, 0, 0, 0,
                Native.SWP_NOMOVE | Native.SWP_NOSIZE | Native.SWP_NOZORDER | Native.SWP_NOACTIVATE | 0x0080);
        _panel.Hide();
        if (_menu != null) _menu.IsOpen = false;
    }

    private void CreateWidget(TaskbarInfo taskbar)
    {
        var widget = new WidgetWindow(taskbar, _settings, _timer, _stopwatch);
        // Explorer が終了すると、所有者のタスクバーと一緒にウィジェットも閉じられる
        widget.Closed += (_, _) => _widget = null;
        widget.CellClicked += OnCellClicked;
        widget.MenuRequested += () => OpenMenu(widget);
        widget.Moved += SaveNow;
        _widget = widget;
        widget.Show();
    }

    private void OnCellClicked(CellViewModel cell)
    {
        // 時間切れの点滅中は、どこを押しても止められるようにする
        if (cell == _timer && _timer.IsFinished) _timer.PrimaryCommand.Execute(null);
        else if (_taskbar.Current is { } taskbar) _panel.Toggle(taskbar, GetTarget(taskbar, cell), cell);
    }

    private void OnTrayClicked()
    {
        if (!_panel.WasJustClosed) OpenPanel();
    }

    // ---- 計時 ----

    private void OnTimerChanged()
    {
        if (_timer.Duration > TimeSpan.Zero && _timer.Duration != _settings.TimerDuration)
        {
            _settings.TimerDuration = _timer.Duration;
            SaveSoon();
        }
        if (!_timer.IsAlarming) _alarm.Stop();
        if (!_timer.IsFinished) _tray.ClearNotification();
        UpdateRefreshTimer();
    }

    private void OnTimerFinished()
    {
        if (_settings.PlaySound) _alarm.Start();
        _tray.Notify("時間になりました", $"{TimeText.InWords(_timer.Duration)}のタイマーが終わりました。");
    }

    private void Refresh()
    {
        _timer.Refresh();
        _stopwatch.Refresh();
        if (!_timer.IsAlarming) _alarm.Stop();
        UpdateRefreshTimer();
    }

    /// <summary>次に表示が変わる時刻に更新を予約する。何も動いていなければ予約しない。</summary>
    private void UpdateRefreshTimer()
    {
        _refreshTimer.Stop();
        var next = new[] { _timer.NextChange, _stopwatch.NextChange }.Min();
        if (next is not { } wait) return;

        // パネルは 1/100 秒まで表示するので、なめらかに見える間隔で更新する
        const int panelInterval = 33, minimumInterval = 10;
        double milliseconds = _stopwatch.IsRunning && _panel.IsVisible ? panelInterval : wait.TotalMilliseconds;
        _refreshTimer.Interval = TimeSpan.FromMilliseconds(Math.Max(minimumInterval, Math.Ceiling(milliseconds)));
        _refreshTimer.Start();
    }

    // ---- メニューと設定 ----

    private void OpenMenu(UIElement? target)
    {
        var menu = new ContextMenu();
        AddToggle("タイマーを表示", _settings.ShowTimer, _settings.ShowStopwatch, on =>
        {
            _settings.ShowTimer = on;
            _widget?.ApplySettings();
        });
        AddToggle("ストップウォッチを表示", _settings.ShowStopwatch, _settings.ShowTimer, on =>
        {
            _settings.ShowStopwatch = on;
            _widget?.ApplySettings();
        });
        AddToggle("横に並べて大きく表示", _settings.SideBySide, _settings.ShowTimer && _settings.ShowStopwatch, on =>
        {
            _settings.SideBySide = on;
            _widget?.ApplySettings();
        });
        menu.Items.Add(new Separator());
        AddToggle("時間になったら音を鳴らす", _settings.PlaySound, true, on =>
        {
            _settings.PlaySound = on;
            if (!on) _alarm.Stop();
        });
        AddToggle("サインイン時に自動で起動", Autostart.IsEnabled, true, on => Autostart.IsEnabled = on);
        menu.Items.Add(new Separator());
        var exit = new MenuItem { Header = "Task Watch を終了" };
        exit.Click += (_, _) => Application.Current.Shutdown();
        menu.Items.Add(exit);

        // スタートメニューが開いている間はタスクバーのほうが手前になるので、ウィジェットからはタスクバーの外側に出す
        menu.PlacementTarget = target ?? _widget;
        menu.Placement = target == null ? PlacementMode.MousePoint
            : target == _widget ? PlacementMode.Top
            : PlacementMode.Bottom;

        // 手前のアプリになっておかないと、ほかの場所をクリックしてもメニューが閉じず、キーボードでも選べない。
        // 開いたあとにフォーカスを動かすとメニューが閉じてしまうので、必ず開く前に行う
        if (_menu == null) _windowBeforeMenu = Native.GetForegroundWindow();
        if (!_panel.IsActive) Native.SetForegroundWindow(_tray.WindowHandle);
        _panel.KeepsOpen = true;
        _menu = menu;
        menu.Closed += (_, _) =>
        {
            if (_menu != menu) return; // 閉じる動きの途中で、もう一度開かれた
            _menu = null;
            _panel.KeepsOpen = false;
            if (Native.GetForegroundWindow() == _tray.WindowHandle) Native.SetForegroundWindow(_windowBeforeMenu);
            CloseUnfocused(); // ほかの場所を押して閉じたときは、パネルも閉じる
        };
        menu.IsOpen = true;

        void AddToggle(string header, bool isOn, bool isEnabled, Action<bool> apply)
        {
            var item = new MenuItem { Header = header, IsChecked = isOn, IsEnabled = isEnabled };
            item.Click += (_, _) =>
            {
                apply(!isOn);
                SaveNow();
            };
            menu.Items.Add(item);
        }
    }

    /// <summary>続けて変更されることが多い設定は、落ち着いてからまとめて保存する。</summary>
    private void SaveSoon()
    {
        _saveTimer.Stop();
        _saveTimer.Start();
    }

    private void SaveNow()
    {
        _saveTimer.Stop();
        SettingsFile.Save(_settings);
    }
}
