using System;
using System.Windows.Input;
using TaskWatch.Views;

namespace TaskWatch.ViewModels;

/// <summary>
/// タイマーとストップウォッチに共通する表示内容。タスクバー上の 1 区画と、操作パネルの下のボタンに対応する。
/// </summary>
public abstract class CellViewModel : ObservableObject
{
    private string _widgetText = "";
    private string _widgetFraction = "";
    private double _widgetProgress;
    private bool _isIdle = true;
    private bool _isHighlighted;
    private bool _isFlashing;
    private IconData _primaryIcon = Icons.Play;
    private IconData _secondaryIcon = Icons.Reset;
    private string _primaryLabel = "";
    private string _secondaryLabel = "";
    private bool _canUsePrimary = true;
    private bool _canUseSecondary;

    protected CellViewModel(string name, IconData icon)
    {
        Name = name;
        Icon = icon;
        PrimaryCommand = new Command(() => Change(OnPrimary));
        SecondaryCommand = new Command(() => Change(OnSecondary));
    }

    /// <summary>操作によって状態が変わったときに発生する。</summary>
    public event EventHandler? StateChanged;

    public string Name { get; }
    public IconData Icon { get; }

    /// <summary>左から見て主になるボタン（開始、一時停止など）。</summary>
    public ICommand PrimaryCommand { get; }

    /// <summary>補助のボタン（リセット、ラップ）。</summary>
    public ICommand SecondaryCommand { get; }

    /// <summary>
    /// 次に表示が変わるまでの時間。何も動いていなければ null。
    /// 変わる瞬間にだけ更新することで、CPU をほとんど使わないようにする。
    /// </summary>
    public abstract TimeSpan? NextChange { get; }

    public string WidgetText { get => _widgetText; protected set => Set(ref _widgetText, value); }

    /// <summary>時間の後ろに小さく付ける 1 秒未満の桁。</summary>
    public string WidgetFraction { get => _widgetFraction; protected set => Set(ref _widgetFraction, value); }

    /// <summary>区画の下に引く線の長さ（0〜1）。</summary>
    public double WidgetProgress { get => _widgetProgress; protected set => Set(ref _widgetProgress, value); }

    /// <summary>まだ何も計っていないか。控えめな色で表示する。</summary>
    public bool IsIdle { get => _isIdle; protected set => Set(ref _isIdle, value); }

    /// <summary>一時的に別の値（ラップタイム）を見せているか。</summary>
    public bool IsHighlighted { get => _isHighlighted; protected set => Set(ref _isHighlighted, value); }

    /// <summary>時間切れを知らせる色で塗るか。オンとオフを繰り返して点滅させる。</summary>
    public bool IsFlashing { get => _isFlashing; protected set => Set(ref _isFlashing, value); }

    public IconData PrimaryIcon { get => _primaryIcon; protected set => Set(ref _primaryIcon, value); }
    public IconData SecondaryIcon { get => _secondaryIcon; protected set => Set(ref _secondaryIcon, value); }
    public string PrimaryLabel { get => _primaryLabel; protected set => Set(ref _primaryLabel, value); }
    public string SecondaryLabel { get => _secondaryLabel; protected set => Set(ref _secondaryLabel, value); }
    public bool CanUsePrimary { get => _canUsePrimary; protected set => Set(ref _canUsePrimary, value); }
    public bool CanUseSecondary { get => _canUseSecondary; protected set => Set(ref _canUseSecondary, value); }

    /// <summary>現在の状態に合わせて表示を更新する。</summary>
    public abstract void Refresh();

    protected abstract void OnPrimary();

    protected abstract void OnSecondary();

    /// <summary>状態を変える操作を行い、表示の更新と通知までまとめて済ませる。</summary>
    protected void Change(Action operation)
    {
        operation();
        Refresh();
        StateChanged?.Invoke(this, EventArgs.Empty);
    }
}
