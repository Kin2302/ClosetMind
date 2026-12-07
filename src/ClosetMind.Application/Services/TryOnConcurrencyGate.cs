using ClosetMind.Application.Exceptions;
using ClosetMind.Application.Options;
using Microsoft.Extensions.Options;

namespace ClosetMind.Application.Services;

/// <summary>
/// Caps simultaneous Try-On executions to prevent 512 MiB container OOM under burst load.
/// </summary>
public sealed class TryOnConcurrencyGate(
    IOptions<RateLimitOptions> options,
    SystemTelemetryTracker telemetry)
{
    private readonly SemaphoreSlim _semaphore = new(
        Math.Clamp(options.Value.TryOnMaxConcurrent, 1, 20),
        Math.Clamp(options.Value.TryOnMaxConcurrent, 1, 20));

    public IDisposable TryEnter()
    {
        if (!_semaphore.Wait(0))
        {
            telemetry.RecordRateLimitRejected();
            throw new AiProviderException(
                429,
                "Hệ thống thử đồ đang bận xử lý yêu cầu khác. Vui lòng thử lại sau ít giây.");
        }
        return new Lease(_semaphore);
    }

    private sealed class Lease(SemaphoreSlim semaphore) : IDisposable
    {
        private int _released;
        public void Dispose()
        {
            if (Interlocked.Exchange(ref _released, 1) == 0)
                semaphore.Release();
        }
    }
}
