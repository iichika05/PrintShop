using System.Globalization;

namespace PrintShop.Services;

public static class FormHelp
{
    public static string? N(string? v) => string.IsNullOrWhiteSpace(v) ? null : v.Trim();

    public static List<string> With(List<string> list, string? current)
    {
        var copy = new List<string>(list);
        if (!string.IsNullOrWhiteSpace(current) && !copy.Contains(current, StringComparer.OrdinalIgnoreCase)) copy.Add(current);
        return copy;
    }

    public static List<string> Merge(IEnumerable<string> a, IEnumerable<string?> b) =>
        a.Concat(b.Where(v => !string.IsNullOrWhiteSpace(v)).Select(v => v!.Trim()))
         .Distinct(StringComparer.OrdinalIgnoreCase).OrderBy(v => v).ToList();

    public static string Cur(string symbol, decimal d) => symbol + d.ToString("N2", CultureInfo.InvariantCulture);
}