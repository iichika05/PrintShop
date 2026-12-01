using Microsoft.EntityFrameworkCore;
using PrintShop.Data.Entities;

namespace PrintShop.Data;

public static class CostingSeed
{
    public static async Task SeedAsync(AppDbContext db)
    {
        if (await db.CostingSheets.AnyAsync()) return;

        var paper = await db.Materials.FirstOrDefaultAsync(m => m.Name == "HARD COPY LEGAL 70GSM");
        var glue = await db.Materials.FirstOrDefaultAsync(m => m.Name == "VIRGO PADDING GLUE");

        var sheet = new CostingSheet
        {
            ProductName = "NOTEPADS 3X3",
            Size = "LEGAL",
            LaborRatePerHour = 90,
            LaborHours = 0,
            LaborMinutes = 20,
            ProfitPercent = 50,
            BulkDiscount = 10
        };

        if (paper is not null) sheet.Materials.Add(new CostingMaterialLine { MaterialId = paper.Id, Quantity = 25 });
        if (glue is not null) sheet.Materials.Add(new CostingMaterialLine { MaterialId = glue.Id, Quantity = 4 });

        var ops = new (string Item, decimal Amount)[]
        {
            ("Electricity", 2), ("Internet", 1), ("Ink Consumption", 5), ("Printer Maintenance", 5),
            ("Cutter", 2), ("Editing Labor", 10), ("Other Tools", 5)
        };
        foreach (var (item, amount) in ops)
            sheet.Operations.Add(new CostingOperationLine { Item = item, Amount = amount });

        db.CostingSheets.Add(sheet);
        await db.SaveChangesAsync();
    }
}