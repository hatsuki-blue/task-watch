# 一時的: 全画面のアプリが出入りするときの、タスクバーの状態とイベントを記録する
param([Parameter(Mandatory)] [string] $Exe)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class Probe
{
    delegate void WinEventProc(IntPtr hook, uint ev, IntPtr hwnd, int obj, int child, uint thread, uint time);
    delegate bool EnumProc(IntPtr h, IntPtr p);
    [StructLayout(LayoutKind.Sequential)] struct MSG { public IntPtr h; public uint m; public IntPtr w, l; public uint t; public int x, y; }
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; public override string ToString() { return "(" + L + "," + T + ")-(" + R + "," + B + ")"; } }
    [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, WinEventProc cb, uint pid, uint tid, uint flags);
    [DllImport("user32.dll")] static extern int GetMessage(out MSG m, IntPtr h, uint a, uint b);
    [DllImport("user32.dll")] static extern IntPtr DispatchMessage(ref MSG m);
    [DllImport("user32.dll")] static extern IntPtr SetTimer(IntPtr h, IntPtr id, uint ms, IntPtr proc);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string c, string n);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern IntPtr GetDesktopWindow();
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr c);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder t, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder t, int n);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int n);
    [DllImport("shell32.dll")] static extern int SHQueryUserNotificationState(out int s);
    [DllImport("user32.dll")] static extern bool GetWindowBand(IntPtr h, out int band);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr p, IntPtr a, string c, string n);
    static int Band(IntPtr h) { int b; return h != IntPtr.Zero && GetWindowBand(h, out b) ? b : -1; }
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, int d, IntPtr e);

    static readonly WinEventProc callback = OnEvent;
    static readonly Stopwatch watch = Stopwatch.StartNew();
    static readonly List<string> log = new List<string>();
    static IntPtr taskbar, widget, form, desktop;
    static string last = "";

    public static void Note(string s) { lock (log) if (log.Count < 1500) log.Add(watch.ElapsedMilliseconds.ToString().PadLeft(6) + " " + s); }
    public static string[] Take() { lock (log) { var a = log.ToArray(); log.Clear(); return a; } }
    static string Cls(IntPtr h) { var t = new StringBuilder(200); GetClassName(h, t, 200); return t.ToString(); }
    static string Text(IntPtr h) { var t = new StringBuilder(200); GetWindowText(h, t, 200); return t.ToString(); }

    public static void Start()
    {
        SetProcessDpiAwarenessContext((IntPtr)(-4));
        taskbar = FindWindow("Shell_TrayWnd", null);
        desktop = GetDesktopWindow();
        var thread = new Thread(() =>
        {
            SetWinEventHook(1, 0x7FFFFFFF, IntPtr.Zero, callback, 0, 0, 0);
            SetTimer(IntPtr.Zero, IntPtr.Zero, 10, IntPtr.Zero);
            MSG m;
            while (GetMessage(out m, IntPtr.Zero, 0, 0) > 0) { if (m.m == 0x113) Poll(); DispatchMessage(ref m); }
        });
        thread.IsBackground = true;
        thread.Start();
    }

    static void Poll()
    {
        var order = new StringBuilder();
        form = IntPtr.Zero;
        widget = FindWindowEx(IntPtr.Zero, IntPtr.Zero, null, "Task Watch ウィジェット");
        int n = 0;
        EnumWindows((h, p) =>
        {
            n++;
            if (h == taskbar) { order.Append(" T#" + n); return true; }
            string t = Text(h);
            if (h == widget) order.Append(" W#" + n);
            else if (t == "probe-form" || (Cls(h) == "Chrome_WidgetWin_1" && IsWindowVisible(h))) { form = h; order.Append(" F#" + n); }
            return true;
        }, IntPtr.Zero);
        int cloaked, quns; DwmGetWindowAttribute(taskbar, 14, out cloaked, 4); SHQueryUserNotificationState(out quns);
        RECT tr, fr = new RECT(); GetWindowRect(taskbar, out tr); if (form != IntPtr.Zero) GetWindowRect(form, out fr);
        int te = GetWindowLong(taskbar, -20), we = widget == IntPtr.Zero ? 0 : GetWindowLong(widget, -20);
        string relation = "";
        foreach (var part in order.ToString().Split(' ')) if (part.Length > 0) relation += part.Substring(0, 1);
        // GW_HWNDPREV でたどった順（階層をまたいで並ぶか）も調べる
        string walk = "?"; int limit = 2000;
        for (var h = taskbar; h != IntPtr.Zero && limit-- > 0; h = GetWindow(h, 3)) if (h == widget) { walk = "W>T"; break; }
        if (walk == "?") for (var h = widget; h != IntPtr.Zero && limit-- > 0; h = GetWindow(h, 3)) if (h == taskbar) { walk = "T>W"; break; }
        string s = "band T=" + Band(taskbar) + " W=" + Band(widget) + " walk=" + walk + " T:topmost=" + ((te & 8) != 0) + ",visible=" + IsWindowVisible(taskbar) + ",cloaked=" + cloaked + "," + tr
            + " W:topmost=" + ((we & 8) != 0) + ",visible=" + IsWindowVisible(widget) + " F:" + fr + " order=" + relation + " quns=" + quns;
        if (s != last) { last = s; Note("STATE " + s); }
    }

    static void OnEvent(IntPtr hook, uint ev, IntPtr hwnd, int obj, int child, uint thread, uint time)
    {
        if (ev == 3) { Note("  FOREGROUND " + Cls(hwnd) + " \"" + Text(hwnd) + "\""); return; }
        string who = hwnd == taskbar ? "T" : hwnd == form ? "F" : hwnd == desktop ? "desktop" : null;
        if (who == null || obj == -9 || obj == -8) return;
        Note("  event " + ev.ToString("X4") + " " + who + " obj=" + obj + " child=" + child + " tid=" + thread);
    }
}
'@
function Show([string] $title) { Write-Host "@@PROBE == $title"; [Probe]::Take() | ForEach-Object { Write-Host "@@PROBE $_" } }

$form = @'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -Name D -Namespace X -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr c);'
[void][X.D]::SetProcessDpiAwarenessContext([IntPtr]-4)
$form = [System.Windows.Forms.Form]::new()
$form.Text = 'probe-form'
$form.StartPosition = 'Manual'
$form.BackColor = 'DarkSlateGray'
$normal = [System.Drawing.Rectangle]::new(200, 100, 700, 400)
$full = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
if ($env:PROBE_START -eq 'full') { $form.FormBorderStyle = 'None'; $form.Bounds = $full } else { $form.Bounds = $normal }
$script:step = 0
$timer = [System.Windows.Forms.Timer]::new()
$timer.Interval = 3000
$timer.add_Tick({
  $script:step++
  if ($env:PROBE_START -eq 'full') { return }
  switch ($script:step) {
    1 { $form.FormBorderStyle = 'None'; $form.Bounds = $full }
    2 { $form.FormBorderStyle = 'Sizable'; $form.Bounds = $normal }
    3 { $form.Close() }
  }
})
$timer.Start()
[void]$form.ShowDialog()
'@

[System.Windows.Forms.SendKeys]::SendWait('{ESC}')
Get-Process TaskWatch, notepad -ErrorAction Ignore | Stop-Process -Force
function Shot([string] $name) {
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $image = [System.Drawing.Bitmap]::new($bounds.Width, $bounds.Height)
    $graphics = [System.Drawing.Graphics]::FromImage($image)
    $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
    $image.Save((Join-Path (Resolve-Path ui-test-results).Path "$name.png"))
}
[Probe]::Start()
$app = Start-Process $Exe -PassThru
Start-Sleep -Seconds 4
[System.Windows.Forms.SendKeys]::SendWait('{ESC}')
Start-Sleep -Milliseconds 1500
Show '通常'

[Probe]::Note('Ctrl+Esc'); [System.Windows.Forms.SendKeys]::SendWait('^{ESC}')
Start-Sleep -Milliseconds 500; Shot '90-start-0.5s'
Start-Sleep -Milliseconds 2000; Shot '91-start-2.5s'
[Probe]::Note('Esc'); [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
Start-Sleep -Milliseconds 1500; Shot '92-start-closed'
Show 'スタートメニューを開いて閉じる'

$app.Kill()
Start-Sleep -Milliseconds 500
[Probe]::Note('Ctrl+Esc'); [System.Windows.Forms.SendKeys]::SendWait('^{ESC}')
Start-Sleep -Milliseconds 1000
$app = Start-Process $Exe -PassThru
Start-Sleep -Milliseconds 3500; Shot '93-launched-with-start'
[Probe]::Note('Esc'); [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
Start-Sleep -Milliseconds 1500; Shot '94-launched-start-closed'
Show 'スタートメニューが開いているときに起動する'

$env:PROBE_START = 'normal'
$p = Start-Process pwsh -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command', $form
Start-Sleep -Milliseconds 2500
[void][Probe]::SetCursorPos(500, 400); [Probe]::mouse_event(2, 0, 0, 0, [IntPtr]::Zero); [Probe]::mouse_event(4, 0, 0, 0, [IntPtr]::Zero)
[void]$p.WaitForExit(14000)
Start-Sleep -Milliseconds 1500
Show '同じウィンドウが全画面になって戻る'

$env:PROBE_START = 'full'
$p = Start-Process pwsh -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command', $form
Start-Sleep -Milliseconds 5000
[Probe]::Note('Ctrl+Esc'); [System.Windows.Forms.SendKeys]::SendWait('^{ESC}')
Start-Sleep -Milliseconds 2500; Shot '95-fullscreen-start'
[Probe]::Note('Esc'); [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
Start-Sleep -Milliseconds 2000
[Probe]::Note('終了'); $p.Kill()
Start-Sleep -Milliseconds 2000
Show '最初から全画面のウィンドウと、その上でのスタートメニュー'

$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
if (Test-Path $edge) {
    Start-Process $edge -ArgumentList '--no-first-run', '--new-window', 'about:blank'
    Start-Sleep -Seconds 6
    [Probe]::Note('F11'); [System.Windows.Forms.SendKeys]::SendWait('{F11}')
    Start-Sleep -Milliseconds 3000
    [Probe]::Note('F11'); [System.Windows.Forms.SendKeys]::SendWait('{F11}')
    Start-Sleep -Milliseconds 3000
    Show 'Edge の F11'
    Get-Process msedge -ErrorAction Ignore | Stop-Process -Force
}
$app.Kill()
