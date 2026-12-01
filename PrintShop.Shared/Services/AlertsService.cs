using System.Globalization;
using Microsoft.EntityFrameworkCore;
using PrintShop.Data;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

public record AlertSummary(int LowStock, int OutOfStock, int UnpaidCount, decimal UnpaidAmount, decimal TodaySales, int TodayOrders)
{
    public int Total => LowStock + OutOfStock + UnpaidCount;
    public IReadOnlyList<string> OutNames { get; init; } = Array.Empty<string>();
    public IReadOnlyList<string> LowNames { get; init; } = Array.Empty<string>();
    public DateTime? OldestUnpaid { get; init; }
    public bool HasData { get; init; }
    public DateTime? LastBackupUtc { get; init; }
    public bool BackupDue => HasData && (LastBackupUtc is null || (DateTime.UtcNow - LastBackupUtc.Value).TotalDays >= 14);
}

public sealed class AlertsService(IDbContextFactory<AppDbContext> factory, SettingsService prefs)
{
    private static readonly TimeSpan Ttl = TimeSpan.FromSeconds(8);
    private AlertSummary? _cache;
    private DateTime _at;

    public async Task<AlertSummary> GetAsync(bool force = false)
    {
        if (!force && _cache is { } hit && DateTime.UtcNow - _at < Ttl) return hit;

        await prefs.EnsureLoadedAsync();
        var threshold = prefs.Current.LowStockThreshold;
        await using var db = await factory.CreateDbContextAsync();

        var stock = await db.Materials.AsNoTracking().Select(m => new { m.Name, m.InitialStock, m.UsedStock }).ToListAsync();
        var outNames = new List<string>();
        var lowNames = new List<string>();
        foreach (var m in stock.OrderBy(x => x.Name))
        {
            var remaining = m.InitialStock - m.UsedStock;
            if (remaining <= 0) outNames.Add(m.Name);
            else if (remaining <= threshold) lowNames.Add(m.Name);
        }

        var unpaid = await db.Sales.AsNoTracking().Where(s => s.Status == PaymentStatus.NotPaid)
            .Select(s => new { s.Total, s.Date }).ToListAsync();

        var today = DateTime.Today;
        var tomorrow = today.AddDays(1);
        var todays = await db.Sales.AsNoTracking().Where(s => s.Date >= today && s.Date < tomorrow).Select(s => s.Total).ToListAsync();

        var hasData = await db.Sales.AnyAsync() || await db.Expenses.AnyAsync();
        var backupRow = await db.AppSettings.AsNoTracking().FirstOrDefaultAsync(a => a.Key == "last-backup");
        DateTime? last = backupRow is not null && DateTime.TryParse(backupRow.Value, null, DateTimeStyles.RoundtripKind, out var parsed) ? parsed : null;

        var result = new AlertSummary(lowNames.Count, outNames.Count, unpaid.Count, unpaid.Sum(x => x.Total), todays.Sum(), todays.Count)
        {
            OutNames = outNames,
            LowNames = lowNames,
            OldestUnpaid = unpaid.Count == 0 ? null : unpaid.Min(x => x.Date),
            HasData = hasData,
            LastBackupUtc = last
        };

        _cache = result;
        _at = DateTime.UtcNow;
        return result;
    }
}