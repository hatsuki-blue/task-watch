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
using System.Runtime.InteropServices;
using System.Text;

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
}
'@
[void][Win]::SetProcessDpiAwarenessContext([IntPtr]-4)
$isWindows10 = [Environment]::OSVersion.Version.Build -lt 22000

Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class Z
{
    delegate bool EnumProc(IntPtr h, IntPtr p);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string c, string n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr p, IntPtr a, string c, string n);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr p);
    [DllImport("user32.dll")] static extern bool GetWindowBand(IntPtr h, out int band);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint c);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr c);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder t, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder t, int n);
    public static void Init() { SetProcessDpiAwarenessContext((IntPtr)(-4)); }
    static string Cls(IntPtr h) { var t = new StringBuilder(100); GetClassName(h, t, 100); return t.ToString(); }
    static string Txt(IntPtr h) { var t = new StringBuilder(100); GetWindowText(h, t, 100); return t.ToString(); }
    static int Band(IntPtr h) { int b; return GetWindowBand(h, out b) ? b : -1; }
    [StructLayout(LayoutKind.Sequential)] struct AB { public int Size; public IntPtr W; public uint M; public uint E; public int L, T, R, B; public IntPtr P; }
    [DllImport("shell32.dll")] static extern IntPtr SHAppBarMessage(uint m, ref AB d);
    [StructLayout(LayoutKind.Sequential)] struct RC { public int L, T, R, B; }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RC r);
    [StructLayout(LayoutKind.Sequential)] struct PT { public int X, Y; }
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(PT p);
    static string Rc(IntPtr h) { RC r; GetWindowRect(h, out r); return "(" + r.L + "," + r.T + ")-(" + r.R + "," + r.B + ")"; }
    static bool Reachable(IntPtr h) { RC r; GetWindowRect(h, out r); return WindowFromPoint(new PT { X = (r.L + r.R) / 2, Y = (r.T + r.B) / 2 }) == h; }
    static string Hide() { var d = new AB(); d.Size = Marshal.SizeOf(d); return ((int)SHAppBarMessage(4, ref d) & 1) == 1 ? "自動的に隠す=オン" : "自動的に隠す=オフ"; }
    public static bool HasTaskbar() { var t = FindWindow("Shell_TrayWnd", null); return t != IntPtr.Zero && FindWindowEx(t, IntPtr.Zero, "TrayNotifyWnd", null) != IntPtr.Zero; }
    public static string State()
    {
        var s = new StringBuilder(Hide() + " ");
        var listed = new HashSet<IntPtr>();
        EnumWindows((h, p) => { listed.Add(h); return true; }, IntPtr.Zero);
        for (var t = FindWindowEx(IntPtr.Zero, IntPtr.Zero, "Shell_TrayWnd", null); t != IntPtr.Zero; t = FindWindowEx(IntPtr.Zero, t, "Shell_TrayWnd", null))
        {
            uint pid; GetWindowThreadProcessId(t, out pid);
            s.Append("T[" + t.ToString("X") + " pid=" + pid + " 階層=" + Band(t) + (listed.Contains(t) ? " 列挙○" : " 列挙×") + (IsWindowVisible(t) ? "" : " 非表示") + " " + Rc(t) + "] ");
        }
        var w = FindWindowEx(IntPtr.Zero, IntPtr.Zero, null, "Task Watch ウィジェット");
        if (w != IntPtr.Zero) s.Append("W[階層=" + Band(w) + (IsWindowVisible(w) ? "" : " 非表示") + " " + Rc(w) + (Reachable(w) ? " 押せる" : " 押せない") + " 所有者=" + (GetWindow(w, 4) == IntPtr.Zero ? "なし" : Cls(GetWindow(w, 4))) + "] ");
        var f = GetForegroundWindow();
        s.Append("手前=" + Cls(f) + " \"" + Txt(f) + "\"");
        return s.ToString();
    }
}
'@

function Write-State([string] $when) { Write-Host "@@P $((Get-Date).ToString('mm:ss.f')) $when  $([Z]::State())" }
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
function Invoke-Time([string] $button) {
    $element = Wait-Until { Find-Element (Get-Widget) $button } 3
    if (-not $element) { Test-That "「$button」が見つかる" $false; return }
    $r = $element.Current.BoundingRectangle
    $bar = Get-Rect $taskbar
    if ($bar.Right - $bar.Left -gt $bar.Bottom - $bar.Top) { Invoke-Mouse ([int]($r.X - $r.Width)) ([int]($r.Y + $r.Height / 2)) }
    else { Invoke-Mouse ([int]($r.X + $r.Width)) ([int]($r.Y - $r.Height / 2)) }
}

# 時間の部分を押してパネルを開き、開くときの動きが終わるまで待つ
function Open-Panel([string] $button) {
    Invoke-Time $button
    [void](Wait-Until { Get-Panel } 5)
    Start-Sleep -Milliseconds 400
}

# ウィジェットを横にドラッグし、動いた距離を返す。画面のロックなどで途中で中断された場合も再現できる
function Invoke-Drag([int] $distance, [switch] $Interrupt) {
    $r = Get-Rect (Get-Widget)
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
    (Get-Rect (Get-Widget)).Left - $r.Left
}

function Send-Keys([string] $keys) {
    [System.Windows.Forms.SendKeys]::SendWait($keys)
    Start-Sleep -Milliseconds 300
}

function Open-StartMenu {
    Write-State '開く前'
    Send-Keys '^{ESC}'
    [void](Wait-Until { [Win]::Band($taskbar) -ne 1 } 5)
    Start-Sleep -Milliseconds 1000
    Write-State '開いた後'
}

function Close-StartMenu {
    Send-Keys '{ESC}'
    [void](Wait-Until { [Win]::Band($taskbar) -eq 1 } 5)
    Start-Sleep -Milliseconds 300
    Write-State '閉じた後'
}

# 右クリックのメニューを開き、そのウィンドウを返す
function Open-Menu {
    $before = [Win]::TopLevel($script:app.Id)
    $r = Get-Rect (Get-Widget)
    Invoke-Mouse ($r.Left + 12) ([int](($r.Top + $r.Bottom) / 2)) 'Right'
    Wait-Until {
        foreach ($hwnd in [Win]::TopLevel($script:app.Id)) {
            if ($hwnd -notin $before -and [Win]::IsWindowVisible($hwnd) -and (Find-Element $hwnd 'Task Watch を終了')) { return $hwnd }
        }
    } 3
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

# 初めてサインインした直後に出る案内（プライバシー設定、Edge や WSL の準備など）が、操作の邪魔をしないようにする
function Stop-FirstRunScreen {
    $policies = 'HKLM:\SOFTWARE\Policies\Microsoft'
    foreach ($policy in @('Windows\OOBE', 'DisablePrivacyExperience'), @('Edge', 'HideFirstRunExperience')) {
        $key = Join-Path $policies $policy[0]
        if (-not (Test-Path $key)) { [void](New-Item $key -Force) }
        Set-ItemProperty $key $policy[1] 1 -Type DWord
    }
    Get-Process WWAHost, msedge, wsl -ErrorAction Ignore | Stop-Process -Force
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

Invoke-Element (Get-Widget) 'タイマー: 開始'

$rects = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StuckRects3'
function Write-Saved([string] $when) {
    $s = (Get-ItemProperty $rects).Settings
    Write-Host "@@P $((Get-Date).ToString('mm:ss.f')) $when  保存されている設定 [8]=$($s[8]) [12]=$($s[12])"
}
function Section([string] $title) { Write-Host "@@P ==== $title" }
function Watch([string] $what) { Start-Sleep -Milliseconds 500; Write-State "$what 0.5秒"; Start-Sleep -Milliseconds 2500; Write-State "$what 3秒" }
function Invoke-Desktop { Invoke-Mouse 1750 300 }
function Show-Bar {
    $b = Get-Rect ([Win]::GetDesktopWindow())
    [void][Win]::SetCursorPos(900, $b.Bottom - 1); [Win]::mouse_event(1, 1, 5, 0, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 1500
}
function Start-Menu2 { Send-Keys '^{ESC}'; Start-Sleep -Milliseconds 1300 }




$bar0 = Get-Rect $taskbar
$widget = Get-Widget
$home0 = Get-Rect $widget
function Panel-State { $p = Get-Panel; if ($p) { "パネル=[$((Get-Texts $p | Select-Object -First 6) -join ' ')]" } else { 'パネル=なし' } }
function State([string] $what) { Write-State $what; Write-Host "@@P       $(Panel-State)  ウィジェット=[$((Get-Texts $widget) -join ' ')]" }
function Click-Time([int] $row = 0) { Invoke-Mouse ($home0.Left + 40) ($home0.Top + 12 + 20 * $row) }
function Esc { Send-Keys '{ESC}'; Start-Sleep -Milliseconds 700 }

Section 'A1 スタートメニュー → 時間を押す → 数字を打って Enter → Esc'
Start-Menu2; Write-State '開いて'
Click-Time; State '時間を押して0.3秒'; Start-Sleep -Milliseconds 1200; State '時間を押して1.5秒'
Save-Screen '20-state'
Send-Keys '3{TAB}2'; Send-Keys '{ENTER}'; Start-Sleep -Milliseconds 500; State '03:02 と打って Enter'
Esc; State 'Esc'
Start-Sleep -Seconds 2; State 'Esc 3秒'

Section 'A2 スタートメニュー → 時間を押す → もう一度押す'
Start-Menu2; Click-Time; Start-Sleep -Milliseconds 700; State '1回目'
Click-Time; Start-Sleep -Milliseconds 700; State '2回目'
Invoke-Notepad

Section 'A3 スタートメニュー → 時間を押す → メモ帳を押す'
Start-Menu2; Click-Time; Start-Sleep -Milliseconds 700; State '時間を押して'
Invoke-Notepad; Start-Sleep -Milliseconds 700; State 'メモ帳を押して'

Section 'A4 スタートメニュー → 右クリック → Esc'
Start-Menu2; Invoke-Mouse ($home0.Left + 12) ([int](($home0.Top + $home0.Bottom) / 2)) 'Right'
Start-Sleep -Milliseconds 1200; State '右クリックして'
Save-Screen '21-state'
Esc; State 'Esc'
Invoke-Notepad

Section 'A5 スタートメニュー → ボタンを押す → Esc'
$stopwatchButton = (Find-Element $widget 'ストップウォッチ: 開始').Current.BoundingRectangle
Start-Menu2; Invoke-Mouse ([int]($stopwatchButton.X + $stopwatchButton.Width / 2)) ([int]($stopwatchButton.Y + $stopwatchButton.Height / 2))
Start-Sleep -Milliseconds 700; State 'ストップウォッチを始めて'
Esc; State 'Esc'

Section 'B1 全画面 → スタートメニュー → 時間を押す → Esc'
$fullscreen = Start-Process pwsh -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command', @'
Add-Type -AssemblyName System.Windows.Forms
$form = [System.Windows.Forms.Form]::new()
$form.FormBorderStyle = 'None'
$form.StartPosition = 'Manual'
$form.BackColor = 'DarkSlateGray'
$form.Bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
[void]$form.ShowDialog()
'@
[void](Wait-Until { [Win]::ProcessOf([Win]::At(300, 300)) -eq $fullscreen.Id } 15)
Invoke-Mouse 300 300; Start-Sleep -Milliseconds 1500; State '全画面にして'
Start-Menu2; State '開いて'
Click-Time; Start-Sleep -Milliseconds 1200; State '時間を押して'
Save-Screen '22-state'
Esc; State 'Esc'; Start-Sleep -Seconds 2; State 'Esc 3秒'
Save-Screen '23-state'
Section 'B2 全画面 → スタートメニュー → 右クリック → Esc'
Invoke-Mouse 300 300; Start-Sleep -Milliseconds 700
Start-Menu2; Invoke-Mouse ($home0.Left + 12) ([int](($home0.Top + $home0.Bottom) / 2)) 'Right'
Start-Sleep -Milliseconds 1200; State '右クリックして'
Save-Screen '24-state'
Esc; State 'Esc'; Start-Sleep -Seconds 2; State 'Esc 3秒'
Section 'B3 全画面 → 時間切れ → スタートメニュー → 時間を押して止める → Esc'
Invoke-Mouse 300 300; Start-Sleep -Milliseconds 700
Start-Menu2; Click-Time; Start-Sleep -Milliseconds 700; State '時間を押して'
Invoke-Element (Get-Panel) 'リセット'; Start-Sleep -Milliseconds 400; State 'リセットして'
Send-Keys '{ESC}'; Start-Menu2; Click-Time; Start-Sleep -Milliseconds 700
Send-Keys '0{TAB}2'; Send-Keys '{ENTER}'; Start-Sleep -Milliseconds 300; State '00:02 と打って Enter'
Esc; Start-Sleep -Seconds 3; State '時間切れ'
Start-Menu2; State '開いて'
Save-Screen '25-state'
Click-Time; Start-Sleep -Milliseconds 700; State '時間を押して'
Esc; State 'Esc'
$fullscreen.Kill(); Start-Sleep -Milliseconds 1500; State '全画面をやめて'

[Win]::SetAutoHide($taskbar, $true); Start-Sleep -Milliseconds 1500
Section 'C 自動的に隠す、スタートメニューを閉じてもマウスがタスクバーの上 → 時間を押す → もう一度押す'
Invoke-Notepad; Show-Bar; Start-Menu2; Send-Keys '{ESC}'; Start-Sleep -Milliseconds 1000; State '開いて閉じて'
Click-Time; Start-Sleep -Milliseconds 700; State '1回目'
Click-Time; Start-Sleep -Milliseconds 700; State '2回目'
Click-Time; Start-Sleep -Milliseconds 700; State '3回目'
Esc; State 'Esc'
Invoke-Notepad; Start-Sleep -Milliseconds 700; State 'メモ帳を押して'
[Win]::SetAutoHide($taskbar, $false); Start-Sleep -Milliseconds 1500; State 'オフに戻して'
$log = Join-Path $settingsFolder 'error.log'
Write-Host "@@P エラーの記録: $(if (Test-Path $log) { Get-Content $log -Raw } else { 'なし' })"
Stop-App
