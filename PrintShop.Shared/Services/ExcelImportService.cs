using System.Globalization;
using System.Text.RegularExpressions;
using Microsoft.EntityFrameworkCore;
using MiniExcelLibs;
using PrintShop.Data;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

public sealed record ImportPreview(List<Material> Materials, List<Sale> Sales, List<Expense> Expenses, List<string> Notes)
{
    public int Total => Materials.Count + Sales.Count + Expenses.Count;
}

public sealed record ImportResult(int Materials, int Sales, int Expenses, int Skipped);

public class ExcelImportService(IDbContextFactory<AppDbContext> factory)
{
    private sealed class SheetData
    {
        public List<IDictionary<string, object?>> Rows { get; init; } = new();
        public Dictionary<string, string> Cols { get; init; } = new();   // normalized header -> column letter
        public int FirstDataRow { get; init; }
    }

    // ---------------------------------------------------------------- parse
    public async Task<ImportPreview> ParseAsync(byte[] data)
    {
        var notes = new List<string>();
        var materials = new List<Material>();
        var sales = new List<Sale>();
        var expenses = new List<Expense>();

        var m = await LoadAsync(data, "LIST OF MATERIALS", ["MATERIAL'S NAME", "QTY", "PRICE"], notes);
        if (m is not null)
        {
            foreach (var row in m.Rows.Skip(m.FirstDataRow))
            {
                var name = Str(Cell(row, m.Cols, "MATERIAL'S NAME"));
                if (name is null) continue;
                var qty = Dec(Cell(row, m.Cols, "QTY"));
                materials.Add(new Material
                {
                    Name = name,
                    Category = Str(Cell(row, m.Cols, "CATEGORY")),
                    Type = Str(Cell(row, m.Cols, "TYPE")),
                    Size = Str(Cell(row, m.Cols, "SIZE")),
                    Brand = Str(Cell(row, m.Cols, "BRAND")),
                    PackQty = qty > 0 ? qty : 1,
                    PackPrice = Dec(Cell(row, m.Cols, "PRICE")),
                    InitialStock = Dec(Cell(row, m.Cols, "INITIAL STOCK")),
                    UsedStock = Dec(Cell(row, m.Cols, "USED STOCK")),
                    WhereBought = Str(Cell(row, m.Cols, "WYP")),
                    SupplierLink = Str(Cell(row, m.Cols, "SUPPLIER LINK"))
                });
            }
        }

        var s = await LoadAsync(data, "SALES", ["NAME", "ORDER", "DATE"], notes);
        if (s is not null)
        {
            var skipped = 0;
            foreach (var row in s.Rows.Skip(s.FirstDataRow))
            {
                var customer = Str(Cell(row, s.Cols, "NAME"));
                var order = Str(Cell(row, s.Cols, "ORDER"));
                if (customer is null && order is null) continue;      // empty template row

                var date = ToDate(Cell(row, s.Cols, "DATE"));
                if (date is null || order is null) { skipped++; continue; }

                sales.Add(new Sale
                {
                    CustomerName = customer ?? "WALK-IN",
                    OrderName = order,
                    Quantity = (int)Math.Max(1, Math.Round(Dec(Cell(row, s.Cols, "QTY")))),
                    UnitPrice = Dec(Cell(row, s.Cols, "PRICE")),
                    Status = ToStatus(Str(Cell(row, s.Cols, "NP/P"))),
                    PaymentMode = Str(Cell(row, s.Cols, "MOP")),
                    Date = date.Value,
                    Seller = Str(Cell(row, s.Cols, "SELLER")),
                    ProductType = Str(Cell(row, s.Cols, "PRODUCT TYPE")),
                    Remark = Str(Cell(row, s.Cols, "REMARK"))
                });
            }
            if (skipped > 0) notes.Add($"{skipped} sales row(s) had no date or order and were skipped.");
        }

        var e = await LoadAsync(data, "EXPENSES", ["EXPENSE NAME", "COST", "DATE"], notes);
        if (e is not null)
        {
            var skipped = 0;
            foreach (var row in e.Rows.Skip(e.FirstDataRow))
            {
                var name = Str(Cell(row, e.Cols, "EXPENSE NAME"));
                if (name is null) continue;

                var date = ToDate(Cell(row, e.Cols, "DATE"));
                if (date is null) { skipped++; continue; }

                expenses.Add(new Expense
                {
                    Name = name,
                    ExpenseType = Str(Cell(row, e.Cols, "EXPENSE TYPE")),
                    Quantity = (int)Math.Max(1, Math.Round(Dec(Cell(row, e.Cols, "QTY")))),
                    UnitCost = Dec(Cell(row, e.Cols, "COST")),
                    Date = date.Value,
                    PaymentMode = Str(Cell(row, e.Cols, "MOP")),
                    PurchasedBy = Str(Cell(row, e.Cols, "PURCHASED BY")),
                    Supplier = Str(Cell(row, e.Cols, "SUPPLIER")),
                    Remark = Str(Cell(row, e.Cols, "REMARK"))
                });
            }
            if (skipped > 0) notes.Add($"{skipped} expense row(s) had no date and were skipped.");
        }

        return new ImportPreview(materials, sales, expenses, notes);
    }

    // ---------------------------------------------------------------- commit
    public async Task<ImportResult> CommitAsync(ImportPreview p, bool doMaterials, bool doSales, bool doExpenses)
    {
        await using var db = await factory.CreateDbContextAsync();
        int nm = 0, ns = 0, ne = 0, skipped = 0;

        // dropdown values found in the file are added to the editable lists (matching existing casing)
        var lookups = (await db.LookupItems.ToListAsync())
            .GroupBy(x => x.GroupName).ToDictionary(g => g.Key, g => g.ToList());

        string? Canon(string group, string? value)
        {
            if (string.IsNullOrWhiteSpace(value)) return null;
            value = value.Trim();
            if (!lookups.TryGetValue(group, out var list)) { list = new List<LookupItem>(); lookups[group] = list; }
            var hit = list.FirstOrDefault(x => string.Equals(x.Value, value, StringComparison.OrdinalIgnoreCase));
            if (hit is not null) return hit.Value;

            var item = new LookupItem { GroupName = group, Value = value, SortOrder = list.Count == 0 ? 0 : list.Max(x => x.SortOrder) + 1 };
            list.Add(item);
            db.LookupItems.Add(item);
            return value;
        }

        if (doMaterials)
        {
            var have = (await db.Materials.AsNoTracking().Select(x => x.Name).ToListAsync())
                .Select(n => n.Trim().ToUpperInvariant()).ToHashSet();

            foreach (var x in p.Materials)
            {
                if (!have.Add(x.Name.Trim().ToUpperInvariant())) { skipped++; continue; }
                x.Category = Canon(LookupGroups.MaterialCategory, x.Category);
                x.Type = Canon(LookupGroups.MaterialType, x.Type);
                x.Size = Canon(LookupGroups.PaperSize, x.Size);
                x.WhereBought = Canon(LookupGroups.PurchasedFrom, x.WhereBought);
                db.Materials.Add(x);
                nm++;
            }
        }

        if (doSales)
        {
            var rows = await db.Sales.AsNoTracking()
                .Select(x => new { x.Date, x.CustomerName, x.OrderName, x.Quantity, x.UnitPrice }).ToListAsync();
            var have = rows.Select(x => SaleKey(x.Date, x.CustomerName, x.OrderName, x.Quantity, x.UnitPrice)).ToHashSet();

            foreach (var x in p.Sales)
            {
                if (!have.Add(SaleKey(x.Date, x.CustomerName, x.OrderName, x.Quantity, x.UnitPrice))) { skipped++; continue; }
                x.Seller = Canon(LookupGroups.Seller, x.Seller);
                x.PaymentMode = Canon(LookupGroups.PaymentMode, x.PaymentMode);
                x.ProductType = Canon(LookupGroups.ProductType, x.ProductType);
                db.Sales.Add(x);
                ns++;
            }
        }

        if (doExpenses)
        {
            var rows = await db.Expenses.AsNoTracking()
                .Select(x => new { x.Date, x.Name, x.Quantity, x.UnitCost }).ToListAsync();
            var have = rows.Select(x => SaleKey(x.Date, x.Name, "", x.Quantity, x.UnitCost)).ToHashSet();

            foreach (var x in p.Expenses)
            {
                if (!have.Add(SaleKey(x.Date, x.Name, "", x.Quantity, x.UnitCost))) { skipped++; continue; }
                x.ExpenseType = Canon(LookupGroups.ExpenseType, x.ExpenseType);
                x.PaymentMode = Canon(LookupGroups.PaymentMode, x.PaymentMode);
                x.PurchasedBy = Canon(LookupGroups.Seller, x.PurchasedBy);
                x.Supplier = Canon(LookupGroups.PurchasedFrom, x.Supplier);
                db.Expenses.Add(x);
                ne++;
            }
        }

        if (nm + ns + ne > 0 && !await db.AppSettings.AnyAsync(a => a.Key == "demo-off"))
            db.AppSettings.Add(new AppSetting { Key = "demo-off", Value = "1" });

        await db.SaveChangesAsync();
        return new ImportResult(nm, ns, ne, skipped);
    }

    // ---------------------------------------------------------------- helpers
    private static string SaleKey(DateTime date, string a, string b, int qty, decimal price) =>
        string.Join("|", date.ToString("yyyyMMdd", CultureInfo.InvariantCulture), a.Trim().ToUpperInvariant(),
            b.Trim().ToUpperInvariant(), qty, price.ToString("0.##", CultureInfo.InvariantCulture));

    private static async Task<SheetData?> LoadAsync(byte[] data, string sheetName, string[] required, List<string> notes)
    {
        List<IDictionary<string, object?>> rows;
        try
        {
            using var ms = new MemoryStream(data);
            var raw = await MiniExcel.QueryAsync(ms, useHeaderRow: false, sheetName: sheetName);
            rows = raw.Cast<IDictionary<string, object?>>().ToList();
        }
        catch (Exception)
        {
            notes.Add($"Sheet \"{sheetName}\" was not found — skipped.");
            return null;
        }

        for (var i = 0; i < Math.Min(rows.Count, 15); i++)
        {
            var cols = new Dictionary<string, string>();
            foreach (var (letter, value) in rows[i])
            {
                var h = Norm(value as string ?? value?.ToString());
                if (h.Length > 0 && !cols.ContainsKey(h)) cols[h] = letter;
            }
            if (required.All(cols.ContainsKey))
                return new SheetData { Rows = rows, Cols = cols, FirstDataRow = i + 1 };
        }

        notes.Add($"Sheet \"{sheetName}\": couldn't find the header row — skipped.");
        return null;
    }

    private static string Norm(string? s) =>
        s is null ? "" : Regex.Replace(s.Replace('’', '\'').Trim().ToUpperInvariant(), @"\s+", " ");

    private static object? Cell(IDictionary<string, object?> row, Dictionary<string, string> cols, string name) =>
        cols.TryGetValue(name, out var letter) && row.TryGetValue(letter, out var v) ? v : null;

    private static string? Str(object? v)
    {
        var s = Convert.ToString(v, CultureInfo.InvariantCulture)?.Trim();
        return string.IsNullOrEmpty(s) ? null : s;
    }

    private static decimal Dec(object? v)
    {
        switch (v)
        {
            case null: return 0;
            case string s:
                var clean = Regex.Replace(s, @"[^\d.\-]", "");
                return decimal.TryParse(clean, NumberStyles.Number | NumberStyles.AllowLeadingSign,
                    CultureInfo.InvariantCulture, out var d) ? d : 0;
            case IConvertible c:
                try { return Convert.ToDecimal(c, CultureInfo.InvariantCulture); }
                catch (Exception) { return 0; }
            default: return 0;
        }
    }

    private static DateTime? ToDate(object? v) => v switch
    {
        DateTime d => d.Date,
        double o when o > 20000 && o < 80000 => DateTime.FromOADate(o).Date,
        int i when i > 20000 && i < 80000 => DateTime.FromOADate(i).Date,
        string s when DateTime.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.None, out var p) => p.Date,
        _ => null
    };

    private static PaymentStatus ToStatus(string? s)
    {
        var t = (s ?? "").Trim().ToUpperInvariant();
        return t is "NP" or "N/P" or "NOT PAID" or "NOTPAID" or "UNPAID" ? PaymentStatus.NotPaid : PaymentStatus.Paid;
    }
}