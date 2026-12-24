using System;
using System.IO;
using System.Media;

namespace TaskWatch.Shell;

/// <summary>時間切れを知らせる音。Windows に付属するアラーム音を、止めるまで繰り返す。</summary>
internal sealed class AlarmSound : IDisposable
{
    private SoundPlayer? _player;

    public void Start()
    {
        Stop();
        var path = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Media", "Alarm01.wav");
        try
        {
            _player = new SoundPlayer(path);
            _player.PlayLooping();
        }
        catch (Exception e) when (e is IOException or InvalidOperationException or UnauthorizedAccessException)
        {
            // 音源がない環境では標準の通知音で代用する
            Stop();
            SystemSounds.Exclamation.Play();
        }
    }

    public void Stop()
    {
        _player?.Stop();
        _player?.Dispose();
        _player = null;
    }

    public void Dispose() => Stop();
}
