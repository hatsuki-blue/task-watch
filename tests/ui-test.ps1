<#
.SYNOPSIS
本物の Windows のタスクバー上で Task Watch を動かし、マウスとキーボードで操作して確かめる。

.DESCRIPTION
GitHub Actions の Windows で実行するためのスクリプト。操作のたびに画面を撮って Output に保存する。
設定ファイルの書き換え、Explorer の再起動、配色の変更などを行うので、普段使っている PC では実行しないこと。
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
using System.Runtime.InteropServices;
using System.Text;

public static class Win
{
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct APPBARDATA {
        public int Size; public IntPtr Window; public uint Callback; public uint Edge; public RECT Rect; public IntPtr Param; }
    delegate bool EnumProc(IntPtr hwnd, IntPtr param);

    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string name);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string name);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT point);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, int x, int y, int data, IntPtr extra);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr hwnd);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] public static extern int GetWindowLong(IntPtr hwnd, int index);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder text, int max);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder text, int max);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, IntPtr param);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, EnumProc proc, IntPtr param);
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

    public static uint ProcessAt(int x, int y)
    {
        uint pid; GetWindowThreadProcessId(WindowFromPoint(new POINT { X = x, Y = y }), out pid); return pid;
    }

    public static void SetAutoHide(IntPtr taskbar, bool on)
    {
        var data = new APPBARDATA { Window = taskbar, Param = (IntPtr)(on ? 1 : 2) };
        data.Size = Marshal.SizeOf(data);
        SHAppBarMessage(10, ref data);
    }
}
'@
[void][Win]::SetProcessDpiAwarenessContext([IntPtr]-4)

# ---- 補助 ----

function Save-Screen([string] $name) {
    $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $image = [System.Drawing.Bitmap]::new($bounds.Width, $bounds.Height)
    $graphics = [System.Drawing.Graphics]::FromImage($image)
    $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
    $graphics.Dispose()
    $image.Save((Join-Path $Output "$name.png"))
    $image.Dispose()
}

function Test-That([string] $what, [bool] $ok, [string] $detail = '') {
    Write-Host "$(if ($ok) { '  OK  ' } else { '  NG  ' }) $what $detail"
    if (-not $ok) { $failures.Add($what) }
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

function Get-Rect([IntPtr] $hwnd) {
    $rect = [Win+RECT]::new()
    [void][Win]::GetWindowRect($hwnd, [ref] $rect)
    $rect
}

function Start-App {
    $script:app = Start-Process $Exe -PassThru
    [void](Wait-Until { Get-Widget })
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
function Find-Element([IntPtr] $window, [string] $name) {
    $root = [System.Windows.Automation.AutomationElement]::FromHandle($window)
    $condition = [System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::NameProperty, $name)
    $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
}

function Get-Texts([IntPtr] $window) {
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

function Invoke-Element([IntPtr] $window, [string] $name, [string] $button = 'Left') {
    $element = Wait-Until { Find-Element $window $name } 3
    if (-not $element) { Test-That "「$name」が見つかる" $false; return }
    $r = $element.Current.BoundingRectangle
    Invoke-Mouse ([int]($r.X + $r.Width / 2)) ([int]($r.Y + $r.Height / 2)) $button
}

# ウィジェットの時間の部分（ボタンの左側）を押す
function Invoke-Time([string] $button) {
    $r = (Find-Element (Get-Widget) $button).Current.BoundingRectangle
    Invoke-Mouse ([int]($r.X - $r.Width)) ([int]($r.Y + $r.Height / 2))
}

function Send-Keys([string] $keys) {
    [System.Windows.Forms.SendKeys]::SendWait($keys)
    Start-Sleep -Milliseconds 300
}

function Get-Taskbar { [Win]::FindWindow('Shell_TrayWnd', $null) }

function Test-WidgetOnTop {
    $widget = Get-Widget
    if (-not $widget) { return $false }
    $r = Get-Rect $widget
    [Win]::ProcessAt([int](($r.Left + $r.Right) / 2), [int](($r.Top + $r.Bottom) / 2)) -eq $script:app.Id
}

# ---- 確認 ----

Write-Host "Windows: $([Environment]::OSVersion.VersionString) / $((Get-CimInstance Win32_OperatingSystem).Caption)"
Write-Host "画面: $([System.Windows.Forms.SystemInformation]::VirtualScreen)"
$taskbar = Wait-Until { $h = Get-Taskbar; if ($h -ne [IntPtr]::Zero) { $h } } 30
Write-Host "タスクバー: $([Win]::Describe($taskbar)) dpi=$([Win]::GetDpiForWindow($taskbar))"
[Win]::Children($taskbar) | ForEach-Object { Write-Host "    $([Win]::Describe($_))" }
Save-Screen '00-before'

Write-Host '初回の起動'
Remove-Item -Recurse -Force $settingsFolder -ErrorAction Ignore
Start-App
$widget = Get-Widget
Test-That 'ウィジェットが表示される' ([bool]$widget) $(if ($widget) { [Win]::Describe($widget) })
Test-That 'タスクバーより手前にある' (Test-WidgetOnTop)
$bar = Get-Rect $taskbar
$r = Get-Rect $widget
Test-That 'タスクバーの中に収まっている' ($r.Top -eq $bar.Top -and $r.Bottom -eq $bar.Bottom -and $r.Left -ge $bar.Left -and $r.Right -le $bar.Right)
$tray = [Win]::FindWindowEx($taskbar, [IntPtr]::Zero, 'TrayNotifyWnd', $null)
Test-That '通知領域のすぐ左にある' ($r.Right -eq (Get-Rect $tray).Left)
Test-That '初回はパネルが開く' ([bool](Get-Panel))
Save-Screen '01-first-run'
Send-Keys '{ESC}'
Test-That 'Esc でパネルが閉じる' (-not (Get-Panel))

Write-Host 'タスクバー上での操作'
$foreground = [Win]::GetForegroundWindow()
Invoke-Element (Get-Widget) 'タイマー: 開始'
Test-That 'タイマーが始まる' ([bool](Find-Element (Get-Widget) 'タイマー: 一時停止'))
Invoke-Element (Get-Widget) 'ストップウォッチ: 開始'
Test-That 'ストップウォッチが始まる' ([bool](Find-Element (Get-Widget) 'ストップウォッチ: 一時停止'))
Test-That '操作してもフォーカスを奪わない' ([Win]::GetForegroundWindow() -eq $foreground)
Start-Sleep -Milliseconds 1200
Save-Screen '02-running'
Invoke-Element (Get-Widget) 'ストップウォッチ: ラップ'
Save-Screen '03-lap'
Start-Sleep -Milliseconds 700
Invoke-Element (Get-Widget) 'ストップウォッチ: ラップ'

Write-Host '操作パネル'
Invoke-Time 'ストップウォッチ: 一時停止'
Start-Sleep -Milliseconds 400
Test-That '時間を押すとパネルが開く' ([bool](Get-Panel))
Save-Screen '04-stopwatch-panel'
Invoke-Time 'タイマー: 一時停止'
Start-Sleep -Milliseconds 400
Save-Screen '05-timer-panel'
Invoke-Time 'タイマー: 一時停止'
Test-That 'もう一度押すとパネルが閉じる' (-not (Get-Panel))
Invoke-Time 'タイマー: 一時停止'
Invoke-Mouse 200 200
Test-That 'ほかの場所を押すとパネルが閉じる' (-not (Get-Panel))
Invoke-Element (Get-Widget) 'タイマー: リセット'
Invoke-Time 'タイマー: 開始'
Start-Sleep -Milliseconds 300
Send-Keys '3{TAB}2'
Save-Screen '06-edit'
Send-Keys '{ENTER}'
$texts = (Get-Texts (Get-Widget)) -join ' '
Test-That 'キーボードで時間を入れて始められる' ($texts -match '03:0[12]') $texts
Send-Keys '{ESC}'

Write-Host 'メニュー'
$r = Get-Rect (Get-Widget)
Invoke-Mouse ($r.Left + 20) ([int](($r.Top + $r.Bottom) / 2)) 'Right'
Start-Sleep -Milliseconds 300
Save-Screen '07-menu'
$menus = [Win]::TopLevel($app.Id).Count
Invoke-Mouse 200 200
Start-Sleep -Milliseconds 300
Test-That 'ほかの場所を押すとメニューが閉じる' ([Win]::TopLevel($app.Id).Count -lt $menus)

Write-Host 'タスクバーとの重なり'
Invoke-Mouse ([int](($bar.Left + $r.Left) / 2)) ($bar.Bottom - 4)
Test-That 'タスクバーを押しても隠れない' (Test-WidgetOnTop)
Send-Keys '^{ESC}'
Start-Sleep -Milliseconds 1500
Save-Screen '08-start-menu'
Test-That 'スタートメニューを開いても隠れない' (Test-WidgetOnTop)
Send-Keys '{ESC}'

Write-Host 'ドラッグ'
$before = Get-Rect (Get-Widget)
$x = $before.Left + 40
$y = [int](($before.Top + $before.Bottom) / 2)
[void][Win]::SetCursorPos($x, $y)
[Win]::mouse_event(2, 0, 0, 0, [IntPtr]::Zero)
foreach ($step in 1..5) { Start-Sleep -Milliseconds 40; [void][Win]::SetCursorPos($x - 40 * $step, $y) }
Start-Sleep -Milliseconds 100
[Win]::mouse_event(4, 0, 0, 0, [IntPtr]::Zero)
Start-Sleep -Milliseconds 1300
$after = Get-Rect (Get-Widget)
Test-That 'ドラッグした分だけ動く' ($after.Left -eq $before.Left - 200) "$($before.Left) → $($after.Left)"
Save-Screen '09-dragged'

Write-Host '全画面のアプリ'
$form = [System.Windows.Forms.Form]::new()
$form.FormBorderStyle = 'None'
$form.BackColor = 'DarkSlateGray'
$form.Bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$form.Show()
$form.Activate()
foreach ($i in 1..20) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 }
Save-Screen '10-fullscreen'
Test-That '全画面のアプリの上には出ない' (-not (Test-WidgetOnTop))
$form.Close()
Start-Sleep -Milliseconds 1500
Test-That '全画面をやめると戻る' (Test-WidgetOnTop)

Write-Host '明るい配色'
$personalize = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$original = (Get-ItemProperty $personalize -ErrorAction Ignore).SystemUsesLightTheme
$opposite = if ($original -eq 1) { 0 } else { 1 }
New-Item $personalize -Force -ErrorAction Ignore | Out-Null
Set-ItemProperty $personalize SystemUsesLightTheme $opposite -Type DWord
$ignored = [IntPtr]::Zero
[void][Win]::SendMessageTimeout([IntPtr]0xFFFF, 0x1A, [IntPtr]::Zero, 'ImmersiveColorSet', 2, 1000, [ref] $ignored)
Start-Sleep -Milliseconds 2500
Invoke-Time 'タイマー: 一時停止'
Start-Sleep -Milliseconds 400
Save-Screen '11-other-theme'
Send-Keys '{ESC}'

Write-Host '自動的に隠す'
[Win]::SetAutoHide($taskbar, $true)
Invoke-Mouse 200 200
Start-Sleep -Milliseconds 2500
Save-Screen '12-auto-hidden'
Test-That 'タスクバーと一緒に隠れる' (-not (Get-Widget)) $(if (Get-Widget) { [Win]::Describe((Get-Widget)) })
[void][Win]::SetCursorPos([int]($bar.Right / 2), $bar.Bottom - 1)
Start-Sleep -Milliseconds 1500
Save-Screen '13-auto-shown'
$bar2 = Get-Rect $taskbar
$r = if (Get-Widget) { Get-Rect (Get-Widget) }
Test-That 'タスクバーと一緒に出てくる' ($r -and $r.Top -eq $bar2.Top) "$($r.Top) / $($bar2.Top)"
[Win]::SetAutoHide($taskbar, $false)
Start-Sleep -Milliseconds 1500

Write-Host 'Explorer の再起動'
Get-Process explorer -ErrorAction Ignore | Stop-Process -Force
Start-Sleep -Seconds 2
$newTaskbar = Wait-Until { $h = Get-Taskbar; if ($h -ne [IntPtr]::Zero -and $h -ne $taskbar) { $h } } 10
if (-not $newTaskbar) { Start-Process explorer.exe; $newTaskbar = Wait-Until { $h = Get-Taskbar; if ($h -ne [IntPtr]::Zero) { $h } } 20 }
[void](Wait-Until { Test-WidgetOnTop } 10)
Start-Sleep -Milliseconds 1500
Save-Screen '14-explorer-restarted'
Test-That '再起動後のタスクバーにも表示される' (Test-WidgetOnTop)
Test-That 'タイマーは動き続けている' ([bool](Find-Element (Get-Widget) 'タイマー: 一時停止'))
$taskbar = $newTaskbar

Write-Host '二重起動'
$second = Start-Process $Exe -PassThru
Test-That '2 つ目はすぐに終了する' ($second.WaitForExit(5000))
Test-That '動いているほうのパネルが開く' ([bool](Wait-Until { Get-Panel } 3))
Send-Keys '{ESC}'

Write-Host '負荷'
$app.Refresh()
$cpu = $app.TotalProcessorTime.TotalMilliseconds
Start-Sleep -Seconds 10
$app.Refresh()
Write-Host ("  計測中の CPU 時間: {0:0} ms / 10 秒、メモリ: {1:0} MB" -f ($app.TotalProcessorTime.TotalMilliseconds - $cpu), ($app.PrivateMemorySize64 / 1MB))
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
$stop = Wait-Until { Find-Element (Get-Widget) 'タイマー: 停止' } 5
Test-That '時間切れになる' ([bool]$stop)
foreach ($i in 1..4) { Save-Screen "15-finished-$i"; Start-Sleep -Milliseconds 300 }
Invoke-Time 'タイマー: 停止'
Test-That '点滅中に時間を押すと止まる' ([bool](Find-Element (Get-Widget) 'タイマー: 開始'))

Write-Host '終了'
$r = Get-Rect (Get-Widget)
Invoke-Mouse ($r.Left + 20) ([int](($r.Top + $r.Bottom) / 2)) 'Right'
Start-Sleep -Milliseconds 300
Send-Keys '{UP}{ENTER}'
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
