namespace PrintShop.Services;

public static class Rollups
{
    /// <summary>Group by a text key (case-insensitive), sum a value, biggest first.</summary>
    public static List<(string Label, decimal Value)> Group<T>(
        IEnumerable<T> source, Func<T, string?> key, Func<T, decimal> value, int take = 12, string blank = "—") =>
        source
            .GroupBy(x =>
            {
                var k = key(x);
                return string.IsNullOrWhiteSpace(k) ? blank : k.Trim();
            }, StringComparer.OrdinalIgnoreCase)
            .Select(g => (Label: g.Key, Value: g.Sum(value)))
            .OrderByDescending(x => x.Value)
            .Take(take)
            .ToList();
}