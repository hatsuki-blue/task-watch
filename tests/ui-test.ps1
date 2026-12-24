<#
.SYNOPSIS
本物の Windows のタスクバー上で Task Watch を動かし、マウスとキーボードで操作して確かめる。

.DESCRIPTION
GitHub Actions の Windows で実行するためのスクリプト。操作のたびに画面を撮って Output に保存する。
設定ファイルの書き換え、Explorer の再起動、配色や解像度の変更などを行うので、普段使っている PC では実行しないこと。
#>
param(
    [Parameter(Mandatory)] [string] $Exe,
    [string] $Output = 'ui-test-results'
)

$ErrorActionPreference = 'Stop'
$Exe = (Resolve-Path $Exe).Path
$Output = (New-Item -ItemType Directory -Force $Output).FullName
$settingsFolder = Join-Path $env:APPDATA 'TaskWatch'
$settingsPath = Join-Path $settingsFolder 'settings.ini'
$failures = [System.Collections.Generic.List[string]]::new()

Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class Win
{
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct APPBARDATA {
        public int Size; public IntPtr Window; public uint Callback; public uint Edge; public RECT Rect; public IntPtr Param; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        public short SpecVersion, DriverVersion, Size, DriverExtra;
        public int Fields, PositionX, PositionY, Orientation, FixedOutput;
        public short Color, Duplex, YResolution, TTOption, Collate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string FormName;
        public short LogPixels;
        public int BitsPerPel, PelsWidth, PelsHeight, DisplayFlags, DisplayFrequency;
        public int ICMMethod, ICMIntent, MediaType, DitherType, Reserved1, Reserved2, PanningWidth, PanningHeight; }
    delegate bool EnumProc(IntPtr hwnd, IntPtr param);

    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string name);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string name);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern IntPtr GetDesktopWindow();
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT point);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, int x, int y, int data, IntPtr extra);
    [DllImport("user32.dll")] static extern void keybd_event(byte key, byte scan, uint flags, IntPtr extra);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr hwnd, int attribute, out int value, int size);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr hwnd);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] public static extern int GetWindowLong(IntPtr hwnd, int index);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder text, int max);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder text, int max);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, IntPtr param);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, EnumProc proc, IntPtr param);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string device, int mode, ref DEVMODE result);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettings(ref DEVMODE mode, int flags);
    [DllImport("user32.dll")] static extern bool SystemParametersInfo(uint action, uint param, IntPtr value, uint flags);
    [DllImport("user32.dll")] static extern bool GetWindowBand(IntPtr hwnd, out int band);
    [DllImport("shell32.dll")] public static extern IntPtr SHAppBarMessage(uint message, ref APPBARDATA data);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(
        IntPtr hwnd, uint message, IntPtr wParam, string lParam, uint flags, uint timeout, out IntPtr result);

    public static string Describe(IntPtr hwnd)
    {
        var cls = new StringBuilder(256); GetClassName(hwnd, cls, 256);
        var text = new StringBuilder(256); GetWindowText(hwnd, text, 256);
        RECT r; GetWindowRect(hwnd, out r);
        uint pid; GetWindowThreadProcessId(hwnd, out pid);
        return string.Format("{0:X} {1} \"{2}\" ({3},{4})-({5},{6}) visible={7} pid={8}",
            hwnd.ToInt64(), cls, text, r.Left, r.Top, r.Right, r.Bottom, IsWindowVisible(hwnd), pid);
    }

    public static List<IntPtr> TopLevel(uint pid)
    {
        var list = new List<IntPtr>();
        EnumWindows((h, p) => { uint id; GetWindowThreadProcessId(h, out id); if (id == pid) list.Add(h); return true; }, IntPtr.Zero);
        return list;
    }

    public static List<IntPtr> Children(IntPtr parent)
    {
        var list = new List<IntPtr>();
        EnumChildWindows(parent, (h, p) => { list.Add(h); return true; }, IntPtr.Zero);
        return list;
    }

    public static IntPtr At(int x, int y) { return WindowFromPoint(new POINT { X = x, Y = y }); }

    public static uint ProcessOf(IntPtr hwnd) { uint pid; GetWindowThreadProcessId(hwnd, out pid); return pid; }

    // 重なり順の階層。スタートメニューを開いている間は、タスクバーが通常より手前の階層に移される
    public static int Band(IntPtr hwnd) { int band; return GetWindowBand(hwnd, out band) ? band : -1; }

    // ほかの仮想デスクトップにあるなどの理由で、画面に出ないようにされているか
    public static bool IsCloaked(IntPtr hwnd)
    {
        int value;
        return DwmGetWindowAttribute(hwnd, 14, out value, 4) == 0 && value != 0;
    }

    // Windows キーと組み合わせて押す。SendKeys では Windows キーを送れない
    public static void PressWithWindowsKey(byte[] keys)
    {
        keybd_event(0x5B, 0, 1, IntPtr.Zero);
        foreach (byte key in keys) keybd_event(key, 0, 0, IntPtr.Zero);
        foreach (byte key in keys) keybd_event(key, 0, 2, IntPtr.Zero);
        keybd_event(0x5B, 0, 3, IntPtr.Zero);
    }

    public static bool SetResolution(int width, int height)
    {
        var mode = new DEVMODE();
        mode.Size = (short)Marshal.SizeOf(mode);
        EnumDisplaySettings(null, -1, ref mode);
        mode.PelsWidth = width;
        mode.PelsHeight = height;
        mode.Fields = 0x80000 | 0x100000;
        return ChangeDisplaySettings(ref mode, 0) == 0;
    }

    // 拡大率を、推奨値から数えた段階（1 段階 25%）で変える
    public static bool SetScale(int steps) { return SystemParametersInfo(0x9F, (uint)steps, IntPtr.Zero, 1); }

    public static void SetAutoHide(IntPtr taskbar, bool on)
    {
        var data = new APPBARDATA { Window = taskbar, Param = (IntPtr)(on ? 1 : 2) };
        data.Size = Marshal.SizeOf(data);
        SHAppBarMessage(10, ref data);
    }

    // スクリプトが終わるまで見張って、開いたらすぐに閉じる
    public static void KeepClosed(string processName)
    {
        var thread = new Thread(() =>
        {
            for (; ; Thread.Sleep(200))
            {
                foreach (Process process in Process.GetProcessesByName(processName))
                {
                    try { process.Kill(); }
                    catch (Exception) { } // 先に自分で終わっていた
                }
            }
        });
        thread.IsBackground = true;
        thread.Start();
    }
}
'@
[void][Win]::SetProcessDpiAwarenessContext([IntPtr]-4)
$isWindows10 = [Environment]::OSVersion.Version.Build -lt 22000

# ---- 補助 ----

function Save-Screen([string] $name) {
    $bounds = Get-Rect ([Win]::GetDesktopWindow())
    $bounds = [System.Drawing.Rectangle]::FromLTRB($bounds.Left, $bounds.Top, $bounds.Right, $bounds.Bottom)
    $image = [System.Drawing.Bitmap]::new($bounds.Width, $bounds.Height)
    $graphics = [System.Drawing.Graphics]::FromImage($image)
    $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
    $graphics.Dispose()
    $image.Save((Join-Path $Output "$name.png"))
    $image.Dispose()
}

# $ok には結果か、しばらく待つと成り立つはずの条件（スクリプトブロック）を渡す
function Test-That([string] $what, $ok, $detail = '') {
    if ($ok -is [scriptblock]) { $ok = Wait-Until $ok 5 }
    if ($detail -is [scriptblock]) { $detail = & $detail }
    Write-Host "$(if ($ok) { '  OK  ' } else { '  NG  ' }) $what $detail"
    if (-not $ok) {
        $failures.Add($what)
        if ($script:app -and $script:app.HasExited) { throw "アプリが終了しています (exit=$($script:app.ExitCode))" }
    }
}

function Wait-Until([scriptblock] $condition, [double] $seconds = 10) {
    $limit = (Get-Date).AddSeconds($seconds)
    do {
        $value = & $condition
        if ($value) { return $value }
        Start-Sleep -Milliseconds 100
    } while ((Get-Date) -lt $limit)
    return $null
}

function Get-Rect($hwnd) {
    $rect = [Win+RECT]::new()
    if (-not $hwnd) { return $rect }
    [void][Win]::GetWindowRect($hwnd, [ref] $rect)
    $rect
}

function Start-App {
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $script:app = Start-Process $Exe -PassThru
    [void](Wait-Until { Get-Widget } 60)
    Write-Host "  起動から表示まで: $($watch.ElapsedMilliseconds) ms"
    Start-Sleep -Milliseconds 700
}

function Stop-App {
    if ($script:app -and -not $script:app.HasExited) { $script:app.Kill(); $script:app.WaitForExit() }
}

function Get-AppWindow([string] $title) {
    foreach ($hwnd in [Win]::TopLevel($script:app.Id)) {
        if ([Win]::IsWindowVisible($hwnd) -and [Win]::Describe($hwnd).Contains("`"$title`"")) { return $hwnd }
    }
}
function Get-Widget { Get-AppWindow 'Task Watch ウィジェット' }
function Get-Panel { Get-AppWindow 'Task Watch' }

# 画面の部品を名前で探す
function Find-Element($window, [string] $name) {
    if (-not $window) { return $null }
    $root = [System.Windows.Automation.AutomationElement]::FromHandle($window)
    $condition = [System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::NameProperty, $name)
    $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
}

function Get-Texts($window) {
    if (-not $window) { return }
    $root = [System.Windows.Automation.AutomationElement]::FromHandle($window)
    $condition = [System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
        [System.Windows.Automation.ControlType]::Text)
    foreach ($element in $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)) {
        $element.Current.Name
    }
}

function Invoke-Mouse([int] $x, [int] $y, [string] $button = 'Left') {
    [void][Win]::SetCursorPos($x, $y)
    Start-Sleep -Milliseconds 120
    $down, $up = if ($button -eq 'Right') { 8, 16 } else { 2, 4 }
    [Win]::mouse_event($down, 0, 0, 0, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 60
    [Win]::mouse_event($up, 0, 0, 0, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 250
}

function Invoke-Element($window, [string] $name, [string] $button = 'Left') {
    $element = Wait-Until { Find-Element $window $name } 3
    if (-not $element) { Test-That "「$name」が見つかる" $false; return }
    $r = $element.Current.BoundingRectangle
    Invoke-Mouse ([int]($r.X + $r.Width / 2)) ([int]($r.Y + $r.Height / 2)) $button
}

function Invoke-Wheel([int] $notches) {
    [Win]::mouse_event(0x800, 0, 0, 120 * $notches, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 300
}

# ウィジェットの時間の部分（ボタンの左側、縦置きなら上側）を押す
function Invoke-Time([string] $button, $widget = (Get-Widget)) {
    $element = Wait-Until { Find-Element $widget $button } 3
    if (-not $element) { Test-That "「$button」が見つかる" $false; return }
    $r = $element.Current.BoundingRectangle
    $bar = Get-Rect $taskbar
    if ($bar.Right - $bar.Left -gt $bar.Bottom - $bar.Top) { Invoke-Mouse ([int]($r.X - $r.Width)) ([int]($r.Y + $r.Height / 2)) }
    else { Invoke-Mouse ([int]($r.X + $r.Width)) ([int]($r.Y - $r.Height / 2)) }
}

# 時間の部分を押してパネルを開き、開くときの動きが終わるまで待つ
function Open-Panel([string] $button, $widget = (Get-Widget)) {
    Invoke-Time $button $widget
    [void](Wait-Until { Get-Panel } 5)
    Start-Sleep -Milliseconds 400
}

# ウィジェットを横にドラッグし、動いた距離を返す。画面のロックなどで途中で中断された場合も再現できる
function Invoke-Drag([int] $distance, [switch] $Interrupt) {
    $r = Get-Rect (Get-Widget)
    $trayLeft = (Get-Rect $tray).Left
    $x = $r.Left + 40
    $y = $r.Top + 14
    [void][Win]::SetCursorPos($x, $y)
    [Win]::mouse_event(2, 0, 0, 0, [IntPtr]::Zero)
    foreach ($step in 1..5) { Start-Sleep -Milliseconds 40; [void][Win]::SetCursorPos($x + $distance / 5 * $step, $y) }
    Start-Sleep -Milliseconds 100
    if ($Interrupt) {
        $ignored = [IntPtr]::Zero
        [void][Win]::SendMessageTimeout((Get-Widget), 0x1F, [IntPtr]::Zero, '', 2, 1000, [ref] $ignored) # WM_CANCELMODE
        [void][Win]::SetCursorPos($x, $y - 300)
    }
    [Win]::mouse_event(4, 0, 0, 0, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 1300
    $moved = (Get-Rect (Get-Widget)).Left - $r.Left
    # 離したあとに通知領域のアイコンが増減すると、ウィジェットも一緒に動くので、その分を除く
    if ($moved -ne $distance) { $moved -= (Get-Rect $tray).Left - $trayLeft }
    $moved
}

function Send-Keys([string] $keys) {
    [System.Windows.Forms.SendKeys]::SendWait($keys)
    Start-Sleep -Milliseconds 300
}

function Open-StartMenu {
    Send-Keys '^{ESC}'
    [void](Wait-Until { [Win]::Band($taskbar) -ne 1 } 5)
    Start-Sleep -Milliseconds 1000
}

function Close-StartMenu {
    Send-Keys '{ESC}'
    [void](Wait-Until { [Win]::Band($taskbar) -eq 1 } 5)
    Start-Sleep -Milliseconds 300
}

# 新しく開いたメニューのウィンドウを返す
function Wait-Menu($before) {
    Wait-Until {
        foreach ($hwnd in [Win]::TopLevel($script:app.Id)) {
            if ($hwnd -notin $before -and [Win]::IsWindowVisible($hwnd) -and (Find-Element $hwnd 'Task Watch を終了')) { return $hwnd }
        }
    } 3
}

# 右クリックのメニューを開き、そのウィンドウを返す
function Open-Menu($widget = (Get-Widget)) {
    $before = [Win]::TopLevel($script:app.Id)
    $r = Get-Rect $widget
    Invoke-Mouse ($r.Left + 12) ([int](($r.Top + $r.Bottom) / 2)) 'Right'
    Wait-Menu $before
}

# 起動直後はまだ中身が並んでいないので、通知領域ができるまで待つ
function Wait-Taskbar([double] $seconds) {
    Wait-Until {
        $h = [Win]::FindWindow('Shell_TrayWnd', $null)
        $tray = [Win]::FindWindowEx($h, [IntPtr]::Zero, 'TrayNotifyWnd', $null)
        $r = Get-Rect $tray
        if ($h -ne [IntPtr]::Zero -and $r.Right -gt $r.Left) { $h }
    } $seconds
}

# ウィジェットの真ん中を押したときに、ウィジェットに届くか。
# スタートメニューが開いている間は Get-Widget で見つからないので、開く前に調べておいたものを渡す
function Test-WidgetOnTop($widget = (Get-Widget)) {
    if (-not $widget) { return $false }
    $r = Get-Rect $widget
    [Win]::ProcessOf([Win]::At([int](($r.Left + $r.Right) / 2), [int](($r.Top + $r.Bottom) / 2))) -eq $script:app.Id
}

function Test-WidgetFollowsTaskbar {
    $widget = Get-Widget
    if (-not $widget) { return $false }
    $r = Get-Rect $widget
    $bar = Get-Rect $taskbar
    $r.Left -ge $bar.Left -and $r.Top -ge $bar.Top -and $r.Right -le $bar.Right -and $r.Bottom -le $bar.Bottom -and
        ($r.Bottom - $r.Top -eq $bar.Bottom - $bar.Top -or $r.Right - $r.Left -eq $bar.Right - $bar.Left)
}

# 初めてサインインした直後に出る案内（プライバシー設定、Edge の準備など）が、操作の邪魔をしないようにする
function Stop-FirstRunScreen {
    $policies = 'HKLM:\SOFTWARE\Policies\Microsoft'
    foreach ($policy in @('Windows\OOBE', 'DisablePrivacyExperience'), @('Edge', 'HideFirstRunExperience')) {
        $key = Join-Path $policies $policy[0]
        if (-not (Test-Path $key)) { [void](New-Item $key -Force) }
        Set-ItemProperty $key $policy[1] 1 -Type DWord
    }
    Get-Process WWAHost, msedge -ErrorAction Ignore | Stop-Process -Force
    Start-Sleep -Seconds 3
    $front = Get-Process -Id ([Win]::ProcessOf([Win]::GetForegroundWindow())) -ErrorAction Ignore
    if ($front.ProcessName -in 'SearchHost', 'StartMenuExperienceHost') { Send-Keys '{ESC}' }
}

# 想定外のエラーで止まっても、手がかりを残す
trap {
    Write-Host "中断: $_ (行 $($_.InvocationInfo.ScriptLineNumber))"
    Save-Screen '99-aborted'
    $log = Join-Path $settingsFolder 'error.log'
    if (Test-Path $log) { Get-Content $log }
    exit 1
}

# ---- 確認 ----

Write-Host "Windows: $([Environment]::OSVersion.VersionString) / $((Get-CimInstance Win32_OperatingSystem).Caption)"
[Win]::KeepClosed('wsl') # WSL の準備の案内は、テストの途中で開いてフォーカスを奪うことがある
Stop-FirstRunScreen
Write-Host "解像度の変更: $([Win]::SetResolution(1920, 1080))"
Start-Sleep -Seconds 3
$screen = Get-Rect ([Win]::GetDesktopWindow())
Write-Host "画面: $($screen.Right) x $($screen.Bottom)"
$taskbar = Wait-Taskbar 60
Write-Host "タスクバー: $([Win]::Describe($taskbar)) dpi=$([Win]::GetDpiForWindow($taskbar))"
[Win]::Children($taskbar) | ForEach-Object { Write-Host "    $([Win]::Describe($_))" }
Save-Screen '00-before'

Start-Process notepad.exe
$notepad = Wait-Until { $h = [Win]::FindWindow('Notepad', [NullString]::Value); if ([Win]::IsWindowVisible($h)) { $h } } 60
Start-Sleep -Seconds 2
function Invoke-Notepad { $r = Get-Rect $notepad; Invoke-Mouse ($r.Left + 300) ($r.Bottom - 150) } # 右側は操作パネルと重なる
Invoke-Notepad
Save-Screen '00-before-start'
$foreground = [Win]::GetForegroundWindow()
Write-Host "作業中のアプリ: $([Win]::Describe($foreground))"

Write-Host '初回の起動'
Remove-Item -Recurse -Force $settingsFolder -ErrorAction Ignore
Start-App
$widget = Get-Widget
Test-That 'ウィジェットが表示される' ([bool]$widget) $(if ($widget) { [Win]::Describe($widget) })
Test-That 'タスクバーより手前にある' { Test-WidgetOnTop }
$bar = Get-Rect $taskbar
Test-That 'タスクバーの中に収まっている' { Test-WidgetFollowsTaskbar }
$tray = [Win]::FindWindowEx($taskbar, [IntPtr]::Zero, 'TrayNotifyWnd', $null)
Test-That '通知領域のすぐ左にある' { (Get-Rect (Get-Widget)).Right -eq (Get-Rect $tray).Left }
Test-That '初回はパネルが開く' { Get-Panel }
$r = Get-Rect (Get-Panel)
$panelWidth = $r.Right - $r.Left
Save-Screen '01-first-run'
Send-Keys '{ESC}'
Test-That 'Esc でパネルが閉じる' { -not (Get-Panel) }
Test-That '閉じると作業中のアプリに戻る' { [Win]::GetForegroundWindow() -eq $foreground } { [Win]::Describe([Win]::GetForegroundWindow()) }

# 画面の部品を初めて調べるときは準備に数秒かかることがあるので、操作の確認に影響しないよう先に済ませておく
$watch = [System.Diagnostics.Stopwatch]::StartNew()
$ignored = [IntPtr]::Zero
[void][Win]::SendMessageTimeout((Get-Widget), 0, [IntPtr]::Zero, '', 2, 5000, [ref] $ignored) # WM_NULL
$response = $watch.ElapsedMilliseconds
$ready = Wait-Until { (Get-Texts (Get-Widget)) -contains '05:00' } 20
Test-That '最初は 5 分になっている' $ready
Write-Host "  アプリの応答: $response ms、画面の部品を調べる準備: $($watch.ElapsedMilliseconds - $response) ms"

Write-Host 'タスクバー上での操作'
$r = Get-Rect (Get-Widget)
[void][Win]::SetCursorPos($r.Left + 30, $r.Top + 14)
Start-Sleep -Milliseconds 300
Invoke-Wheel 2
Test-That 'ホイールで 1 分ずつ増える' { (Get-Texts (Get-Widget)) -contains '07:00' }
Invoke-Wheel -2
Test-That 'ホイールで 1 分ずつ減る' { (Get-Texts (Get-Widget)) -contains '05:00' }
Invoke-Element (Get-Widget) 'タイマー: 開始'
Test-That 'タイマーが始まる' { Find-Element (Get-Widget) 'タイマー: 一時停止' }
Invoke-Element (Get-Widget) 'ストップウォッチ: 開始'
Test-That 'ストップウォッチが始まる' { Find-Element (Get-Widget) 'ストップウォッチ: 一時停止' }
Test-That '操作してもフォーカスを奪わない' ([Win]::GetForegroundWindow() -eq $foreground)
Start-Sleep -Milliseconds 1200
Save-Screen '02-running'
Invoke-Element (Get-Widget) 'ストップウォッチ: ラップ'
Save-Screen '03-lap'
Start-Sleep -Milliseconds 700
Invoke-Element (Get-Widget) 'ストップウォッチ: ラップ'

Write-Host '操作パネル'
Open-Panel 'ストップウォッチ: 一時停止'
Test-That '時間を押すとパネルが開く' { Get-Panel }
Save-Screen '04-stopwatch-panel'
Set-Clipboard 'なし'
Invoke-Element (Get-Panel) 'ラップをコピー'
[void](Wait-Until { @(Get-Clipboard).Count -ge 3 } 5)
$clipboard = @(Get-Clipboard)
Test-That 'ラップをコピーできる' ($clipboard.Count -ge 3 -and $clipboard[1] -match '^\d+\t[\d:.]+\t[\d:.]+$') ($clipboard -join ' / ')
Open-Panel 'タイマー: 一時停止'
Save-Screen '05-timer-panel'
Invoke-Time 'タイマー: 一時停止'
Test-That 'もう一度押すとパネルが閉じる' { -not (Get-Panel) }
Open-Panel 'タイマー: 一時停止'
Invoke-Notepad
Test-That 'ほかの場所を押すとパネルが閉じる' { -not (Get-Panel) }
Invoke-Element (Get-Widget) 'タイマー: リセット'
Open-Panel 'タイマー: 開始'
Send-Keys '3{TAB}2'
Save-Screen '06-edit'
Send-Keys '{ENTER}'
Test-That 'キーボードで時間を入れて始められる' {
    (Find-Element (Get-Widget) 'タイマー: 一時停止') -and ((Get-Texts (Get-Widget)) -match '^03:0[0-2]$') } { (Get-Texts (Get-Widget)) -join ' ' }
Send-Keys '{ESC}'

Write-Host 'メニュー'
$menu = Open-Menu
Test-That '右クリックでメニューが開く' $menu
Save-Screen '07-menu'
Invoke-Notepad
Test-That 'ほかの場所を押すとメニューが閉じる' { $menu -and -not [Win]::IsWindowVisible($menu) -and (Get-Widget) }
$menu = Open-Menu
Test-That 'もう一度開ける' $menu
Send-Keys '{ESC}'
Test-That 'Esc でメニューが閉じる' { $menu -and -not [Win]::IsWindowVisible($menu) }
Test-That 'メニューを閉じると作業中のアプリに戻る' { [Win]::GetForegroundWindow() -eq $foreground } { [Win]::Describe([Win]::GetForegroundWindow()) }
[void](Open-Menu)
$menu = Open-Menu
Test-That '続けて右クリックしても開く' $menu
Send-Keys '{ESC}'
Test-That 'Esc で閉じて、作業中のアプリに戻る' { $menu -and -not [Win]::IsWindowVisible($menu) -and [Win]::GetForegroundWindow() -eq $foreground }
Open-Panel 'タイマー: 一時停止'
$before = [Win]::TopLevel($app.Id)
Invoke-Element (Get-Panel) '設定'
$menu = Wait-Menu $before
Save-Screen '07-panel-menu'
Invoke-Notepad
Test-That 'パネルのメニューを開いたままほかの場所を押すと、両方閉じる' {
    $menu -and -not [Win]::IsWindowVisible($menu) -and -not (Get-Panel) }
[void](Open-Menu)
Send-Keys '{DOWN}{DOWN}{DOWN}{ENTER}'
Test-That 'キーボードで選べる（横並び）' { (Get-Content $settingsPath) -contains 'SideBySide=True' }
Save-Screen '08-side-by-side'
[void](Open-Menu)
Send-Keys '{DOWN}{DOWN}{DOWN}{ENTER}'
Test-That 'もう一度選ぶと元に戻る' { (Get-Content $settingsPath) -contains 'SideBySide=False' }
function Get-Autostart { (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction Ignore).TaskWatch }
Invoke-Element (Open-Menu) 'サインイン時に自動で起動'
Test-That '自動起動を登録できる' { (Get-Autostart) -eq "`"$Exe`"" } { Get-Autostart }
Invoke-Element (Open-Menu) 'サインイン時に自動で起動'
Test-That '自動起動をやめられる' { -not (Get-Autostart) }

Write-Host 'タスクバーとの重なり'
$r = Get-Rect (Get-Widget)
Invoke-Mouse ($r.Left - 6) ($bar.Bottom - 4)
Start-Sleep -Milliseconds 500
Save-Screen '09-taskbar-clicked'
Test-That 'タスクバーを押しても隠れない' (Test-WidgetOnTop)
$widget = Get-Widget
Open-StartMenu
Save-Screen '10-start-menu'
Test-That 'スタートメニューを開いても隠れない' { Test-WidgetOnTop $widget }
Close-StartMenu
Test-That 'スタートメニューを閉じても隠れない' { Test-WidgetOnTop }

Write-Host 'スタートメニューを開いたままの操作'
# スタートメニューが開いている間は、パネルの中を押すまでフォーカスを移せない
Invoke-Notepad
Open-StartMenu
Open-Panel 'タイマー: 一時停止' $widget
Save-Screen '10-start-menu-panel'
Test-That 'パネルを開ける' { Get-Panel }
Close-StartMenu
Test-That 'スタートメニューを閉じるとパネルも閉じる' { -not (Get-Panel) }
Test-That '作業中のアプリに戻る' { [Win]::GetForegroundWindow() -eq $foreground } { [Win]::Describe([Win]::GetForegroundWindow()) }
Open-StartMenu
Open-Panel 'タイマー: 一時停止' $widget
Invoke-Element (Get-Panel) '+1分'
Test-That 'パネルの中を押すと、スタートメニューが閉じてそのまま使える' {
    (Get-Panel) -and [Win]::GetForegroundWindow() -eq (Get-Panel) -and [Win]::Band($taskbar) -eq 1 }
Send-Keys '{ESC}'
Test-That 'Esc で閉じて、作業中のアプリに戻る' {
    -not (Get-Panel) -and [Win]::GetForegroundWindow() -eq $foreground } { [Win]::Describe([Win]::GetForegroundWindow()) }
Open-StartMenu
$menu = Open-Menu $widget
Save-Screen '10-start-menu-menu'
Test-That 'メニューを開ける' $menu
Test-That 'メニューがタスクバーに隠れない' { $menu -and (Get-Rect $menu).Bottom -le (Get-Rect $taskbar).Top }
Close-StartMenu
Test-That 'スタートメニューを閉じるとメニューも閉じる' { $menu -and -not [Win]::IsWindowVisible($menu) }

Write-Host 'ドラッグ'
$moved = Invoke-Drag -200
Test-That 'ドラッグした分だけ動く' ($moved -eq -200) $moved
Save-Screen '11-dragged'
$moved = Invoke-Drag 60 -Interrupt
Test-That '途中で中断されても、その位置に落ち着く' ($moved -gt 0 -and $moved -le 60) $moved
Invoke-Time 'タイマー: 一時停止'
Test-That '中断したあとも、押せばパネルが開く' { Get-Panel }
Send-Keys '{ESC}'

Write-Host '全画面のアプリ'
$fullscreen = Start-Process pwsh -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command', @'
Add-Type -AssemblyName System.Windows.Forms
$form = [System.Windows.Forms.Form]::new()
$form.FormBorderStyle = 'None'
$form.StartPosition = 'Manual'
$form.BackColor = 'DarkSlateGray'
$form.Bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
[void]$form.ShowDialog()
'@
$covered = Wait-Until { [Win]::ProcessOf([Win]::At(300, 300)) -eq $fullscreen.Id } 15
Invoke-Mouse 300 300
Start-Sleep -Milliseconds 1500
Save-Screen '12-fullscreen'
Test-That '全画面のアプリの上には出ない' ($covered -and -not (Test-WidgetOnTop))
$widget = Get-Widget
Open-StartMenu
Save-Screen '12-fullscreen-start'
Test-That '全画面中にスタートメニューを開くと、タスクバーと一緒に出てくる' { Test-WidgetOnTop $widget }
Invoke-Element $widget 'タイマー: 一時停止'
Test-That 'そのまま操作できる' { Find-Element $widget 'タイマー: 再開' }
Close-StartMenu
Test-That 'スタートメニューを閉じると、また後ろに隠れる' { -not (Test-WidgetOnTop) }
Open-StartMenu
Open-Panel 'タイマー: 再開' $widget
Invoke-Element (Get-Panel) '+1分'
Save-Screen '12-fullscreen-panel'
Send-Keys '{ESC}'
Test-That 'パネルを使ったあとは、全画面のアプリに戻る' {
    [Win]::ProcessOf([Win]::GetForegroundWindow()) -eq $fullscreen.Id -and -not (Get-Panel) -and -not (Test-WidgetOnTop) } {
    [Win]::Describe([Win]::GetForegroundWindow()) }
$fullscreen.Kill()
Start-Sleep -Milliseconds 1500
Save-Screen '12-fullscreen-closed'
Test-That '全画面をやめると戻る' { Test-WidgetOnTop }
Invoke-Element (Get-Widget) 'タイマー: 再開'

$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
if (Test-Path $edge) {
    Start-Process $edge -ArgumentList '--no-first-run', '--new-window', 'about:blank'
    function Test-EdgeInFront {
        (Get-Process -Id ([Win]::ProcessOf([Win]::GetForegroundWindow())) -ErrorAction Ignore).ProcessName -eq 'msedge'
    }
    [void](Wait-Until { Test-EdgeInFront } 20)
    Start-Sleep -Seconds 4
    foreach ($what in '隠れる', '戻る') {
        $inFront = Wait-Until { Test-EdgeInFront } 5
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        [System.Windows.Forms.SendKeys]::SendWait('{F11}')
        $done = Wait-Until { (Test-WidgetOnTop) -eq ($what -eq '戻る') } 3
        $detail = "$($watch.ElapsedMilliseconds) ms"
        if (-not $inFront) { $detail += "、ブラウザーが手前にない: $([Win]::Describe([Win]::GetForegroundWindow()))" }
        Test-That "ブラウザーの F11 ですぐに$what" ($inFront -and $done -and $watch.ElapsedMilliseconds -lt 700) $detail
        Start-Sleep -Seconds 2
    }
    Save-Screen '12-browser'
    Test-That 'F11 で戻したあとも操作できる' (Test-WidgetOnTop)
    Get-Process msedge -ErrorAction Ignore | Stop-Process -Force
    Start-Sleep -Seconds 1
}

Write-Host '仮想デスクトップとデスクトップの表示'
[Win]::PressWithWindowsKey(@(0x11, 0x44)) # Win + Ctrl + D
$switched = Wait-Until { [Win]::IsCloaked($notepad) } 5
Start-Sleep -Milliseconds 1500
Save-Screen '13-virtual-desktop'
Test-That '別の仮想デスクトップでも表示される' ($switched -and -not [Win]::IsCloaked((Get-Widget)) -and (Test-WidgetOnTop))
[Win]::PressWithWindowsKey(@(0x11, 0x73)) # Win + Ctrl + F4
$switched = Wait-Until { -not [Win]::IsCloaked($notepad) } 5
Start-Sleep -Milliseconds 1500
Test-That '元のデスクトップに戻っても表示される' ($switched -and (Test-WidgetOnTop))
$r = Get-Rect $notepad
[Win]::PressWithWindowsKey(@(0x44)) # Win + D
$cleared = Wait-Until { [Win]::ProcessOf([Win]::At($r.Left + 300, $r.Bottom - 150)) -ne [Win]::ProcessOf($notepad) } 5
Start-Sleep -Milliseconds 1500
Save-Screen '13-show-desktop'
Test-That 'デスクトップを表示しても隠れない' ($cleared -and (Test-WidgetOnTop))
[Win]::PressWithWindowsKey(@(0x44))
Start-Sleep -Milliseconds 1500
Test-That 'デスクトップの表示をやめても隠れない' (Test-WidgetOnTop)
Invoke-Notepad

Write-Host '明るい配色'
$personalize = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$original = (Get-ItemProperty $personalize -ErrorAction Ignore).SystemUsesLightTheme
$opposite = if ($original -eq 1) { 0 } else { 1 }
if (-not (Test-Path $personalize)) { [void](New-Item $personalize -Force) }
Set-ItemProperty $personalize SystemUsesLightTheme $opposite -Type DWord
$ignored = [IntPtr]::Zero
[void][Win]::SendMessageTimeout([IntPtr]0xFFFF, 0x1A, [IntPtr]::Zero, 'ImmersiveColorSet', 2, 1000, [ref] $ignored)
Start-Sleep -Milliseconds 2500
Open-Panel 'タイマー: 一時停止'
Save-Screen '14-other-theme'
Send-Keys '{ESC}'

Write-Host '拡大率 150%'
$dpi = [Win]::GetDpiForWindow($taskbar)
Write-Host "  変更: $([Win]::SetScale(2))"
Start-Sleep -Seconds 4
Open-Panel 'タイマー: 一時停止'
Save-Screen '15-scaled'
Test-That '拡大率に合わせて表示し直す' { [Win]::GetDpiForWindow($taskbar) -gt $dpi -and (Test-WidgetFollowsTaskbar) } {
    "$dpi → $([Win]::GetDpiForWindow($taskbar)) $([Win]::Describe((Get-Widget)))" }
$r = Get-Rect (Get-Panel)
Test-That 'パネルの大きさも合っている' ($r.Right - $r.Left -eq $panelWidth * 1.5) "幅 $panelWidth → $($r.Right - $r.Left)"
Send-Keys '{ESC}'
[void][Win]::SetScale(0)
Start-Sleep -Seconds 4
Test-That '拡大率を戻しても合っている' { [Win]::GetDpiForWindow($taskbar) -eq $dpi -and (Test-WidgetFollowsTaskbar) } { [Win]::Describe((Get-Widget)) }

Write-Host '自動的に隠す'
$bar = Get-Rect $taskbar
# 隠れたタスクバーは画面の端に 2 ピクセルほど残る。ウィジェットはそこにも見えてはいけない
function Test-WidgetHidden {
    $r = Get-Rect (Get-Widget)
    $r.Top -gt $bar.Top -and [Win]::ProcessOf([Win]::At([int](($r.Left + $r.Right) / 2), $bar.Bottom - 1)) -ne $app.Id
}
[Win]::SetAutoHide($taskbar, $true)
Invoke-Notepad
Start-Sleep -Milliseconds 2500
Save-Screen '16-auto-hidden'
Test-That 'タスクバーと一緒に隠れる' { Test-WidgetHidden }
[void][Win]::SetCursorPos([int]($bar.Right / 2), $bar.Bottom - 1)
[Win]::mouse_event(1, 1, 5, 0, [IntPtr]::Zero) # 実際の移動として伝わるようにする
Start-Sleep -Milliseconds 1500
Save-Screen '16-auto-shown'
Test-That 'タスクバーと一緒に出てくる' { (Test-WidgetOnTop) -and (Get-Rect (Get-Widget)).Top -eq (Get-Rect $taskbar).Top }
Invoke-Notepad
Test-That 'もう一度隠れる' { Test-WidgetHidden }
$widget = Get-Widget
Open-StartMenu
Save-Screen '16-auto-hidden-start'
Test-That '隠れているときにスタートメニューを開いても、一緒に出てくる' { Test-WidgetOnTop $widget }
Close-StartMenu
[Win]::SetAutoHide($taskbar, $false)
Start-Sleep -Milliseconds 1500

Write-Host 'Explorer の再起動'
function Restart-Explorer {
    Get-Process explorer -ErrorAction Ignore | Stop-Process -Force
    Start-Sleep -Seconds 2
    $script:taskbar = Wait-Taskbar 10
    if (-not $taskbar) { Start-Process explorer.exe; $script:taskbar = Wait-Taskbar 20 }
    Stop-FirstRunScreen
    [void](Wait-Until { Test-WidgetOnTop } 10)
}
Restart-Explorer
Save-Screen '17-explorer-restarted'
Test-That '再起動後のタスクバーにも表示される' { (Test-WidgetOnTop) -and (Test-WidgetFollowsTaskbar) }
Test-That 'タイマーは動き続けている' { Find-Element (Get-Widget) 'タイマー: 一時停止' }

if ($isWindows10) {
    Write-Host '縦置きのタスクバー（Windows 10 のみ）'
    $rects = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StuckRects3'
    $settings = (Get-ItemProperty $rects).Settings
    foreach ($edge in 0, 1, 3) { # 左、上、下
        $settings[12] = $edge
        Set-ItemProperty $rects Settings $settings
        Restart-Explorer
        Open-Panel 'タイマー: 一時停止'
        Save-Screen "17-edge-$edge"
        Test-That "端が変わっても合っている ($edge)" { (Test-WidgetFollowsTaskbar) -and (Get-Panel) } {
            "$([Win]::Describe($taskbar)) / $([Win]::Describe((Get-Widget)))" }
        Send-Keys '{ESC}'
    }
}

Write-Host '二重起動'
$second = Start-Process $Exe -PassThru
Test-That '2 つ目はすぐに終了する' ($second.WaitForExit(5000))
Test-That '動いているほうのパネルが開く' { Get-Panel }
Send-Keys '{ESC}'

Write-Host '負荷'
$app.Refresh()
$cpu = $app.TotalProcessorTime.TotalMilliseconds
Start-Sleep -Seconds 10
$app.Refresh()
Write-Host ("  計測中の CPU 時間: {0:0} ms / 10 秒、メモリ: {1:0} MB" -f ($app.TotalProcessorTime.TotalMilliseconds - $cpu), ($app.PrivateMemorySize64 / 1MB))
Stop-App

Write-Host 'スタートメニューが開いている間に起動する'
# 「自動的に隠す」を一度でも使うと、Windows はスタートメニューを閉じても、ほかのウィンドウが押されるまで
# タスクバーを元の階層に戻さないことがある。メモ帳を手前にしてから開けば、閉じたときに戻る
Invoke-Notepad
Open-StartMenu
$app = Start-Process $Exe -PassThru
Start-Sleep -Seconds 3
Close-StartMenu
Test-That '閉じると表示される' { Test-WidgetOnTop }
$widget = Get-Widget
Open-StartMenu
Test-That '次にスタートメニューを開いても隠れない' { Test-WidgetOnTop $widget }
Close-StartMenu
Stop-App

Write-Host '時間切れ'
Set-Content $settingsPath "TimerDuration=2`r`nAnchor=Tray`r`nOffset=0`r`n"
Start-App
Start-Sleep -Seconds 1
$app.Refresh()
$cpu = $app.TotalProcessorTime.TotalMilliseconds
Start-Sleep -Seconds 5
$app.Refresh()
Write-Host ("  待機中の CPU 時間: {0:0} ms / 5 秒" -f ($app.TotalProcessorTime.TotalMilliseconds - $cpu))
Invoke-Element (Get-Widget) 'タイマー: 開始'
Test-That '時間切れになる' { Find-Element (Get-Widget) 'タイマー: 停止' }
foreach ($i in 1..4) { Save-Screen "18-finished-$i"; Start-Sleep -Milliseconds 300 }
Invoke-Time 'タイマー: 停止'
Test-That '点滅中に時間を押すと止まる' { Find-Element (Get-Widget) 'タイマー: 開始' }
Start-Sleep -Milliseconds 1000
Save-Screen '19-stopped'

Write-Host '終了'
Start-Sleep -Seconds 6 # Windows がすぐに消してくれなかった通知がメニューに重なることがあるので、消えるまで待つ
Invoke-Element (Open-Menu) 'Task Watch を終了'
Test-That 'メニューから終了できる' ($app.WaitForExit(5000))
Test-That '正常に終了する' ($app.HasExited -and $app.ExitCode -eq 0) "exit=$($app.ExitCode)"
Test-That 'エラーが記録されていない' (-not (Test-Path (Join-Path $settingsFolder 'error.log')))
if (Test-Path (Join-Path $settingsFolder 'error.log')) { Get-Content (Join-Path $settingsFolder 'error.log') }
Get-Content $settingsPath | ForEach-Object { Write-Host "    $_" }
Stop-App

if ($failures.Count -gt 0) {
    Write-Host "`n失敗: $($failures.Count) 件"
    $failures | ForEach-Object { Write-Host "  - $_" }
    exit 1
}
Write-Host "`nすべて成功しました"
