using System.Globalization;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.EntityFrameworkCore;
using MiniExcelLibs;
using PrintShop.Data;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

public sealed class ReportOptions
{
    public DateTime From { get; set; } = new DateTime(DateTime.Today.Year, 1, 1);
    public DateTime To { get; set; } = DateTime.Today;
    public string Title { get; set; } = "Business Report";
    public string Subtitle { get; set; } = "";
    public string PreparedBy { get; set; } = "";
    public string Notes { get; set; } = "";
    public bool Summary { get; set; } = true;
    public bool Monthly { get; set; } = true;
    public bool Chart { get; set; } = true;
    public bool PaymentModes { get; set; } = true;
    public bool Sellers { get; set; } = true;
    public bool ProductTypes { get; set; }
    public bool TopServices { get; set; } = true;
    public bool TopCustomers { get; set; } = true;
    public bool ExpenseCategories { get; set; } = true;
    public bool UnpaidOrders { get; set; } = true;
    public bool LowStock { get; set; } = true;
    public bool SalesList { get; set; }
    public bool ExpensesList { get; set; }
}

public sealed record MonthRow(DateTime Month, decimal Sales, decimal Expenses)
{
    public decimal Net => Sales - Expenses;
}

public sealed class ReportData
{
    public DateTime From { get; init; }
    public DateTime To { get; init; }
    public List<Sale> Sales { get; init; } = new();
    public List<Expense> Expenses { get; init; } = new();
    public List<Sale> UnpaidSales { get; init; } = new();
    public List<Material> LowStockMaterials { get; init; } = new();
    public decimal SalesTotal { get; init; }
    public decimal ExpensesTotal { get; init; }
    public decimal Collected { get; init; }
    public decimal Outstanding { get; init; }
    public List<MonthRow> Monthly { get; init; } = new();
    public List<(string Label, decimal Value)> ByMode { get; init; } = new();
    public List<(string Label, decimal Value)> BySeller { get; init; } = new();
    public List<(string Label, decimal Value)> ByType { get; init; } = new();
    public List<(string Label, decimal Value)> TopServices { get; init; } = new();
    public List<(string Label, decimal Value)> TopCustomers { get; init; } = new();
    public List<(string Label, decimal Value)> ExpByCategory { get; init; } = new();
    public decimal Profit => SalesTotal - ExpensesTotal;
    public decimal PeriodUnpaid => SalesTotal - Collected;
}

public static class ReportEngine
{
    private static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

    private static string F(FormattableString s) => s.ToString(Inv);

    // ------------------------------------------------------------ data
    public static async Task<ReportData> BuildAsync(IDbContextFactory<AppDbContext> factory, DateTime fromDate, DateTime toDate, decimal lowStockThreshold)
    {
        var periodStart = fromDate.Date;
        var periodLast = toDate.Date;
        if (periodLast < periodStart) (periodStart, periodLast) = (periodLast, periodStart);
        var periodEnd = periodLast.AddDays(1);
        var startCopy = periodStart;

        await using var db = await factory.CreateDbContextAsync();

        var sales = await db.Sales.AsNoTracking()
            .Where(s => s.Date >= startCopy && s.Date < periodEnd)
            .OrderBy(s => s.Date).ThenBy(s => s.Id).ToListAsync();

        var expenses = await db.Expenses.AsNoTracking()
            .Where(e => e.Date >= startCopy && e.Date < periodEnd)
            .OrderBy(e => e.Date).ThenBy(e => e.Id).ToListAsync();

        var unpaid = await db.Sales.AsNoTracking()
            .Where(s => s.Status == PaymentStatus.NotPaid).OrderBy(s => s.Date).ToListAsync();

        var materials = await db.Materials.AsNoTracking().ToListAsync();
        var low = materials.Where(m => m.GetLevel(lowStockThreshold) != StockLevel.Ok).OrderBy(m => m.Remaining).ToList();

        var months = new List<MonthRow>();
        var cursor = new DateTime(periodStart.Year, periodStart.Month, 1);
        var lastMonth = new DateTime(periodLast.Year, periodLast.Month, 1);
        while (cursor <= lastMonth && months.Count < 60)
        {
            var m = cursor;
            months.Add(new MonthRow(
                m,
                sales.Where(s => s.Date.Year == m.Year && s.Date.Month == m.Month).Sum(s => s.Total),
                expenses.Where(e => e.Date.Year == m.Year && e.Date.Month == m.Month).Sum(e => e.Total)));
            cursor = cursor.AddMonths(1);
        }

        return new ReportData
        {
            From = periodStart,
            To = periodLast,
            Sales = sales,
            Expenses = expenses,
            UnpaidSales = unpaid,
            LowStockMaterials = low,
            SalesTotal = sales.Sum(s => s.Total),
            ExpensesTotal = expenses.Sum(e => e.Total),
            Collected = sales.Where(s => s.Status == PaymentStatus.Paid).Sum(s => s.Total),
            Outstanding = unpaid.Sum(s => s.Total),
            Monthly = months,
            ByMode = Rollups.Group(sales, s => s.PaymentMode, s => s.Total, 12),
            BySeller = Rollups.Group(sales, s => s.Seller, s => s.Total, 12),
            ByType = Rollups.Group(sales, s => s.ProductType, s => s.Total, 12),
            TopServices = Rollups.Group(sales, s => s.OrderName, s => s.Total, 10),
            TopCustomers = Rollups.Group(sales.Where(s => s.CustomerName != "WALK-IN"), s => s.CustomerName, s => s.Total, 10),
            ExpByCategory = Rollups.Group(expenses, e => e.ExpenseType, e => e.Total, 12, "Uncategorized")
        };
    }

    public static string PeriodText(ReportData d) =>
        d.From.ToString("MMM d, yyyy", Inv) + " - " + d.To.ToString("MMM d, yyyy", Inv);

    // ------------------------------------------------------------ excel
    private static Dictionary<string, object> R(string item, object value) =>
        new Dictionary<string, object> { ["Item"] = item, ["Value"] = value };

    private static List<Dictionary<string, object>> Break(List<(string Label, decimal Value)> items) =>
        items.Select(x => new Dictionary<string, object> { ["Name"] = x.Label, ["Amount"] = x.Value }).ToList();

    public static byte[] BuildExcel(ReportData d, ReportOptions o, string currency)
    {
        var sheets = new Dictionary<string, object>();

        var summary = new List<Dictionary<string, object>>
        {
            R("Report", o.Title),
            R("Period", PeriodText(d)),
            R("Prepared by", o.PreparedBy ?? ""),
            R("Currency", currency),
            R("Sales", d.SalesTotal),
            R("Collected", d.Collected),
            R("Unpaid (this period)", d.PeriodUnpaid),
            R("Expenses", d.ExpensesTotal),
            R("Profit / Loss", d.Profit),
            R("Orders", d.Sales.Count),
            R("Unpaid orders (all time)", d.Outstanding)
        };
        if (!string.IsNullOrWhiteSpace(o.Notes)) summary.Add(R("Notes", o.Notes));
        sheets["Summary"] = summary;

        if (o.Monthly)
            sheets["Monthly"] = d.Monthly.Select(m => new Dictionary<string, object>
            {
                ["Month"] = m.Month.ToString("yyyy-MM", Inv),
                ["Sales"] = m.Sales,
                ["Expenses"] = m.Expenses,
                ["Profit / Loss"] = m.Net
            }).ToList();

        if (o.PaymentModes && d.ByMode.Count > 0) sheets["By payment mode"] = Break(d.ByMode);
        if (o.Sellers && d.BySeller.Count > 0) sheets["By seller"] = Break(d.BySeller);
        if (o.ProductTypes && d.ByType.Count > 0) sheets["By product type"] = Break(d.ByType);
        if (o.TopServices && d.TopServices.Count > 0) sheets["Top services"] = Break(d.TopServices);
        if (o.TopCustomers && d.TopCustomers.Count > 0) sheets["Top customers"] = Break(d.TopCustomers);
        if (o.ExpenseCategories && d.ExpByCategory.Count > 0) sheets["Expense categories"] = Break(d.ExpByCategory);

        if (o.UnpaidOrders && d.UnpaidSales.Count > 0)
            sheets["Unpaid orders"] = d.UnpaidSales.Select(s => new Dictionary<string, object>
            {
                ["Date"] = s.Date.ToString("yyyy-MM-dd", Inv),
                ["Customer"] = s.CustomerName,
                ["Order"] = s.OrderName,
                ["Total"] = s.Total
            }).ToList();

        if (o.LowStock && d.LowStockMaterials.Count > 0)
            sheets["Low stock"] = d.LowStockMaterials.Select(m => new Dictionary<string, object>
            {
                ["Material"] = m.Name,
                ["Remaining"] = m.Remaining,
                ["Initial stock"] = m.InitialStock
            }).ToList();

        if (o.SalesList && d.Sales.Count > 0)
            sheets["Sales"] = d.Sales.Select(s => new Dictionary<string, object>
            {
                ["Date"] = s.Date.ToString("yyyy-MM-dd", Inv),
                ["Customer"] = s.CustomerName,
                ["Order"] = s.OrderName,
                ["Qty"] = s.Quantity,
                ["Price"] = s.UnitPrice,
                ["Total"] = s.Total,
                ["Status"] = s.Status == PaymentStatus.Paid ? "PAID" : "UNPAID",
                ["Payment mode"] = s.PaymentMode ?? "",
                ["Seller"] = s.Seller ?? ""
            }).ToList();

        if (o.ExpensesList && d.Expenses.Count > 0)
            sheets["Expenses"] = d.Expenses.Select(e => new Dictionary<string, object>
            {
                ["Date"] = e.Date.ToString("yyyy-MM-dd", Inv),
                ["Item"] = e.Name,
                ["Type"] = e.ExpenseType ?? "",
                ["Qty"] = e.Quantity,
                ["Cost"] = e.UnitCost,
                ["Total"] = e.Total,
                ["Supplier"] = e.Supplier ?? ""
            }).ToList();

        using var ms = new MemoryStream();
        ms.SaveAs(sheets);
        return ms.ToArray();
    }

    // ------------------------------------------------------------ html
    private const string Css =
        "body{margin:0;background:#eef1f4;color:#111827;font-family:'Segoe UI',Roboto,Arial,sans-serif;font-size:14px;line-height:1.45}" +
        ".page{max-width:900px;margin:0 auto;padding:28px;background:#fff}" +
        "header{border-bottom:3px solid #ACCENT;padding-bottom:14px;margin-bottom:18px}" +
        ".brand{color:#ACCENT;font-weight:700;letter-spacing:.08em;text-transform:uppercase;font-size:12px}" +
        "h1{margin:4px 0 2px;font-size:26px}" +
        "h2{margin:24px 0 8px;font-size:16px;color:#ACCENT;border-bottom:1px solid #e5e7eb;padding-bottom:4px}" +
        ".sub{margin:0;color:#4b5563}.meta{margin:6px 0 0;color:#6b7280;font-size:12px}" +
        ".kpis{display:grid;grid-template-columns:repeat(3,1fr);gap:10px}" +
        ".kpi{border:1px solid #e5e7eb;border-radius:10px;padding:10px 12px}" +
        ".kpi span{display:block;color:#6b7280;font-size:12px}.kpi b{font-size:18px}" +
        "table{width:100%;border-collapse:collapse;margin-top:6px}" +
        "th,td{padding:6px 8px;text-align:left;border-bottom:1px solid #eef0f3}" +
        "th{font-size:11px;text-transform:uppercase;letter-spacing:.04em;color:#6b7280;background:#f8fafc}" +
        ".r{text-align:right}.neg{color:#dc2626}.pos{color:#16a34a}" +
        "tfoot td{font-weight:700;border-top:2px solid #d1d5db}" +
        ".notes{margin-top:22px;padding:12px;border-radius:10px;background:#f8fafc}" +
        "footer{margin-top:28px;color:#9ca3af;font-size:11px;text-align:center}" +
        "@media print{body{background:#fff}.page{padding:0;max-width:none}h2,table,.kpis{break-inside:avoid}}" +
        "@media (max-width:560px){.page{padding:16px}.kpis{grid-template-columns:repeat(2,1fr)}}";

    private static string ChartSvg(List<MonthRow> rows, string accent)
    {
        var max = rows.Count == 0 ? 0m : rows.Max(r => Math.Max(r.Sales, r.Expenses));
        if (max <= 0) return "";

        const int w = 760, h = 230, padX = 10, padTop = 12, padBottom = 30;
        var plotH = h - padTop - padBottom;
        var slot = (double)(w - padX * 2) / rows.Count;
        var bar = Math.Min(24.0, slot * 0.36);
        var step = rows.Count > 14 ? 2 : 1;

        var sb = new StringBuilder();
        sb.Append(F($"<svg viewBox='0 0 {w} {h}' width='100%' role='img' aria-label='Monthly sales and expenses'>"));
        sb.Append(F($"<line x1='{padX}' y1='{padTop + plotH}' x2='{w - padX}' y2='{padTop + plotH}' stroke='#d1d5db'/>"));
        for (var i = 0; i < rows.Count; i++)
        {
            var cx = padX + slot * i + slot / 2;
            var hs = (double)(rows[i].Sales / max) * plotH;
            var he = (double)(rows[i].Expenses / max) * plotH;
            var xs = cx - bar - 1;
            var xe = cx + 1;
            var ys = padTop + plotH - hs;
            var ye = padTop + plotH - he;
            sb.Append(F($"<rect x='{xs:0.##}' y='{ys:0.##}' width='{bar:0.##}' height='{hs:0.##}' rx='3' fill='{accent}'/>"));
            sb.Append(F($"<rect x='{xe:0.##}' y='{ye:0.##}' width='{bar:0.##}' height='{he:0.##}' rx='3' fill='#F59E0B'/>"));
            if (i % step == 0)
            {
                var label = rows[i].Month.ToString("MMM yy", Inv);
                var ty = h - 10;
                sb.Append(F($"<text x='{cx:0.##}' y='{ty}' font-size='10' text-anchor='middle' fill='#6b7280'>{label}</text>"));
            }
        }
        sb.Append("</svg>");
        sb.Append("<p style='font-size:12px;color:#6b7280'><span style='color:" + accent + "'>&#9632;</span> Sales &nbsp; <span style='color:#F59E0B'>&#9632;</span> Expenses</p>");
        return sb.ToString();
    }

    public static string BuildHtml(ReportData d, ReportOptions o, string currency, string business, string? accent)
    {
        accent = accent is not null && Regex.IsMatch(accent, "^#[0-9A-Fa-f]{6}$")
            ? accent
            : "#0F766E";

        string M(decimal v) => (v < 0 ? "-" : "") + currency + Math.Abs(v).ToString("N2", Inv);
        string E(string? s) => WebUtility.HtmlEncode(s ?? "");

        var sb = new StringBuilder();
        sb.Append("<!DOCTYPE html><html lang='en'><head><meta charset='utf-8'/>");
        sb.Append("<meta name='viewport' content='width=device-width,initial-scale=1'/>");
        sb.Append("<title>").Append(E(o.Title)).Append("</title><style>").Append(Css.Replace("#ACCENT", accent)).Append("</style></head><body><div class='page'>");

        sb.Append("<header><div class='brand'>").Append(E(business)).Append("</div><h1>").Append(E(o.Title)).Append("</h1>");
        if (!string.IsNullOrWhiteSpace(o.Subtitle)) sb.Append("<p class='sub'>").Append(E(o.Subtitle)).Append("</p>");
        sb.Append("<p class='meta'>").Append(E(PeriodText(d)));
        sb.Append(" &middot; Generated ").Append(E(DateTime.Now.ToString("MMM d, yyyy h:mm tt", Inv)));
        if (!string.IsNullOrWhiteSpace(o.PreparedBy)) sb.Append(" &middot; Prepared by ").Append(E(o.PreparedBy));
        sb.Append("</p></header>");

        void Kpi(string label, string value, string cls = "")
        {
            sb.Append("<div class='kpi'><span>").Append(E(label)).Append("</span><b class='").Append(cls).Append("'>").Append(E(value)).Append("</b></div>");
        }

        void Table(string title, string[] heads, IEnumerable<string[]> rows, params int[] right)
        {
            sb.Append("<h2>").Append(E(title)).Append("</h2><table><thead><tr>");
            for (var i = 0; i < heads.Length; i++)
                sb.Append(right.Contains(i) ? "<th class='r'>" : "<th>").Append(E(heads[i])).Append("</th>");
            sb.Append("</tr></thead><tbody>");
            foreach (var row in rows)
            {
                sb.Append("<tr>");
                for (var i = 0; i < row.Length; i++)
                    sb.Append(right.Contains(i) ? "<td class='r'>" : "<td>").Append(E(row[i])).Append("</td>");
                sb.Append("</tr>");
            }
            sb.Append("</tbody></table>");
        }

        void Breakdown(string title, List<(string Label, decimal Value)> items)
        {
            if (items.Count == 0) return;
            var total = items.Sum(x => x.Value);
            Table(title, new[] { "Name", "Amount", "Share" },
                items.Select(x => new[] { x.Label, M(x.Value), total > 0 ? (x.Value / total * 100m).ToString("0.#", Inv) + "%" : "-" }), 1, 2);
        }

        if (o.Summary)
        {
            sb.Append("<h2>Summary</h2><div class='kpis'>");
            Kpi("Sales", M(d.SalesTotal));
            Kpi("Collected", M(d.Collected));
            Kpi("Still unpaid (this period)", M(d.PeriodUnpaid));
            Kpi("Expenses", M(d.ExpensesTotal));
            Kpi(d.Profit >= 0 ? "Profit" : "Loss", M(Math.Abs(d.Profit)), d.Profit >= 0 ? "pos" : "neg");
            var avg = d.Sales.Count == 0 ? 0m : d.SalesTotal / d.Sales.Count;
            Kpi("Orders", d.Sales.Count.ToString(Inv) + "  (avg " + M(avg) + ")");
            sb.Append("</div>");
        }

        if (o.Chart && d.Monthly.Count > 0) sb.Append("<h2>Sales vs expenses</h2>").Append(ChartSvg(d.Monthly, accent));

        if (o.Monthly && d.Monthly.Count > 0)
        {
            sb.Append("<h2>Monthly summary</h2><table><thead><tr><th>Month</th><th class='r'>Sales</th><th class='r'>Expenses</th><th class='r'>Profit / Loss</th></tr></thead><tbody>");
            foreach (var m in d.Monthly)
            {
                sb.Append("<tr><td>").Append(E(m.Month.ToString("MMMM yyyy", Inv))).Append("</td><td class='r'>").Append(E(M(m.Sales)));
                sb.Append("</td><td class='r'>").Append(E(M(m.Expenses))).Append("</td><td class='r ").Append(m.Net >= 0 ? "pos" : "neg").Append("'>").Append(E(M(m.Net))).Append("</td></tr>");
            }
            sb.Append("</tbody><tfoot><tr><td>Total</td><td class='r'>").Append(E(M(d.SalesTotal))).Append("</td><td class='r'>").Append(E(M(d.ExpensesTotal)));
            sb.Append("</td><td class='r ").Append(d.Profit >= 0 ? "pos" : "neg").Append("'>").Append(E(M(d.Profit))).Append("</td></tr></tfoot></table>");
        }

        if (o.PaymentModes) Breakdown("Sales by payment mode", d.ByMode);
        if (o.Sellers) Breakdown("Sales by seller", d.BySeller);
        if (o.ProductTypes) Breakdown("Sales by product type", d.ByType);
        if (o.TopServices) Breakdown("Top services", d.TopServices);
        if (o.TopCustomers) Breakdown("Top customers", d.TopCustomers);
        if (o.ExpenseCategories) Breakdown("Expenses by category", d.ExpByCategory);

        if (o.UnpaidOrders && d.UnpaidSales.Count > 0)
            Table("Unpaid orders (all time, " + M(d.Outstanding) + " to collect)", new[] { "Date", "Customer", "Order", "Total" },
                d.UnpaidSales.Take(200).Select(s => new[] { s.Date.ToString("MMM d, yyyy", Inv), s.CustomerName, s.OrderName, M(s.Total) }), 3);

        if (o.LowStock && d.LowStockMaterials.Count > 0)
            Table("Low and out-of-stock materials", new[] { "Material", "Remaining", "Status" },
                d.LowStockMaterials.Select(m => new[] { m.Name, m.Remaining.ToString("0.##", Inv), m.Remaining <= 0 ? "NO STOCK" : "LOW" }), 1);

        if (o.SalesList && d.Sales.Count > 0)
            Table("Sales" + (d.Sales.Count > 500 ? " (first 500)" : ""), new[] { "Date", "Customer", "Order", "Qty", "Total", "Status" },
                d.Sales.Take(500).Select(s => new[] { s.Date.ToString("MMM d, yyyy", Inv), s.CustomerName, s.OrderName, s.Quantity.ToString(Inv), M(s.Total), s.Status == PaymentStatus.Paid ? "Paid" : "Unpaid" }), 3, 4);

        if (o.ExpensesList && d.Expenses.Count > 0)
            Table("Expenses" + (d.Expenses.Count > 500 ? " (first 500)" : ""), new[] { "Date", "Item", "Type", "Qty", "Total" },
                d.Expenses.Take(500).Select(e => new[] { e.Date.ToString("MMM d, yyyy", Inv), e.Name, e.ExpenseType ?? "", e.Quantity.ToString(Inv), M(e.Total) }), 3, 4);

        if (!string.IsNullOrWhiteSpace(o.Notes))
            sb.Append("<div class='notes'><b>Notes</b><br/>").Append(E(o.Notes).Replace("\n", "<br/>")).Append("</div>");

        sb.Append("<footer>").Append(E(business)).Append(" &middot; generated with PrintShop</footer></div></body></html>");
        return sb.ToString();
    }
}