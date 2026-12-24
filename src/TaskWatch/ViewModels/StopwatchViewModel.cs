using System;
using System.Collections.ObjectModel;
using System.Linq;
using System.Text;
using TaskWatch.Core;
using TaskWatch.Views;

namespace TaskWatch.ViewModels;

/// <summary>ラップ一覧の 1 行。</summary>
public sealed class LapRow
{
    public LapRow(Lap lap)
    {
        Number = lap.Number;
        Time = Format(lap.Time);
        Total = Format(lap.Total);
    }

    public int Number { get; }
    public string Time { get; }
    public string Total { get; }

    private static string Format(TimeSpan time) => TimeText.Elapsed(time) + TimeText.Hundredths(time);
}

public sealed class StopwatchViewModel : CellViewModel
{
    /// <summary>ラップを記録したとき、タスクバーにラップタイムを見せておく長さ。</summary>
    private static readonly TimeSpan LapDisplayLength = TimeSpan.FromSeconds(2);

    private const long TenthOfSecond = TimeSpan.TicksPerSecond / 10;

    private readonly LapStopwatch _stopwatch;
    private readonly IClock _clock;
    private Lap? _shownLap;
    private TimeSpan _lapShownAt;
    private string _elapsedText = "";
    private string _elapsedFraction = "";

    public StopwatchViewModel(LapStopwatch stopwatch, IClock clock) : base("ストップウォッチ", Icons.Stopwatch)
    {
        _stopwatch = stopwatch;
        _clock = clock;
        Refresh();
    }

    /// <summary>ラップの一覧。新しいものを上に並べる。</summary>
    public ObservableCollection<LapRow> Laps { get; } = new();

    public bool HasLaps => Laps.Count > 0;

    public string ElapsedText { get => _elapsedText; private set => Set(ref _elapsedText, value); }
    public string ElapsedFraction { get => _elapsedFraction; private set => Set(ref _elapsedFraction, value); }

    public bool IsRunning => _stopwatch.IsRunning;

    public override TimeSpan? NextChange => IsRunning
        ? TimeSpan.FromTicks(TenthOfSecond - _stopwatch.Elapsed.Ticks % TenthOfSecond)
        : null;

    /// <summary>ラップの一覧を、表計算ソフトに貼り付けられるタブ区切りの文字列にする。</summary>
    public string LapsAsText()
    {
        var text = new StringBuilder("ラップ\tラップタイム\t合計\r\n");
        foreach (var lap in Laps.Reverse())
            text.Append(lap.Number).Append('\t').Append(lap.Time).Append('\t').Append(lap.Total).Append("\r\n");
        return text.ToString();
    }

    public override void Refresh()
    {
        var elapsed = _stopwatch.Elapsed;
        ElapsedText = TimeText.Elapsed(elapsed);
        ElapsedFraction = TimeText.Hundredths(elapsed);

        if (_shownLap != null && (!IsRunning || _clock.Now - _lapShownAt >= LapDisplayLength)) _shownLap = null;
        IsHighlighted = _shownLap != null;
        var shown = _shownLap?.Time ?? elapsed;
        WidgetText = TimeText.Elapsed(shown);
        WidgetFraction = shown < TimeSpan.FromHours(1) ? TimeText.Tenths(shown) : "";

        IsIdle = !IsRunning && elapsed == TimeSpan.Zero;
        PrimaryIcon = IsRunning ? Icons.Pause : Icons.Play;
        PrimaryLabel = IsRunning ? "一時停止" : IsIdle ? "開始" : "再開";
        // 計測中に誤ってリセットしないよう、計測中はラップ、停止中はリセットのボタンにする
        SecondaryIcon = IsRunning ? Icons.Lap : Icons.Reset;
        SecondaryLabel = IsRunning ? "ラップ" : "リセット";
        CanUseSecondary = !IsIdle;
    }

    protected override void OnPrimary() => _stopwatch.Toggle();

    protected override void OnSecondary()
    {
        if (_stopwatch.AddLap() is { } lap)
        {
            Laps.Insert(0, new LapRow(lap));
            _shownLap = lap;
            _lapShownAt = _clock.Now;
        }
        else
        {
            _stopwatch.Reset();
            Laps.Clear();
        }
        OnPropertyChanged(nameof(HasLaps));
    }
}
