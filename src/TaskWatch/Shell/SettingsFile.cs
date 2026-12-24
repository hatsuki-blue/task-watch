using System;
using System.IO;
using TaskWatch.Core;

namespace TaskWatch.Shell;

/// <summary>設定ファイルの読み書き（%APPDATA%\TaskWatch\settings.ini）。</summary>
internal static class SettingsFile
{
    public static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "TaskWatch");

    private static readonly string FilePath = Path.Combine(Folder, "settings.ini");

    /// <summary>設定を読む。まだ保存されたことがなければ null を返す。</summary>
    public static AppSettings? Load()
    {
        try
        {
            return File.Exists(FilePath) ? AppSettings.Parse(File.ReadAllText(FilePath)) : null;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    public static void Save(AppSettings settings)
    {
        try
        {
            Directory.CreateDirectory(Folder);
            File.WriteAllText(FilePath, settings.ToString());
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            // 保存できなくても計測は続けられるので、そのまま動かし続ける
        }
    }
}
