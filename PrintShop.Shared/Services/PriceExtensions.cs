using PrintShop.Data.Entities;

namespace PrintShop.Services;

public static class PriceExtensions
{
    public static string Details(this ServicePrice s) =>
        string.Join(" · ", new[]
        {
            s.PaperType, s.ColorMode, s.Layout, s.Size, s.Pieces,
            s.Microns is > 0 ? $"{s.Microns} microns" : null
        }.Where(x => !string.IsNullOrWhiteSpace(x)));

    public static string Label(this ServicePrice s)
    {
        var d = s.Details();
        return d.Length == 0 ? s.Name : $"{s.Name} ({d})";
    }
}