using Microsoft.EntityFrameworkCore;
using PrintShop.Data;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

public record AlertSummary(int LowStock, int OutOfStock, int UnpaidCount, decimal UnpaidAmount, decimal TodaySales, int TodayOrders)
{
    public int Total => LowStock + OutOfStock + UnpaidCount;
}

public class AlertsService(IDbContextFactory<AppDbContext> factory, SettingsService prefs)
{
    public async Task<AlertSummary> GetAsync()
    {
        await prefs.EnsureLoadedAsync();
        await using var db = await factory.CreateDbContextAsync();

        var threshold = prefs.Current.LowStockThreshold;
        var materials = await db.Materials.AsNoTracking().ToListAsync();
        var low = materials.Count(m => m.GetLevel(threshold) == StockLevel.Low);
        var outCount = materials.Count(m => m.GetLevel(threshold) == StockLevel.Out);

        var unpaid = await db.Sales.AsNoTracking()
            .Where(s => s.Status == PaymentStatus.NotPaid).Select(s => s.Total).ToListAsync();

        var today = DateTime.Today;
        var tomorrow = today.AddDays(1);
        var todays = await db.Sales.AsNoTracking()
            .Where(s => s.Date >= today && s.Date < tomorrow).Select(s => s.Total).ToListAsync();

        return new AlertSummary(low, outCount, unpaid.Count, unpaid.Sum(), todays.Sum(), todays.Count);
    }
}