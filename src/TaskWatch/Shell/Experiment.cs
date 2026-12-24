// 一時的: 開いたままのパネルの閉じ方を比べる
using System;
namespace TaskWatch.Shell;
internal static class Experiment
{
    public static readonly int Mode = int.TryParse(Environment.GetEnvironmentVariable("TW_MODE"), out int mode) ? mode : 0;
}
