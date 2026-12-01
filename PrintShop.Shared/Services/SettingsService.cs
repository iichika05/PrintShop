using System.Globalization;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using PrintShop.Data;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

public class AppPreferences
{
    public string BusinessName { get; set; } = "PrintShop";
    public string Currency { get; set; } = "₱";
    public int LowStockThreshold { get; set; } = 5;
    public string Primary { get; set; } = "#0F766E";
    public string Secondary { get; set; } = "#F59E0B";
    public bool DarkMode { get; set; }
    public bool Compact { get; set; } = true;
    public int Radius { get; set; } = 12;
    public decimal DailyGoal { get; set; } = 500;
    public string FontKey { get; set; } = "inter";
    public int FontScale { get; set; } = 100;
}

public class SettingsService(IDbContextFactory<AppDbContext> factory)
{
    private const string Key = "preferences";
    private bool _loaded;

    public AppPreferences Current { get; private set; } = new();
    public event Action? Changed;

    public async Task EnsureLoadedAsync()
    {
        if (_loaded) return;

        await using var db = await factory.CreateDbContextAsync();
        var row = await db.AppSettings.AsNoTracking().FirstOrDefaultAsync(x => x.Key == Key);
        if (row is not null)
        {
            try { Current = JsonSerializer.Deserialize<AppPreferences>(row.Value) ?? new(); }
            catch (JsonException) { Current = new(); }
        }
        _loaded = true;
    }

    public async Task UpdateAsync(Action<AppPreferences> change)
    {
        await EnsureLoadedAsync();

        var next = JsonSerializer.Deserialize<AppPreferences>(JsonSerializer.Serialize(Current)) ?? new();
        change(next);
        var json = JsonSerializer.Serialize(next);

        await using var db = await factory.CreateDbContextAsync();
        var row = await db.AppSettings.FirstOrDefaultAsync(x => x.Key == Key);
        if (row is null) db.AppSettings.Add(new AppSetting { Key = Key, Value = json });
        else row.Value = json;
        await db.SaveChangesAsync();

        Current = next;
        Changed?.Invoke();
    }

    public string Money(decimal value) =>
    (value < 0 ? "-" : "") + Current.Currency + Math.Abs(value).ToString("N2", CultureInfo.InvariantCulture);
}