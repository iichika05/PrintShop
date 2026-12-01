using Microsoft.EntityFrameworkCore;
using PrintShop.Data;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

public record AlertSummary(int LowStock, int OutOfStock, int UnpaidCount, decimal UnpaidAmount, decimal TodaySales, int TodayOrders)
{
    public int Total => LowStock + OutOfStock + UnpaidCount;
}

public sealed class AlertsService : IDisposable
{
    private static readonly TimeSpan Ttl = TimeSpan.FromSeconds(30);

    private readonly IDbContextFactory<AppDbContext> _factory;
    private readonly SettingsService _prefs;
    private readonly SemaphoreSlim _gate = new(1, 1);
    private AlertSummary? _cache;
    private DateTime _cachedAt;
    private int _version;

    public AlertsService(IDbContextFactory<AppDbContext> factory, SettingsService prefs)
    {
        _factory = factory;
        _prefs = prefs;
        AppDbContext.Saved += Invalidate;
    }

    private void Invalidate()
    {
        Interlocked.Increment(ref _version);
        _cache = null;
    }

    public void Dispose() => AppDbContext.Saved -= Invalidate;

    public async Task<AlertSummary> GetAsync(bool force = false)
    {
        if (!force && _cache is { } hit && DateTime.UtcNow - _cachedAt < Ttl) return hit;

        await _gate.WaitAsync();
        try
        {
            if (!force && _cache is { } again && DateTime.UtcNow - _cachedAt < Ttl) return again;

            var version = _version;
            await _prefs.EnsureLoadedAsync();
            var threshold = _prefs.Current.LowStockThreshold;

            await using var db = await _factory.CreateDbContextAsync();

            var stock = await db.Materials.AsNoTracking()
                .Select(m => new { m.InitialStock, m.UsedStock }).ToListAsync();
            var low = 0;
            var outCount = 0;
            foreach (var m in stock)
            {
                var remaining = m.InitialStock - m.UsedStock;
                if (remaining <= 0) outCount++;
                else if (remaining <= threshold) low++;
            }

            var unpaid = await db.Sales.AsNoTracking()
                .Where(s => s.Status == PaymentStatus.NotPaid).Select(s => s.Total).ToListAsync();

            var today = DateTime.Today;
            var tomorrow = today.AddDays(1);
            var todays = await db.Sales.AsNoTracking()
                .Where(s => s.Date >= today && s.Date < tomorrow).Select(s => s.Total).ToListAsync();

            var result = new AlertSummary(low, outCount, unpaid.Count, unpaid.Sum(), todays.Sum(), todays.Count);

            if (version == _version)   // nothing was saved while we were reading
            {
                _cache = result;
                _cachedAt = DateTime.UtcNow;
            }
            return result;
        }
        finally
        {
            _gate.Release();
        }
    }
}