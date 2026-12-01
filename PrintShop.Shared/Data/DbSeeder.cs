using Microsoft.EntityFrameworkCore;
using PrintShop.Data.Entities;

namespace PrintShop.Data;

public static class DbSeeder
{
    public static async Task SeedAsync(AppDbContext db, bool demo)
    {
        if (!await db.LookupItems.AnyAsync())
        {
            var lookups = new Dictionary<string, string[]>
            {
                [LookupGroups.Seller] = ["RML", "AS"],
                [LookupGroups.PaymentMode] = ["CASH", "GCASH", "BANK TRANSFER"],
                [LookupGroups.ProductType] = ["PHYSICAL PRODUCT", "TEMPLATE"],
                [LookupGroups.ExpenseType] =
                [
                    "Material", "Delivery Fee", "Supplies", "Equipment", "Tools", "Maintenance",
                    "Utilities", "Labor", "Packaging", "Marketing", "Software / Subscription", "Miscellaneous"
                ],
                [LookupGroups.MaterialCategory] = ["PHOTO PAPER", "STICKER PAPER", "VELLUM BOARD", "OFFICE SUPPLY", "BOND PAPER"],
                [LookupGroups.MaterialType] = ["PLAIN", "SATIN", "GLOSSY", "MATTE", "BOARD", "GLUE"],
                [LookupGroups.PaperSize] = ["A3", "A4", "A5", "LEGAL", "LETTER", "SHORT", "500G"],
                [LookupGroups.PurchasedFrom] = ["STORE", "SHOPEE", "LAZADA", "TIKTOK SHOP", "NATIONAL BOOK STORE"],
                [LookupGroups.ServiceCategory] = ["PHOTO PRINT", "DOCUMENT PRINT", "XEROX", "INSTAX INSPIRED", "SCAN", "LAMINATE ONLY"],
            };

            foreach (var (group, values) in lookups)
                for (var i = 0; i < values.Length; i++)
                    db.LookupItems.Add(new LookupItem { GroupName = group, Value = values[i], SortOrder = i });

            await db.SaveChangesAsync();
        }

        if (!demo) return;

        if (!await db.Materials.AnyAsync())
        {
            const string Store = "FELCRIS CENTRALE CALINAN";
            db.Materials.AddRange(
                M("NO BACK PRINT PHOTO PAPER 200GSM", "PHOTO PAPER", "GLOSSY", "A4", 20, 68, "QUAFF", 20, 20, "STORE", Store),
                M("INKJET PHOTO PAPER 210GSM", "PHOTO PAPER", "GLOSSY", "A4", 20, 79, "EASY", 20, 13, "STORE", Store),
                M("GLOSSY PHOTO STICKER 135GSM", "STICKER PAPER", "GLOSSY", "A4", 20, 98, "QUAFF", 20, 9, "STORE", Store),
                M("VELLUM BOARD 180GSM", "VELLUM BOARD", "BOARD", "A4", 10, 34, "BRIGHT", 10, 0, "STORE", Store),
                M("VELLUM BOARD 200GSM", "VELLUM BOARD", "BOARD", "LEGAL", 20, 33, "NO BRAND", 20, 7, "STORE", Store),
                M("VIRGO PADDING GLUE", "OFFICE SUPPLY", "GLUE", "500G", 500, 90, "J&J VIRGO", 500, 0, "SHOPEE", "https://s.shopee.ph/4qDvdR60ek"),
                M("HARD COPY LEGAL 70GSM", "BOND PAPER", "PLAIN", "LEGAL", 500, 226, "HARD COPY", 500, 0, "SHOPEE", "JEMSITY"));
        }

        if (!await db.Sales.AnyAsync())
        {
            db.Sales.AddRange(
                S("ELIJAH ELY", "DOCUMENT PRINT", 1, 30, new DateTime(2026, 6, 16)),
                S("NATASHA ELY", "STICKERS", 2, 30, new DateTime(2026, 7, 15)),
                S("FLORESCA'S BLOOM SHOP", "DOCUMENT PRINT", 1, 100, new DateTime(2026, 7, 9)));
        }

        if (!await db.Expenses.AnyAsync())
        {
            var d = new DateTime(2026, 7, 12);
            db.Expenses.AddRange(
                E("OIL SCRAPER", "Tools", 2, 9.5m, d, "RML"),
                E("BOOK PRESS CLAMP", "Tools", 1, 99, d, "RML"),
                E("PADDING GLUE", "Supplies", 1, 90, d, "RML"),
                E("HARD COPY LEGAL 70GSM", "Supplies", 1, 226, d, "AS"));
        }

        await db.SaveChangesAsync();

        static Material M(string name, string cat, string type, string size, decimal qty, decimal price,
            string brand, decimal initial, decimal used, string wyp, string link) => new()
            {
                Name = name,
                Category = cat,
                Type = type,
                Size = size,
                PackQty = qty,
                PackPrice = price,
                Brand = brand,
                InitialStock = initial,
                UsedStock = used,
                WhereBought = wyp,
                SupplierLink = link
            };

        static Sale S(string customer, string order, int qty, decimal price, DateTime date) => new()
        {
            CustomerName = customer,
            OrderName = order,
            Quantity = qty,
            UnitPrice = price,
            Date = date,
            Status = PaymentStatus.Paid,
            PaymentMode = "CASH",
            Seller = "RML",
            ProductType = "PHYSICAL PRODUCT"
        };

        static Expense E(string name, string type, int qty, decimal cost, DateTime date, string by) => new()
        {
            Name = name,
            ExpenseType = type,
            Quantity = qty,
            UnitCost = cost,
            Date = date,
            PaymentMode = "CASH",
            PurchasedBy = by,
            Supplier = "SHOPEE"
        };
    }
}