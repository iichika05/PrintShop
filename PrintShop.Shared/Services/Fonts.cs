namespace PrintShop.Services;

public static class Fonts
{
    public sealed record Option(string Key, string Name, string Stack);

    public static readonly Option[] All =
    [
        new Option("inter", "Inter (clean, default)", "'Inter','Segoe UI',Roboto,system-ui,sans-serif"),
        new Option("system", "System font", "system-ui,-apple-system,'Segoe UI',Roboto,'Helvetica Neue',sans-serif"),
        new Option("serif", "Classic serif", "Georgia,'Noto Serif','Times New Roman',serif"),
        new Option("condensed", "Condensed (fits more)", "'Roboto Condensed','Arial Narrow',sans-serif-condensed,sans-serif"),
        new Option("mono", "Monospace (numbers line up)", "ui-monospace,Consolas,'Roboto Mono','Droid Sans Mono',monospace"),
    ];

    public static Option Get(string? key) => All.FirstOrDefault(o => o.Key == key) ?? All[0];
}