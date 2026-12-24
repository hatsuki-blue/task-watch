# 一時的: README に載せる画像を撮る
param([Parameter(Mandatory)] [string] $Exe, [string] $Output = 'ui-test-results')
$ErrorActionPreference = 'Stop'
$Output = (Resolve-Path $Output).Path
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class U {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr c);
    [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint a, uint p, IntPtr v, uint f);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, int d, IntPtr e);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, string l, uint f, uint t, out IntPtr r);
    public static RECT Rect(IntPtr h) { RECT r; GetWindowRect(h, out r); return r; }
}
'@
[void][U]::SetProcessDpiAwarenessContext([IntPtr]-4)
function Widget { [U]::FindWindow([NullString]::Value, 'Task Watch ウィジェット') }
function Press([string] $name) {
    $root = [System.Windows.Automation.AutomationElement]::FromHandle((Widget))
    $condition = [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::NameProperty, $name)
    $button = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
    $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
}
function Click([int] $x, [int] $y) {
    [void][U]::SetCursorPos($x, $y); Start-Sleep -Milliseconds 150
    [U]::mouse_event(2, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 50; [U]::mouse_event(4, 0, 0, 0, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 100; [void][U]::SetCursorPos(300, 300)
}
function Shot([string] $name) {
    $p = [U]::Rect([U]::FindWindow([NullString]::Value, 'Task Watch')); $t = [U]::Rect([U]::FindWindow('Shell_TrayWnd', [NullString]::Value))
    $left = $p.L - 48; $width = $t.R - $left; $top = $p.T - 30
    $image = [System.Drawing.Bitmap]::new($width, $t.B - $top)
    [System.Drawing.Graphics]::FromImage($image).CopyFromScreen($left, $top, 0, 0, $image.Size)
    $image.Save((Join-Path $Output "$name.png"))
}
function Set-Theme([int] $light) {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    Set-ItemProperty $key SystemUsesLightTheme $light -Type DWord
    Set-ItemProperty $key AppsUseLightTheme $light -Type DWord
    $r = [IntPtr]::Zero
    [void][U]::SendMessageTimeout([IntPtr]0xFFFF, 0x1A, [IntPtr]::Zero, 'ImmersiveColorSet', 2, 1000, [ref] $r)
    Start-Sleep -Seconds 2
}
# 配色を変えただけでは、タスクバーの背景が描き替わらないことがある
function Restart-Explorer {
    Get-Process explorer -ErrorAction Ignore | Stop-Process -Force
    foreach ($i in 1..30) {
        Start-Sleep -Seconds 1
        if ($i -gt 4 -and [U]::FindWindow('Shell_TrayWnd', [NullString]::Value) -ne [IntPtr]::Zero) { break }
        if ($i -eq 12) { Start-Process explorer.exe }
    }
    Start-Sleep -Seconds 5
}
function Backdrop([string] $color) {
    Start-Process pwsh -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command', @"
Add-Type -AssemblyName System.Windows.Forms
`$form = [System.Windows.Forms.Form]::new(); `$form.FormBorderStyle = 'None'; `$form.StartPosition = 'Manual'; `$form.ShowInTaskbar = `$false
`$form.BackColor = '$color'; `$form.Bounds = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea; [void]`$form.ShowDialog()
"@
}

Get-Process TaskWatch, notepad, msedge -ErrorAction Ignore | Stop-Process -Force
[void][U]::SystemParametersInfo(0x9F, 2, [IntPtr]::Zero, 1)
Set-Theme 1; Restart-Explorer
$folder = Join-Path $env:APPDATA 'TaskWatch'
[void](New-Item -ItemType Directory -Force $folder)
Set-Content (Join-Path $folder 'settings.ini') "TimerDuration=180`r`n"
$app = Start-Process $Exe -PassThru
Start-Sleep -Seconds 4
$back = Backdrop '#D5E3F3'
Start-Sleep -Seconds 4
Press 'タイマー: 開始'; Press 'ストップウォッチ: 開始'
foreach ($wait in 11200, 9700, 12300) { Start-Sleep -Milliseconds $wait; Press 'ストップウォッチ: ラップ' }
Start-Sleep -Milliseconds 8000
$w = [U]::Rect((Widget)); $quarter = [int](($w.B - $w.T) / 4)
Click ($w.L + 40) ($w.T + $quarter); Start-Sleep -Milliseconds 700; Shot 'readme-light-timer'
Click ($w.L + 40) ($w.B - $quarter); Start-Sleep -Milliseconds 700; Shot 'readme-light-stopwatch'
[System.Windows.Forms.SendKeys]::SendWait('{ESC}')
$back.Kill(); Set-Theme 0; Restart-Explorer; $back = Backdrop '#22384F'
Start-Sleep -Seconds 4
$w = [U]::Rect((Widget))
Click ($w.L + 40) ($w.T + $quarter); Start-Sleep -Milliseconds 700; Shot 'readme-dark-timer'
Click ($w.L + 40) ($w.B - $quarter); Start-Sleep -Milliseconds 700; Shot 'readme-dark-stopwatch'
$back.Kill(); $app.Kill()
