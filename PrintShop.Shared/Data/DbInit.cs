using Microsoft.EntityFrameworkCore;

namespace PrintShop.Data;

public static class DbInit
{
    /// <summary>Creates/updates the database, then seeds lookups and the price list (and demo data if asked).</summary>
    public static async Task RunAsync(IDbContextFactory<AppDbContext> factory, bool demo)
    {
        await using var db = await factory.CreateDbContextAsync();
        await db.Database.MigrateAsync();   // this is also how app updates upgrade the schema without losing data

        demo = demo && !await db.AppSettings.AnyAsync(a => a.Key == "demo-off");

        await DbSeeder.SeedAsync(db, demo);
        await PriceListSeed.SeedAsync(db);
        if (demo) await CostingSeed.SeedAsync(db);
    }
}