namespace PrintShop.Services;

public static class Accents
{
    public sealed record Option(string Name, string Primary, string Secondary);

    public static readonly Option[] All =
    [
        new Option("Teal", "#0F766E", "#F59E0B"),
        new Option("Indigo", "#4F46E5", "#06B6D4"),
        new Option("Rose", "#E11D48", "#F59E0B"),
        new Option("Emerald", "#059669", "#6366F1"),
        new Option("Violet", "#7C3AED", "#F97316"),
        new Option("Sky", "#0284C7", "#F43F5E"),
        new Option("Slate", "#334155", "#0EA5E9"),
    ];
}

public static class AvatarSet
{
    public sealed record IconOption(string Key, string Path);

    public static readonly IconOption[] All =
    [
        new IconOption("person", MudBlazor.Icons.Material.Rounded.Person),
        new IconOption("store", MudBlazor.Icons.Material.Rounded.Storefront),
        new IconOption("print", MudBlazor.Icons.Material.Rounded.Print),
        new IconOption("face", MudBlazor.Icons.Material.Rounded.Face),
        new IconOption("star", MudBlazor.Icons.Material.Rounded.Star),
        new IconOption("flash", MudBlazor.Icons.Material.Rounded.FlashOn),
        new IconOption("heart", MudBlazor.Icons.Material.Rounded.Favorite),
        new IconOption("cafe", MudBlazor.Icons.Material.Rounded.LocalCafe),
    ];

    public static readonly string[] Colors = ["#0F766E", "#4F46E5", "#E11D48", "#059669", "#7C3AED", "#0284C7", "#EA580C", "#334155"];

    public static string PathFor(string? key) => All.FirstOrDefault(i => i.Key == key)?.Path ?? All[0].Path;
}