using System;
using System.IO;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using TaskWatch.Shell;

namespace TaskWatch;

public partial class App : Application
{
    private SingleInstance? _instance;
    private AppController? _controller;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        AppDomain.CurrentDomain.UnhandledException += (_, args) => WriteErrorLog(args.ExceptionObject);

        _instance = new SingleInstance();
        if (!_instance.IsFirst)
        {
            _instance.NotifyFirst();
            Shutdown();
            return;
        }

        // 小さな画面を少しずつ書き換えるだけなので、GPU を使わないほうがメモリも電力も節約できる
        RenderOptions.ProcessRenderMode = RenderMode.SoftwareOnly;

        _controller = new AppController();
        _controller.Start();
        _instance.OnNotified(() => Dispatcher.BeginInvoke(new Action(_controller.OpenPanel)));
    }

    protected override void OnExit(ExitEventArgs e)
    {
        _controller?.Dispose();
        _instance?.Dispose();
        base.OnExit(e);
    }

    private static void WriteErrorLog(object exception)
    {
        try
        {
            Directory.CreateDirectory(SettingsFile.Folder);
            File.AppendAllText(
                Path.Combine(SettingsFile.Folder, "error.log"),
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {exception}{Environment.NewLine}");
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            // 記録できない場合は、このまま Windows のエラー処理に任せる
        }
    }
}
