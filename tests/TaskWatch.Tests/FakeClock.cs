using System;
using TaskWatch.Core;

namespace TaskWatch.Tests;

/// <summary>テストから自由に進められる時計。</summary>
internal sealed class FakeClock : IClock
{
    public TimeSpan Now { get; private set; } = TimeSpan.FromHours(1);

    public void Advance(double seconds) => Now += TimeSpan.FromSeconds(seconds);
}
