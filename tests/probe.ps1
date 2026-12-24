# 一時的: 全画面中にスタートメニューを開いたとき、ウィジェットをタスクバーの手前に出す方法を調べる
param([Parameter(Mandatory)] [string] $Exe)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class Z
{
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string c, string n);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(POINT p);
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint f);
    [DllImport("user32.dll")] static extern bool GetWindowBand(IntPtr h, out int band);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int t, uint f);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] static extern IntPtr SetWindowLongPtr(IntPtr h, int i, IntPtr v);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint c);
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr c);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder t, int n);
    static IntPtr T, W;

    public static void Init() { SetProcessDpiAwarenessContext((IntPtr)(-4)); }
    public static bool Find() { T = FindWindow("Shell_TrayWnd", null); W = FindWindow(null, "Task Watch ウィジェット"); return W != IntPtr.Zero; }
    static string Name(IntPtr h)
    {
        if (h == IntPtr.Zero) return "0";
        if (h == T) return "T"; if (h == W) return "W";
        var t = new StringBuilder(100); GetClassName(h, t, 100); return t.ToString().Split('.')[0];
    }
    static string One(IntPtr h) { int b; if (!GetWindowBand(h, out b)) b = -1; return b + ((GetWindowLong(h, -20) & 8) != 0 ? "t" : "n"); }
    public static string State()
    {
        RECT r; GetWindowRect(W, out r);
        var hit = GetAncestor(WindowFromPoint(new POINT { X = (r.L + r.R) / 2, Y = (r.T + r.B) / 2 }), 2);
        return "T=" + One(T) + " W=" + One(W) + " hit=" + Name(hit) + " Tの手前=" + Name(GetWindow(T, 3)) + " Wの次=" + Name(GetWindow(W, 2)) + " owner=" + Name(GetWindow(W, 4));
    }
    const uint Keep = 1 | 2 | 0x10; // NOSIZE | NOMOVE | NOACTIVATE
    public static string Try(int way)
    {
        bool ok = true;
        switch (way)
        {
            case 1: ok = SetWindowPos(W, (IntPtr)0, 0, 0, 0, 0, Keep | 0x200); break;
            case 2: ok = SetWindowPos(W, (IntPtr)(-1), 0, 0, 0, 0, Keep | 0x200); break;
            case 3: ok = SetWindowPos(W, (IntPtr)(-1), 0, 0, 0, 0, Keep); break;
            case 4: SetWindowLongPtr(W, -8, T); ok = SetWindowPos(W, (IntPtr)(-1), 0, 0, 0, 0, Keep | 0x200); break;
            case 5: ShowWindow(W, 0); ShowWindow(W, 8); break;
            case 6: ok = SetWindowPos(T, W, 0, 0, 0, 0, Keep | 0x200); break;
            case 7: SetWindowLongPtr(W, -8, IntPtr.Zero); SetWindowLongPtr(W, -8, T); ok = SetWindowPos(W, (IntPtr)(-1), 0, 0, 0, 0, Keep | 0x200); break;
        }
        return ok ? "" : " (失敗 " + Marshal.GetLastWin32Error() + ")";
    }
}
'@
[Z]::Init()
$names = '何もしない', 'TOP', 'TOPMOST', 'TOPMOST(所有者ごと)', '所有者を設定し直す+TOPMOST', '隠して出す', 'タスクバーをWの後ろへ', '所有者を外して戻す+TOPMOST'
function Log([string] $text) { Write-Host "@@P $text" }
function Start-Menu { [System.Windows.Forms.SendKeys]::SendWait('^{ESC}') }
function Stop-Menu { [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 900 }
function Test-Cycle([int[]] $ways) {
    foreach ($way in $ways) {
        Start-Menu
        Start-Sleep -Milliseconds 150; $a = [Z]::State()
        Start-Sleep -Milliseconds 1200; $b = [Z]::State()
        $error1 = [Z]::Try($way)
        Start-Sleep -Milliseconds 100; $c = [Z]::State()
        Start-Sleep -Milliseconds 1100; $d = [Z]::State()
        Stop-Menu; $e = [Z]::State()
        Log "-- $($names[$way])$error1"
        Log "   開いて0.15秒 $a"; Log "   開いて1.4秒  $b"; Log "   直後         $c"; Log "   さらに1.2秒  $d"; Log "   閉じたあと   $e"
    }
}
function Start-FullScreen {
    $p = Start-Process pwsh -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command', @"
Add-Type -AssemblyName System.Windows.Forms
`$form = [System.Windows.Forms.Form]::new(); `$form.FormBorderStyle = 'None'; `$form.StartPosition = 'Manual'; `$form.BackColor = 'DarkSlateGray'
`$form.Bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds; [void]`$form.ShowDialog()
"@
    Start-Sleep -Milliseconds 3500
    $p
}
function Start-App { $script:app = Start-Process $Exe -PassThru; foreach ($i in 1..100) { Start-Sleep -Milliseconds 100; if ([Z]::Find()) { break } }; Start-Sleep -Milliseconds 1500; [void][Z]::Find() }

$folder = Join-Path $env:APPDATA 'TaskWatch'
[void](New-Item -ItemType Directory -Force $folder); Set-Content (Join-Path $folder 'settings.ini') 'TimerDuration=300'
Get-Process WWAHost, msedge -ErrorAction Ignore | Stop-Process -Force
Stop-Menu

Log '=== A: 普通に起動 → 普段のスタートメニュー'
Start-App; Log "   起動後 $([Z]::State())"
Test-Cycle 0
Log '=== B: そのまま全画面 → スタートメニュー'
$form = Start-FullScreen; Log "   全画面 $([Z]::State())"
Test-Cycle 0, 1, 2, 3, 4, 5, 6, 7, 0
$form.Kill(); Start-Sleep -Milliseconds 1500; Log "   戻したあと $([Z]::State())"
$app.Kill(); Start-Sleep -Milliseconds 500

Log '=== C: 普通に起動 → スタートメニューを開かずに全画面 → スタートメニュー'
Start-App
$form = Start-FullScreen; Log "   全画面 $([Z]::State())"
Test-Cycle 0, 0
$form.Kill(); Start-Sleep -Milliseconds 1500
$app.Kill(); Start-Sleep -Milliseconds 500

Log '=== D: スタートメニューが開いている間に起動 → 閉じる → 普段のスタートメニュー → 全画面'
Start-Menu; Start-Sleep -Milliseconds 1000
$app = Start-Process $Exe -PassThru; Start-Sleep -Milliseconds 3000
Stop-Menu; Start-Sleep -Milliseconds 1200; [void][Z]::Find(); Log "   閉じたあと $([Z]::State())"
Test-Cycle 0
$form = Start-FullScreen; Log "   全画面 $([Z]::State())"
Test-Cycle 0, 2, 4, 5
$form.Kill(); Start-Sleep -Milliseconds 1500; Log "   戻したあと $([Z]::State())"
$app.Kill()
