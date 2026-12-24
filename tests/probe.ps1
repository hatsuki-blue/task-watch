# 一時的: スタートメニューを閉じても、タスクバーが特別な階層に残ったままになる条件を調べる
param([Parameter(Mandatory)] [string] $Exe)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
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
    public static bool HasTaskbar() { var t = FindWindow("Shell_TrayWnd", null); return t != IntPtr.Zero && FindWindowEx(t, IntPtr.Zero, "TrayNotifyWnd", null) != IntPtr.Zero; }
    public static string State()
    {
        var s = new StringBuilder();
        var listed = new HashSet<IntPtr>();
        EnumWindows((h, p) => { listed.Add(h); return true; }, IntPtr.Zero);
        for (var t = FindWindowEx(IntPtr.Zero, IntPtr.Zero, "Shell_TrayWnd", null); t != IntPtr.Zero; t = FindWindowEx(IntPtr.Zero, t, "Shell_TrayWnd", null))
        {
            uint pid; GetWindowThreadProcessId(t, out pid);
            s.Append("T[" + t.ToString("X") + " pid=" + pid + " 階層=" + Band(t) + (listed.Contains(t) ? " 列挙○" : " 列挙×") + (IsWindowVisible(t) ? "" : " 非表示") + "] ");
        }
        var w = FindWindowEx(IntPtr.Zero, IntPtr.Zero, null, "Task Watch ウィジェット");
        if (w != IntPtr.Zero) s.Append("W[階層=" + Band(w) + (IsWindowVisible(w) ? "" : " 非表示") + " 所有者=" + (GetWindow(w, 4) == IntPtr.Zero ? "なし" : Cls(GetWindow(w, 4))) + "] ");
        var f = GetForegroundWindow();
        s.Append("手前=" + Cls(f) + " \"" + Txt(f) + "\"");
        return s.ToString();
    }
}
'@
[Z]::Init()
function Log([string] $text) { Write-Host "@@P $text" }
function Key([string] $keys) { [System.Windows.Forms.SendKeys]::SendWait($keys) }
function Test-Menu([string] $title) {
    Log "-- $title"
    Log "   前           $([Z]::State())"
    Key '^{ESC}'; Start-Sleep -Milliseconds 1500
    Log "   開いて1.5秒  $([Z]::State())"
    Key '{ESC}'; Start-Sleep -Milliseconds 500
    Log "   閉じて0.5秒  $([Z]::State())"
    Start-Sleep -Milliseconds 2500
    Log "   閉じて3秒    $([Z]::State())"
}
function Restart-Explorer {
    Get-Process explorer -ErrorAction Ignore | Stop-Process -Force
    Start-Sleep -Seconds 2
    foreach ($i in 1..100) { if ([Z]::HasTaskbar()) { break }; Start-Sleep -Milliseconds 100 }
    if (-not [Z]::HasTaskbar()) { Log '   explorer を手動で起動'; Start-Process explorer.exe; Start-Sleep -Seconds 4 }
    Start-Sleep -Seconds 2
}
$folder = Join-Path $env:APPDATA 'TaskWatch'
[void](New-Item -ItemType Directory -Force $folder); Set-Content (Join-Path $folder 'settings.ini') 'TimerDuration=300'
Get-Process WWAHost, msedge -ErrorAction Ignore | Stop-Process -Force
Key '{ESC}'; Start-Sleep -Seconds 1

Log '=== アプリなし'
Test-Menu '最初'
Restart-Explorer; Test-Menu 'Explorer を 1 回再起動したあと'; Test-Menu '同じ状態でもう一度'
Restart-Explorer; Test-Menu 'Explorer を 2 回再起動したあと'

Log '=== アプリあり'
$app = Start-Process $Exe -PassThru; Start-Sleep -Seconds 3
Test-Menu '普通に起動'
Restart-Explorer; Test-Menu 'Explorer を 3 回再起動したあと'; Test-Menu '同じ状態でもう一度'
$app.Kill(); Start-Sleep -Milliseconds 500; Test-Menu 'アプリを終了したあと'

Log '=== スタートメニューが開いている間に起動'
Key '^{ESC}'; Start-Sleep -Milliseconds 1500; Log "   開いて1.5秒  $([Z]::State())"
$app = Start-Process $Exe -PassThru; Start-Sleep -Seconds 3; Log "   起動して3秒  $([Z]::State())"
Key '{ESC}'; Start-Sleep -Milliseconds 500; Log "   閉じて0.5秒  $([Z]::State())"
Start-Sleep -Milliseconds 2500; Log "   閉じて3秒    $([Z]::State())"
Test-Menu 'そのあと'
$app.Kill()
