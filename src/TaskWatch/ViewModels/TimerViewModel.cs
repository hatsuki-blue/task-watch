using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows.Input;
using TaskWatch.Core;
using TaskWatch.Views;

namespace TaskWatch.ViewModels;

/// <summary>ワンタッチで時間を設定したり延ばしたりするボタン。</summary>
public sealed class QuickButton
{
    public QuickButton(string label, Action execute)
    {
        Label = label;
        Command = new Command(execute);
    }

    public string Label { get; }
    public ICommand Command { get; }
}

public sealed class TimerViewModel : CellViewModel
{
    /// <summary>音と点滅で知らせる長さ。気づかれなくても鳴り続けないようにする。</summary>
    private static readonly TimeSpan AlarmLength = TimeSpan.FromMinutes(1);

    private static readonly TimeSpan BlinkInterval = TimeSpan.FromMilliseconds(500);

    private readonly CountdownTimer _timer;
    private readonly IClock _clock;
    private readonly IReadOnlyList<QuickButton> _presets;
    private readonly IReadOnlyList<QuickButton> _extensions;
    private TimeSpan _finishedAt;
    private DateTime _endTime;
    private double _progress;
    private string _note = "";
    private bool _isEditable = true;

    public TimerViewModel(CountdownTimer timer, IClock clock) : base("タイマー", Icons.Timer)
    {
        _timer = timer;
        _clock = clock;
        _presets = new[] { 1, 3, 5, 10, 15, 30, 60 }
            .Select(minutes => new QuickButton($"{minutes}分", () => Duration = TimeSpan.FromMinutes(minutes)))
            .ToList();
        _extensions = new[] { 30, 60, 300, 600 }
            .Select(seconds => TimeSpan.FromSeconds(seconds))
            .Select(amount => new QuickButton("+" + TimeText.InWords(amount), () => Change(() => Extend(amount))))
            .ToList();
        _timer.Finished += (_, _) =>
        {
            _finishedAt = _clock.Now;
            Finished?.Invoke(this, EventArgs.Empty);
        };
        Refresh();
    }

    /// <summary>時間切れになったときに発生する。</summary>
    public event EventHandler? Finished;

    /// <summary>設定時間。</summary>
    public TimeSpan Duration
    {
        get => _timer.Duration;
        set
        {
            if (value == _timer.Duration) return;
            Change(() => _timer.SetDuration(value));
            OnPropertyChanged(nameof(Duration));
        }
    }

    /// <summary>残り時間の割合。操作パネルの円に使う。</summary>
    public double Progress { get => _progress; private set => Set(ref _progress, value); }

    /// <summary>残り時間の下に添える説明。</summary>
    public string Note { get => _note; private set => Set(ref _note, value); }

    /// <summary>時間を設定できる状態か。</summary>
    public bool IsEditable
    {
        get => _isEditable;
        private set
        {
            if (_isEditable == value) return;
            Set(ref _isEditable, value);
            OnPropertyChanged(nameof(QuickButtons));
        }
    }

    /// <summary>開始前は時間の設定、開始後は延長のボタンを並べる。</summary>
    public IReadOnlyList<QuickButton> QuickButtons => _isEditable ? _presets : _extensions;

    public bool IsFinished => _timer.State == CountdownState.Finished;

    /// <summary>音と点滅で知らせている最中か。</summary>
    public bool IsAlarming => IsFinished && _clock.Now - _finishedAt < AlarmLength;

    public override TimeSpan? NextChange =>
        _timer.State == CountdownState.Running ? Remainder(_timer.Remaining, TimeSpan.FromSeconds(1))
        : IsAlarming ? BlinkInterval - Remainder(_clock.Now - _finishedAt, BlinkInterval)
        : null;

    /// <summary>開始前なら、設定時間を分単位で増減する。</summary>
    public void AddMinutes(int minutes)
    {
        if (!IsEditable) return;
        var duration = Duration + TimeSpan.FromMinutes(minutes);
        if (duration > TimeSpan.Zero) Duration = duration;
    }

    public override void Refresh()
    {
        _timer.Update();
        var state = _timer.State;

        WidgetText = TimeText.Countdown(_timer.Remaining);
        // 毎回描き直さずに済むよう、見て分からない細かさは丸める
        Progress = Math.Round(_timer.Progress, 3);
        WidgetProgress = state is CountdownState.Running or CountdownState.Paused ? Math.Round(_timer.Progress, 2) : 0;

        IsEditable = IsIdle = state == CountdownState.Ready;
        IsFlashing = IsFinished
            && (!IsAlarming || (_clock.Now - _finishedAt).Ticks / BlinkInterval.Ticks % 2 == 0);

        PrimaryIcon = state switch
        {
            CountdownState.Running => Icons.Pause,
            CountdownState.Finished => Icons.Stop,
            _ => Icons.Play,
        };
        PrimaryLabel = state switch
        {
            CountdownState.Running => "一時停止",
            CountdownState.Paused => "再開",
            CountdownState.Finished => "停止",
            _ => "開始",
        };
        CanUsePrimary = state != CountdownState.Ready || _timer.Duration > TimeSpan.Zero;
        SecondaryLabel = "リセット";
        CanUseSecondary = state != CountdownState.Ready;
        Note = state switch
        {
            CountdownState.Running => FormatEndTime(),
            CountdownState.Paused => "一時停止中",
            CountdownState.Finished => "時間になりました",
            _ => "",
        };
    }

    protected override void OnPrimary()
    {
        _timer.Toggle();
        UpdateEndTime();
    }

    protected override void OnSecondary() => _timer.Reset();

    private void Extend(TimeSpan amount)
    {
        _timer.Extend(amount);
        UpdateEndTime();
    }

    private static TimeSpan Remainder(TimeSpan time, TimeSpan unit) =>
        TimeSpan.FromTicks(time.Ticks % unit.Ticks);

    private void UpdateEndTime() => _endTime = DateTime.Now + _timer.Remaining;

    private string FormatEndTime() => _endTime.Date == DateTime.Today
        ? $"{_endTime:H:mm} に終了"
        : $"{_endTime:M/d H:mm} に終了";
}
