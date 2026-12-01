using System.Globalization;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using PrintShop.Data;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

public sealed record DbInfo(string ConnectionString, string FilePath);

public class DataService(IDbContextFactory<AppDbContext> factory, DbInfo info)
{
    private const string LastBackupKey = "last-backup";

    public (string Path, long Bytes) GetInfo() =>
        (info.FilePath, File.Exists(info.FilePath) ? new FileInfo(info.FilePath).Length : 0);

    private static string BackupFileName() => $"printshop-backup-{DateTime.Now:yyyyMMdd-HHmm}.db";

    /// <summary>A consistent snapshot of the live database (does not record a backup date).</summary>
    public async Task<byte[]> CreateBackupBytesAsync()
    {
        var temp = Path.Combine(Path.GetTempPath(), $"printshop-{Guid.NewGuid():N}.db");
        try
        {
            await using (var src = new SqliteConnection(info.ConnectionString))
            await using (var dst = new SqliteConnection($"Data Source={temp};Pooling=False"))
            {
                await src.OpenAsync();
                await dst.OpenAsync();
                src.BackupDatabase(dst);
            }
            return await File.ReadAllBytesAsync(temp);
        }
        finally { TryDelete(temp); }
    }

    /// <summary>Snapshot + records the backup date (kept for older callers).</summary>
    public async Task<byte[]> BackupAsync()
    {
        var bytes = await CreateBackupBytesAsync();
        await MarkBackupAsync();
        return bytes;
    }

    /// <summary>Lets the user pick a folder / file location. Returns false if they cancelled.</summary>
    public async Task<bool> BackupToDeviceAsync(IPlatformService platform)
    {
        var bytes = await CreateBackupBytesAsync();
        var ok = await platform.SaveToDeviceAsync(BackupFileName(), bytes, "application/octet-stream");
        if (ok) await MarkBackupAsync();
        return ok;
    }

    /// <summary>Opens the share sheet (Android) or downloads the file (browser).</summary>
    public async Task ShareBackupAsync(IPlatformService platform)
    {
        var bytes = await CreateBackupBytesAsync();
        await platform.SaveFileAsync(BackupFileName(), bytes, "application/octet-stream");
        await MarkBackupAsync();
    }

    public async Task<DateTime?> LastBackupAsync()
    {
        await using var db = await factory.CreateDbContextAsync();
        var row = await db.AppSettings.AsNoTracking().FirstOrDefaultAsync(a => a.Key == LastBackupKey);
        return row is not null && DateTime.TryParse(row.Value, null, DateTimeStyles.RoundtripKind, out var d) ? d : null;
    }

    private async Task MarkBackupAsync()
    {
        await using var db = await factory.CreateDbContextAsync();
        var now = DateTime.UtcNow.ToString("O");
        var row = await db.AppSettings.FirstOrDefaultAsync(a => a.Key == LastBackupKey);
        if (row is null) db.AppSettings.Add(new AppSetting { Key = LastBackupKey, Value = now });
        else row.Value = now;
        await db.SaveChangesAsync();
    }

    /// <summary>Replaces ALL data with an uploaded backup. Returns an error message, or null on success.</summary>
    public async Task<string?> RestoreAsync(Stream upload)
    {
        var temp = Path.Combine(Path.GetTempPath(), $"printshop-restore-{Guid.NewGuid():N}.db");
        try
        {
            await using (var fs = File.Create(temp))
                await upload.CopyToAsync(fs);

            await using (var check = new SqliteConnection($"Data Source={temp};Mode=ReadOnly;Pooling=False"))
            {
                await check.OpenAsync();
                await using var cmd = check.CreateCommand();
                cmd.CommandText = "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name IN ('Sales','Expenses','Materials','LookupItems')";
                var found = Convert.ToInt32(await cmd.ExecuteScalarAsync());
                if (found < 4) return "That file doesn't look like a PrintShop backup.";
            }

            await using (var src = new SqliteConnection($"Data Source={temp};Mode=ReadOnly;Pooling=False"))
            await using (var dst = new SqliteConnection(info.ConnectionString))
            {
                await src.OpenAsync();
                await dst.OpenAsync();
                src.BackupDatabase(dst);
            }

            await using var db = await factory.CreateDbContextAsync();
            await db.Database.MigrateAsync();
            return null;
        }
        catch (Exception ex)
        {
            return "Restore failed: " + ex.Message;
        }
        finally { TryDelete(temp); }
    }

    /// <summary>Removes sales, expenses, materials and costings (keeps price list, lists and settings).</summary>
    public async Task ClearBusinessDataAsync()
    {
        await using var db = await factory.CreateDbContextAsync();
        await db.CostingMaterialLines.ExecuteDeleteAsync();
        await db.CostingOperationLines.ExecuteDeleteAsync();
        await db.CostingSheets.ExecuteDeleteAsync();
        await db.Sales.ExecuteDeleteAsync();
        await db.Expenses.ExecuteDeleteAsync();
        await db.Materials.ExecuteDeleteAsync();

        if (!await db.AppSettings.AnyAsync(a => a.Key == "demo-off"))
        {
            db.AppSettings.Add(new AppSetting { Key = "demo-off", Value = "1" });
            await db.SaveChangesAsync();
        }
    }

    private static void TryDelete(string path)
    {
        try { if (File.Exists(path)) File.Delete(path); } catch (IOException) { }
    }
}