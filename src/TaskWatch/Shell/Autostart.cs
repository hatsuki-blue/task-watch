using System;
using System.Diagnostics;
using Microsoft.Win32;

namespace TaskWatch.Shell;

/// <summary>Windows へのサインイン時に自動で起動するかどうか。</summary>
internal static class Autostart
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string ValueName = "TaskWatch";

    public static bool IsEnabled
    {
        get
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunKey);
            return key?.GetValue(ValueName) != null;
        }
        set
        {
            using var key = Registry.CurrentUser.CreateSubKey(RunKey);
            if (value) key.SetValue(ValueName, Command);
            else key.DeleteValue(ValueName, throwOnMissingValue: false);
        }
    }

    /// <summary>exe の置き場所が変わっていたら、登録されている場所も直す。</summary>
    public static void UpdatePath()
    {
        if (IsEnabled) IsEnabled = true;
    }

    private static string Command
    {
        get
        {
            using var process = Process.GetCurrentProcess();
            return $"\"{process.MainModule!.FileName}\"";
        }
    }
}
