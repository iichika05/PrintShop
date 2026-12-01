using System.Globalization;
using Microsoft.EntityFrameworkCore;
using MiniExcelLibs;
using PrintShop.Data;

namespace PrintShop.Services;

public static class ImportTools
{
    /// <summary>A ready-to-fill Excel file with the exact sheet and column names the importer understands.</summary>
    public static byte[] BuildTemplate()
    {
        var materials = new List<Dictionary<string, object>>
        {
            new()
            {
                ["MATERIAL'S NAME"] = "A4 BOND PAPER 70GSM", ["CATEGORY"] = "BOND PAPER", ["TYPE"] = "PLAIN", ["SIZE"] = "A4",
                ["QTY"] = 500, ["PRICE"] = 163, ["BRAND"] = "HARD COPY", ["INITIAL STOCK"] = 500, ["USED STOCK"] = 0,
                ["WYP"] = "STORE", ["SUPPLIER LINK"] = ""
            }
        };
        var sales = new List<Dictionary<string, object>>
        {
            new()
            {
                ["NAME"] = "JUAN DELA CRUZ", ["ORDER"] = "DOCUMENT PRINT", ["QTY"] = 1, ["PRICE"] = 30, ["NP/P"] = "PAID",
                ["MOP"] = "CASH", ["DATE"] = DateTime.Today, ["SELLER"] = "RML", ["PRODUCT TYPE"] = "PHYSICAL PRODUCT", ["REMARK"] = ""
            }
        };
        var expenses = new List<Dictionary<string, object>>
        {
            new()
            {
                ["EXPENSE NAME"] = "PADDING GLUE", ["EXPENSE TYPE"] = "Supplies", ["QTY"] = 1, ["COST"] = 90, ["DATE"] = DateTime.Today,
                ["MOP"] = "CASH", ["PURCHASED BY"] = "RML", ["SUPPLIER"] = "SHOPEE", ["REMARK"] = ""
            }
        };

        using var ms = new MemoryStream();
        ms.SaveAs(new Dictionary<string, object>
        {
            ["LIST OF MATERIALS"] = materials,
            ["SALES"] = sales,
            ["EXPENSES"] = expenses
        });
        return ms.ToArray();
    }

    /// <summary>How many parsed rows are NEW (not already in the database).</summary>
    public static async Task<(int Materials, int Sales, int Expenses)> CountNewAsync(IDbContextFactory<AppDbContext> factory, ImportPreview p)
    {
        await using var db = await factory.CreateDbContextAsync();

        var names = (await db.Materials.AsNoTracking().Select(x => x.Name).ToListAsync())
            .Select(n => n.Trim().ToUpperInvariant()).ToHashSet();
        var nm = p.Materials.Count(x => names.Add(x.Name.Trim().ToUpperInvariant()));

        var salesRows = await db.Sales.AsNoTracking()
            .Select(x => new { x.Date, x.CustomerName, x.OrderName, x.Quantity, x.UnitPrice }).ToListAsync();
        var saleKeys = salesRows.Select(x => Key(x.Date, x.CustomerName, x.OrderName, x.Quantity, x.UnitPrice)).ToHashSet();
        var ns = p.Sales.Count(x => saleKeys.Add(Key(x.Date, x.CustomerName, x.OrderName, x.Quantity, x.UnitPrice)));

        var expRows = await db.Expenses.AsNoTracking()
            .Select(x => new { x.Date, x.Name, x.Quantity, x.UnitCost }).ToListAsync();
        var expKeys = expRows.Select(x => Key(x.Date, x.Name, "", x.Quantity, x.UnitCost)).ToHashSet();
        var ne = p.Expenses.Count(x => expKeys.Add(Key(x.Date, x.Name, "", x.Quantity, x.UnitCost)));

        return (nm, ns, ne);
    }

    private static string Key(DateTime d, string a, string b, int qty, decimal price) =>
        string.Join("|", d.ToString("yyyyMMdd", CultureInfo.InvariantCulture), a.Trim().ToUpperInvariant(),
            b.Trim().ToUpperInvariant(), qty, price.ToString("0.##", CultureInfo.InvariantCulture));
}