using Microsoft.EntityFrameworkCore;
using PrintShop.Data.Entities;

namespace PrintShop.Data;

public static class PriceListSeed
{
    public static async Task SeedAsync(AppDbContext db)
    {
        if (await db.ServicePrices.AnyAsync()) return;

        var order = 0;
        void Add(string cat, string name, decimal price, string? paper = null, string? size = null,
                 string? color = null, string? layout = null, string? pieces = null) =>
            db.ServicePrices.Add(new ServicePrice
            {
                Category = cat,
                Name = name,
                Price = price,
                PaperType = paper,
                Size = size,
                ColorMode = color,
                Layout = layout,
                Pieces = pieces,
                SortOrder = order++
            });

        const string Photo = "PHOTO PRINT", Doc = "DOCUMENT PRINT", Xerox = "XEROX", Instax = "INSTAX INSPIRED";
        const string Bw = "BLACK AND WHITE", Col = "COLORED";

        Add(Photo, "1x1 ID Photo - 7 pcs", 35, "Satin", "A4");
        Add(Photo, "2x2 ID Photo - 6 pcs", 35, "Satin", "A4");
        Add(Photo, "Passport Size - 8 pcs", 50, "Satin", "A4");
        Add(Photo, "Wallet Size Photo", 15, "Satin", "2.5 x 3.5 in");
        Add(Photo, "2R Photo Print", 15, "Satin", "2 x 3 in");
        Add(Photo, "3R Photo Print", 20, "Satin", "3.5 x 5 in");
        Add(Photo, "4R Photo Print", 25, "Glossy", "4 x 6 in");
        Add(Photo, "5R Photo Print", 40, null, "5 x 7 in");
        Add(Photo, "8R Photo Print", 80, null, "8 x 10 in");
        Add(Photo, "A4 Photo Print", 100, null, "8.27 x 11.69 in");
        Add(Photo, "A3 Photo Print", 200, null, "11.69 x 16.54 in");

        Add(Doc, "Document Print", 5, size: "A4", color: Bw, layout: "Full Page - TEXT");
        Add(Doc, "Document Print", 10, size: "A4", color: Col, layout: "Full Page - TEXT");
        Add(Doc, "Document Print", 3, size: "A4", color: Bw, layout: "Half Page - Text");
        Add(Doc, "Document Print", 5, size: "A4", color: Col, layout: "Half Page - Image");
        Add(Doc, "Document Print", 10, size: "A4", color: Col, layout: "Half Page - Image");
        Add(Doc, "Document Print", 15, size: "A4", color: Col, layout: "Full Page - Image");
        Add(Doc, "Document Print", 10, size: "A4", color: Col, layout: "Combination");

        Add(Xerox, "ID Front", 3, size: "A4", color: Bw);
        Add(Xerox, "ID Back to Back", 5, size: "A4", color: Bw);
        Add(Xerox, "Whole Document", 5, size: "A4", color: Bw);
        Add(Xerox, "Whole Document", 10, size: "A4", color: Col);

        Add(Instax, "Mini", 120, "Satin", pieces: "30 Pcs");
        Add(Instax, "Square", 120, "Satin", pieces: "8 Pcs");
        Add(Instax, "Wide", 5, "Satin");
        Add(Instax, "Photo Strips", 10);

        await db.SaveChangesAsync();
    }
}