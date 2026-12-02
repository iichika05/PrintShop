using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using PrintShop.Data;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

/// <summary>Stores small JSON documents in the AppSettings table.</summary>
internal static class JsonStore
{
    public static async Task<T> LoadAsync<T>(IDbContextFactory<AppDbContext> factory, string key) where T : class, new()
    {
        await using var db = await factory.CreateDbContextAsync();
        var row = await db.AppSettings.AsNoTracking().FirstOrDefaultAsync(x => x.Key == key);
        if (row is null) return new T();
        try { return JsonSerializer.Deserialize<T>(row.Value) ?? new T(); }
        catch (JsonException) { return new T(); }
    }

    public static async Task SaveAsync<T>(IDbContextFactory<AppDbContext> factory, string key, T value) where T : class
    {
        var json = JsonSerializer.Serialize(value);
        await using var db = await factory.CreateDbContextAsync();
        var row = await db.AppSettings.FirstOrDefaultAsync(x => x.Key == key);
        if (row is null) db.AppSettings.Add(new AppSetting { Key = key, Value = json });
        else row.Value = json;
        await db.SaveChangesAsync();
    }
}