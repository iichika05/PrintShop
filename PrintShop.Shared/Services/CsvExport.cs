using System.Globalization;
using System.Text;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

public static class CsvExport
{
    private static string Q(string? v)
    {
        v ??= "";
        return v.IndexOfAny([',', '"', '\n', '\r']) >= 0 ? "\"" + v.Replace("\"", "\"\"") + "\"" : v;
    }

    private static string N(decimal d) => d.ToString("0.##", CultureInfo.InvariantCulture);
    private static string D(DateTime d) => d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

    public static string Sales(IEnumerable<Sale> rows)
    {
        var sb = new StringBuilder();
        sb.AppendLine("Date,Customer,Order,Qty,Price,Total,Status,Payment mode,Seller,Product type,Remark");
        foreach (var s in rows.OrderBy(x => x.Date).ThenBy(x => x.Id))
            sb.AppendLine(string.Join(",", D(s.Date), Q(s.CustomerName), Q(s.OrderName), s.Quantity, N(s.UnitPrice), N(s.Total),
                s.Status == PaymentStatus.Paid ? "PAID" : "UNPAID", Q(s.PaymentMode), Q(s.Seller), Q(s.ProductType), Q(s.Remark)));
        return "\uFEFF" + sb.ToString();
    }

    public static string Expenses(IEnumerable<Expense> rows)
    {
        var sb = new StringBuilder();
        sb.AppendLine("Date,Item,Type,Qty,Cost,Total,Payment mode,Purchased by,Supplier,Remark");
        foreach (var x in rows.OrderBy(e => e.Date).ThenBy(e => e.Id))
            sb.AppendLine(string.Join(",", D(x.Date), Q(x.Name), Q(x.ExpenseType), x.Quantity, N(x.UnitCost), N(x.Total),
                Q(x.PaymentMode), Q(x.PurchasedBy), Q(x.Supplier), Q(x.Remark)));
        return "\uFEFF" + sb.ToString();
    }
}