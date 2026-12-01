 using Microsoft.EntityFrameworkCore;
using PrintShop.Data;

namespace PrintShop.Services;

public class LookupService(IDbContextFactory<AppDbContext> factory)
{
    public async Task<List<string>> ValuesAsync(string group)
    {
        await using var db = await factory.CreateDbContextAsync();
        return await db.LookupItems.AsNoTracking()
            .Where(x => x.GroupName == group && x.IsActive)
            .OrderBy(x => x.SortOrder).ThenBy(x => x.Value)
            .Select(x => x.Value)
            .ToListAsync();
    }
}