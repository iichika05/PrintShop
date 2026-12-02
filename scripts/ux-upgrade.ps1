# ux-upgrade.ps1 - run from the folder that contains PrintShop.sln, with Visual Studio CLOSED
# optional:  .\ux-upgrade.ps1 -GitHubOwner iichika05 -GitHubRepo PrintShop
param([string]$GitHubOwner = "", [string]$GitHubRepo = "")
$ErrorActionPreference = "Stop"
$root   = $PSScriptRoot
$shared = Join-Path $root "PrintShop.Shared"
$maui   = Join-Path $root "PrintShop.Maui"
foreach ($d in $shared, $maui) { if (-not (Test-Path $d)) { throw "Folder not found: $d (put this script next to PrintShop.sln)" } }
if (-not (Test-Path "$shared\wwwroot\ps.css")) { throw "wwwroot\ps.css not found in PrintShop.Shared - run repair.ps1 first." }
if (Get-Process devenv -ErrorAction SilentlyContinue) { throw "Close Visual Studio first, then run this again." }
$skipped = New-Object System.Collections.Generic.List[string]

function Write-File($path, $text) {
    $dir = Split-Path $path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host ("  wrote   " + $path.Substring($root.Length + 1))
}
function Patch-Regex($path, $pattern, $replacement, $label, $skipIfContains) {
    if (-not (Test-Path $path)) { $script:skipped.Add("$label (file not found)"); return }
    $t = [System.IO.File]::ReadAllText($path)
    if ($skipIfContains -and $t.Contains($skipIfContains)) { Write-Host "  ok      $label (already done)"; return }
    $rx = New-Object System.Text.RegularExpressions.Regex($pattern, [System.Text.RegularExpressions.RegexOptions]::Singleline)
    if (-not $rx.IsMatch($t)) { $script:skipped.Add("$label (pattern not found - send me that file)"); return }
    $t = $rx.Replace($t, $replacement, 1)
    [System.IO.File]::WriteAllText($path, $t, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "  patched $label"
}

# ================= 1. services =================
Write-Host "`n[1/8] Services"
Write-File "$shared\Services\Fonts.cs" @'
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
'@

Write-File "$shared\Services\FormHelp.cs" @'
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
'@

Write-File "$shared\Services\ImportTools.cs" @'
using System.Globalization;
using Microsoft.EntityFrameworkCore;
using MiniExcelLibs;
using PrintShop.Data;

namespace PrintShop.Services;

public static class ImportTools
{
    /// <summary>A ready-to-fill Excel file with the exact sheet and column names the importer understands.</summary>
    public static byte[] BuildTemplate()
    {
        var materials = new List<Dictionary<string, object>>
        {
            new()
            {
                ["MATERIAL'S NAME"] = "A4 BOND PAPER 70GSM", ["CATEGORY"] = "BOND PAPER", ["TYPE"] = "PLAIN", ["SIZE"] = "A4",
                ["QTY"] = 500, ["PRICE"] = 163, ["BRAND"] = "HARD COPY", ["INITIAL STOCK"] = 500, ["USED STOCK"] = 0,
                ["WYP"] = "STORE", ["SUPPLIER LINK"] = ""
            }
        };
        var sales = new List<Dictionary<string, object>>
        {
            new()
            {
                ["NAME"] = "JUAN DELA CRUZ", ["ORDER"] = "DOCUMENT PRINT", ["QTY"] = 1, ["PRICE"] = 30, ["NP/P"] = "PAID",
                ["MOP"] = "CASH", ["DATE"] = DateTime.Today, ["SELLER"] = "RML", ["PRODUCT TYPE"] = "PHYSICAL PRODUCT", ["REMARK"] = ""
            }
        };
        var expenses = new List<Dictionary<string, object>>
        {
            new()
            {
                ["EXPENSE NAME"] = "PADDING GLUE", ["EXPENSE TYPE"] = "Supplies", ["QTY"] = 1, ["COST"] = 90, ["DATE"] = DateTime.Today,
                ["MOP"] = "CASH", ["PURCHASED BY"] = "RML", ["SUPPLIER"] = "SHOPEE", ["REMARK"] = ""
            }
        };

        using var ms = new MemoryStream();
        ms.SaveAs(new Dictionary<string, object>
        {
            ["LIST OF MATERIALS"] = materials,
            ["SALES"] = sales,
            ["EXPENSES"] = expenses
        });
        return ms.ToArray();
    }

    /// <summary>How many parsed rows are NEW (not already in the database).</summary>
    public static async Task<(int Materials, int Sales, int Expenses)> CountNewAsync(IDbContextFactory<AppDbContext> factory, ImportPreview p)
    {
        await using var db = await factory.CreateDbContextAsync();

        var names = (await db.Materials.AsNoTracking().Select(x => x.Name).ToListAsync())
            .Select(n => n.Trim().ToUpperInvariant()).ToHashSet();
        var nm = p.Materials.Count(x => names.Add(x.Name.Trim().ToUpperInvariant()));

        var salesRows = await db.Sales.AsNoTracking()
            .Select(x => new { x.Date, x.CustomerName, x.OrderName, x.Quantity, x.UnitPrice }).ToListAsync();
        var saleKeys = salesRows.Select(x => Key(x.Date, x.CustomerName, x.OrderName, x.Quantity, x.UnitPrice)).ToHashSet();
        var ns = p.Sales.Count(x => saleKeys.Add(Key(x.Date, x.CustomerName, x.OrderName, x.Quantity, x.UnitPrice)));

        var expRows = await db.Expenses.AsNoTracking()
            .Select(x => new { x.Date, x.Name, x.Quantity, x.UnitCost }).ToListAsync();
        var expKeys = expRows.Select(x => Key(x.Date, x.Name, "", x.Quantity, x.UnitCost)).ToHashSet();
        var ne = p.Expenses.Count(x => expKeys.Add(Key(x.Date, x.Name, "", x.Quantity, x.UnitCost)));

        return (nm, ns, ne);
    }

    private static string Key(DateTime d, string a, string b, int qty, decimal price) =>
        string.Join("|", d.ToString("yyyyMMdd", CultureInfo.InvariantCulture), a.Trim().ToUpperInvariant(),
            b.Trim().ToUpperInvariant(), qty, price.ToString("0.##", CultureInfo.InvariantCulture));
}
'@

Patch-Regex "$shared\Services\SettingsService.cs" '(public decimal DailyGoal \{ get; set; \} = 500;)' ('$1' + "`r`n    public string FontKey { get; set; } = `"inter`";`r`n    public int FontScale { get; set; } = 100;") "SettingsService: font settings" "FontKey"

# ================= 2. shared components =================
Write-Host "`n[2/8] Components"
Write-File "$shared\Components\Shared\AppIcon.razor" @'
@if (Boxed)
{
    <span class="ps-logo-box" style="width:@(Size)px;height:@(Size)px">@Glyph</span>
}
else
{
    @Glyph
}

@code {
    [Parameter] public bool Boxed { get; set; }
    [Parameter] public int Size { get; set; } = 40;

    private RenderFragment Glyph => @<svg viewBox="14 22 68 56" width="@(Boxed ? Size * 62 / 100 : Size)" height="@(Boxed ? Size * 62 / 100 : Size)" aria-hidden="true" fill="currentColor"><path d="M30 34h36v-8H30zM24 38h48a6 6 0 0 1 6 6v20H66v10H30V64H18V44a6 6 0 0 1 6-6zm12 22v8h24v-8z" /></svg>;
}
'@

Write-File "$shared\Components\Shared\Sheet.razor" @'
@if (Open)
{
    <div class="ps-backdrop" @onclick="Close"></div>
    <section class="ps-sheet" role="dialog" aria-label="@Title">
        <div class="ps-sheet-grip"></div>
        <div class="ps-sheet-title">@Title</div>
        @ChildContent
    </section>
}

@code {
    [Parameter] public bool Open { get; set; }
    [Parameter] public EventCallback<bool> OpenChanged { get; set; }
    [Parameter] public string Title { get; set; } = "";
    [Parameter] public RenderFragment? ChildContent { get; set; }

    private Task Close() => OpenChanged.InvokeAsync(false);
}
'@

Write-File "$shared\Components\Shared\FilterSelect.razor" @'
<MudSelect T="string" Value="Value" ValueChanged="Changed" ToStringFunc="Show" Variant="Variant.Outlined"
           Margin="Margin.Dense" Dense="true" Class="ps-sel" aria-label="@Label">
    <MudSelectItem T="string" Value="@("")">@AllLabel</MudSelectItem>
    @foreach (var item in Items)
    {
        <MudSelectItem T="string" Value="@item">@item</MudSelectItem>
    }
</MudSelect>

@code {
    [Parameter] public string Value { get; set; } = "";
    [Parameter] public EventCallback<string> ValueChanged { get; set; }
    [Parameter] public IEnumerable<string> Items { get; set; } = Array.Empty<string>();
    [Parameter] public string AllLabel { get; set; } = "All";
    [Parameter] public string Label { get; set; } = "";

    private string Show(string? v) => string.IsNullOrEmpty(v) ? AllLabel : v;
    private Task Changed(string? v) => ValueChanged.InvokeAsync(v ?? "");
}
'@

Write-File "$shared\Components\Shared\SuggestField.razor" @'
<MudAutocomplete T="string" Label="@Label" Value="Value" ValueChanged="Changed" SearchFunc="Search"
                 CoerceValue="true" ResetValueOnEmptyText="true" Clearable="true" MaxItems="8"
                 Variant="Variant.Outlined" Margin="Margin.Dense"
                 Error="@(ErrorText is not null)" ErrorText="@ErrorText" />

@code {
    [Parameter] public string Label { get; set; } = "";
    [Parameter] public string? Value { get; set; }
    [Parameter] public EventCallback<string?> ValueChanged { get; set; }
    [Parameter] public IEnumerable<string> Options { get; set; } = Array.Empty<string>();
    [Parameter] public string? ErrorText { get; set; }

    private Task Changed(string? v) => ValueChanged.InvokeAsync(v);

    private Task<IEnumerable<string>> Search(string? text, CancellationToken ct)
    {
        var q = (text ?? "").Trim();
        IEnumerable<string> result = q.Length == 0
            ? Options.Take(8)
            : Options.Where(o => o.Contains(q, StringComparison.OrdinalIgnoreCase)).Take(8);
        return Task.FromResult(result);
    }
}
'@

Write-File "$shared\Components\Shared\PeriodPicker.razor" @'
@using System.Globalization

<div class="ps-period">
    <MudSelect T="int" Value="Year" ValueChanged="OnYear" Variant="Variant.Outlined" Margin="Margin.Dense" Dense="true" Class="ps-sel" aria-label="Year">
        @foreach (var y in Years)
        {
            <MudSelectItem T="int" Value="@y">@y</MudSelectItem>
        }
    </MudSelect>
    @if (ShowMonth)
    {
        <MudSelect T="int" Value="Month" ValueChanged="OnMonth" ToStringFunc="MonthName" Variant="Variant.Outlined"
                   Margin="Margin.Dense" Dense="true" Class="ps-sel" aria-label="Month">
            <MudSelectItem T="int" Value="0">All months</MudSelectItem>
            @for (var i = 1; i <= 12; i++)
            {
                var m = i;
                <MudSelectItem T="int" Value="@m">@MonthName(m)</MudSelectItem>
            }
        </MudSelect>
    }
</div>

@code {
    [Parameter] public int Year { get; set; }
    [Parameter] public EventCallback<int> YearChanged { get; set; }
    [Parameter] public int Month { get; set; }
    [Parameter] public EventCallback<int> MonthChanged { get; set; }
    [Parameter] public bool ShowMonth { get; set; } = true;
    [Parameter] public IEnumerable<int>? AvailableYears { get; set; }

    private IEnumerable<int> Years => (AvailableYears ?? Enumerable.Empty<int>())
        .Append(DateTime.Today.Year).Append(Year).Distinct().OrderByDescending(y => y);

    private static string MonthName(int m) => m == 0 ? "All months" : CultureInfo.InvariantCulture.DateTimeFormat.GetMonthName(m);

    private Task OnYear(int y) => YearChanged.InvokeAsync(y);
    private Task OnMonth(int m) => MonthChanged.InvokeAsync(m);
}
'@

Write-File "$shared\Components\Shared\OnboardingCard.razor" @'
@inject IDbContextFactory<AppDbContext> Factory

@if (_empty)
{
    <div class="ps-card ps-onboard">
        <AppIcon Boxed="true" Size="52" />
        <div class="grow">
            <b>Welcome to PrintShop</b>
            <div class="ps-cell-sub">Your records are empty. Bring in your existing spreadsheet, or start with your first sale.</div>
        </div>
        <div class="ps-onboard-actions">
            <MudButton Href="/import" Variant="Variant.Filled" Color="Color.Primary" StartIcon="@Icons.Material.Rounded.CloudUpload">Import Excel</MudButton>
            <MudButton Href="/sales?new=1" Variant="Variant.Outlined" Color="Color.Primary">First sale</MudButton>
        </div>
    </div>
}

@code {
    private bool _empty;

    protected override async Task OnInitializedAsync()
    {
        await using var db = await Factory.CreateDbContextAsync();
        _empty = !await db.Sales.AnyAsync() && !await db.Expenses.AnyAsync() && !await db.Materials.AnyAsync();
    }
}
'@

# ================= 3. layout =================
Write-Host "`n[3/8] Layout and navigation"
Write-File "$shared\Components\Layout\MainLayout.razor" @'
@inherits LayoutComponentBase
@implements IDisposable
@using System.Globalization
@inject SettingsService Prefs
@inject AlertsService Alerts
@inject UpdateService Updates
@inject IPlatformService Platform
@inject NavigationManager Nav
@inject IJSRuntime JS

<MudThemeProvider Theme="_theme" IsDarkMode="Prefs.Current.DarkMode" />
<MudPopoverProvider />
<MudDialogProvider />
<MudSnackbarProvider />
<style>@ThemeCss</style>

<div class="@ShellClass" style="--ps-radius:@(Prefs.Current.Radius)px" data-compact="@(Prefs.Current.Compact ? "true" : "false")">

    <aside class="ps-sb ps-noprint">
        <a class="ps-sb-brand" href="/">
            <AppIcon Boxed="true" Size="40" />
            <span class="ps-sb-name"><b>@Prefs.Current.BusinessName</b><small>Print shop manager</small></span>
        </a>

        <nav class="ps-sb-nav" aria-label="Main">
            @foreach (var section in Sections)
            {
                <span class="ps-sb-label">@section.Title</span>
                @foreach (var item in section.Items)
                {
                    <NavLink class="ps-nl" href="@item.Href" Match="@item.Match" title="@item.Title">
                        <span class="ps-nl-ico"><MudIcon Icon="@item.Icon" Size="Size.Small" /></span>
                        <span class="ps-nl-text">@item.Title</span>
                        @if (Badge(item) > 0)
                        {
                            <span class="ps-nl-badge">@Badge(item)</span>
                        }
                    </NavLink>
                }
            }
        </nav>

        <div class="ps-sb-today">
            <span class="ps-sb-today-label">Today</span>
            <b class="ps-sb-today-amt">@Prefs.Money(_alerts.TodaySales)</b>
            <div class="ps-sb-prog"><i style="width:@(GoalPct)%"></i></div>
            <span class="ps-sb-today-sub">@_alerts.TodayOrders order(s) &middot; goal @Prefs.Money(Prefs.Current.DailyGoal)</span>
        </div>

        <button type="button" class="ps-sb-collapse" @onclick="ToggleCollapse" title="Collapse sidebar">
            <MudIcon Icon="@(_collapsed ? Icons.Material.Rounded.ChevronRight : Icons.Material.Rounded.ChevronLeft)" Size="Size.Small" />
            <span class="ps-sb-collapse-text">Collapse</span>
        </button>
    </aside>

    <div class="ps-main">

        <header class="ps-hdr ps-noprint">
            <a class="ps-hdr-brand" href="/"><AppIcon Boxed="true" Size="34" /></a>
            <div class="ps-hdr-title">
                <b>@CurrentTitle</b>
                <span>@DateTime.Now.ToString("ddd, MMM d")</span>
            </div>
            <span class="ps-spacer"></span>

            <MudMenu AnchorOrigin="Origin.BottomRight" TransformOrigin="Origin.TopRight" Dense="true" Class="ps-hide-phone">
                <ActivatorContent>
                    <span class="ps-qa"><MudIcon Icon="@Icons.Material.Rounded.Add" Size="Size.Small" /><span>New</span></span>
                </ActivatorContent>
                <ChildContent>
                    @foreach (var q in Quick)
                    {
                        <MudMenuItem Href="@q.Href" Icon="@q.Icon">@q.Title</MudMenuItem>
                    }
                </ChildContent>
            </MudMenu>

            <MudMenu AnchorOrigin="Origin.BottomRight" TransformOrigin="Origin.TopRight" Dense="true">
                <ActivatorContent>
                    <span class="ps-iconbtn" aria-label="Alerts">
                        <MudIcon Icon="@Icons.Material.Rounded.Notifications" />
                        @if (BellCount > 0)
                        {
                            <span class="ps-bell-dot">@(BellCount > 9 ? "9+" : BellCount.ToString())</span>
                        }
                    </span>
                </ActivatorContent>
                <ChildContent>
                    @if (BellCount == 0)
                    {
                        <MudMenuItem Disabled="true">All clear - nothing needs attention</MudMenuItem>
                    }
                    @if (_alerts.OutOfStock > 0)
                    {
                        <MudMenuItem Href="/inventory" Icon="@Icons.Material.Rounded.Block">@_alerts.OutOfStock material(s) out of stock</MudMenuItem>
                    }
                    @if (_alerts.LowStock > 0)
                    {
                        <MudMenuItem Href="/inventory" Icon="@Icons.Material.Rounded.Warning">@_alerts.LowStock material(s) running low</MudMenuItem>
                    }
                    @if (_alerts.UnpaidCount > 0)
                    {
                        <MudMenuItem Href="/sales" Icon="@Icons.Material.Rounded.Schedule">@_alerts.UnpaidCount unpaid order(s) &middot; @Prefs.Money(_alerts.UnpaidAmount)</MudMenuItem>
                    }
                    @if (Updates.Available is not null)
                    {
                        <MudMenuItem Href="/settings?tab=about" Icon="@Icons.Material.Rounded.SystemUpdate">Update @Updates.Available.Version available</MudMenuItem>
                    }
                </ChildContent>
            </MudMenu>

            <MudIconButton Icon="@(Prefs.Current.DarkMode ? Icons.Material.Rounded.LightMode : Icons.Material.Rounded.DarkMode)"
                           OnClick="ToggleDark" aria-label="Toggle dark mode" />
            <a class="ps-avatar ps-hide-phone" href="/settings" title="Settings">@Initial</a>
        </header>

        <main class="ps-content">
            <ErrorBoundary @ref="_boundary">
                <ChildContent>@Body</ChildContent>
                <ErrorContent Context="ex">
                    <div class="ps-empty">
                        <MudIcon Icon="@Icons.Material.Rounded.ErrorOutline" Size="Size.Large" />
                        <b>Something went wrong on this screen</b>
                        <span class="ps-cell-sub">@ex.Message</span>
                        <MudButton Variant="Variant.Filled" Color="Color.Primary" OnClick="Recover">Try again</MudButton>
                    </div>
                </ErrorContent>
            </ErrorBoundary>
        </main>
    </div>

    @* ---------- phone: fixed bottom navigation ---------- *@
    <nav class="ps-bnav ps-noprint" aria-label="Primary">
        @foreach (var item in BottomItems)
        {
            <NavLink class="ps-bn" href="@item.Href" Match="@item.Match">
                <MudIcon Icon="@item.Icon" />
                <span>@item.Title</span>
                @if (Badge(item) > 0)
                {
                    <i class="ps-bn-dot"></i>
                }
            </NavLink>
        }
        <button type="button" class="@(MoreActive is null ? "ps-bn" : "ps-bn active")" @onclick="OpenMore" aria-label="More">
            <MudIcon Icon="@(MoreActive?.Icon ?? Icons.Material.Rounded.GridView)" />
            <span>@(MoreActive?.Title ?? "More")</span>
        </button>
    </nav>

    <button type="button" class="ps-fab ps-noprint" @onclick="OpenQuick" aria-label="Quick add">
        <MudIcon Icon="@Icons.Material.Rounded.Add" />
    </button>

    <Sheet @bind-Open="_moreOpen" Title="More">
        <div class="ps-sheet-grid">
            @foreach (var item in MoreItems)
            {
                <a class="ps-tile" href="@item.Href" @onclick="CloseSheets">
                    <span class="ps-tile-ico"><MudIcon Icon="@item.Icon" /></span>
                    <span>@item.Title</span>
                </a>
            }
        </div>
    </Sheet>

    <Sheet @bind-Open="_quickOpen" Title="Quick add">
        <div class="ps-sheet-grid">
            @foreach (var q in Quick)
            {
                <a class="ps-tile" href="@q.Href" @onclick="CloseSheets">
                    <span class="ps-tile-ico"><MudIcon Icon="@q.Icon" /></span>
                    <span>@q.Title</span>
                </a>
            }
        </div>
    </Sheet>
</div>

<div id="blazor-error-ui" data-nosnippet>
    An unhandled error has occurred.
    <a href="." class="reload">Reload</a>
    <span class="dismiss">x</span>
</div>

@code {
    private sealed record NavItem(string Title, string Href, string Icon, NavLinkMatch Match = NavLinkMatch.Prefix);
    private sealed record Section(string Title, NavItem[] Items);

    private static readonly Section[] Sections =
    [
        new Section("Overview",
        [
            new NavItem("Dashboard", "/", Icons.Material.Rounded.Dashboard, NavLinkMatch.All),
            new NavItem("Reports", "/reports", Icons.Material.Rounded.Assessment),
        ]),
        new Section("Operations",
        [
            new NavItem("Sales", "/sales", Icons.Material.Rounded.Payments),
            new NavItem("Expenses", "/expenses", Icons.Material.Rounded.ReceiptLong),
            new NavItem("Inventory", "/inventory", Icons.Material.Rounded.Inventory2),
        ]),
        new Section("Tools",
        [
            new NavItem("Price List", "/prices", Icons.Material.Rounded.Sell),
            new NavItem("Costing", "/costing", Icons.Material.Rounded.Calculate),
            new NavItem("Import", "/import", Icons.Material.Rounded.CloudUpload),
            new NavItem("Settings", "/settings", Icons.Material.Rounded.Settings),
        ]),
    ];

    private static readonly NavItem[] BottomItems =
    [
        new NavItem("Home", "/", Icons.Material.Rounded.Dashboard, NavLinkMatch.All),
        new NavItem("Sales", "/sales", Icons.Material.Rounded.Payments),
        new NavItem("Expenses", "/expenses", Icons.Material.Rounded.ReceiptLong),
        new NavItem("Stock", "/inventory", Icons.Material.Rounded.Inventory2),
    ];

    private static readonly NavItem[] Quick =
    [
        new NavItem("New sale", "/sales?new=1", Icons.Material.Rounded.Payments),
        new NavItem("New expense", "/expenses?new=1", Icons.Material.Rounded.ReceiptLong),
        new NavItem("New material", "/inventory?new=1", Icons.Material.Rounded.Inventory2),
        new NavItem("New costing", "/costing/0", Icons.Material.Rounded.Calculate),
    ];

    private static IEnumerable<NavItem> AllItems => Sections.SelectMany(s => s.Items);
    private static NavItem[] MoreItems =>
        AllItems.Where(i => i.Href is not ("/" or "/sales" or "/expenses" or "/inventory")).ToArray();

    private MudTheme _theme = new();
    private AlertSummary _alerts = new(0, 0, 0, 0, 0, 0);
    private ErrorBoundary? _boundary;
    private bool _collapsed, _moreOpen, _quickOpen;

    private string ShellClass => _collapsed ? "ps-shell is-collapsed" : "ps-shell";
    private string Initial => string.IsNullOrWhiteSpace(Prefs.Current.BusinessName) ? "P" : Prefs.Current.BusinessName.Trim()[..1].ToUpperInvariant();
    private int BellCount => _alerts.Total + (Updates.Available is null ? 0 : 1);

    private MarkupString ThemeCss
    {
        get
        {
            var p = Prefs.Current;
            var scale = (Math.Clamp(p.FontScale, 85, 140) / 100.0).ToString("0.###", CultureInfo.InvariantCulture);
            return new MarkupString(":root{--ps-font:" + Fonts.Get(p.FontKey).Stack + ";--ps-scale:" + scale + "}");
        }
    }

    private int GoalPct
    {
        get
        {
            var goal = Prefs.Current.DailyGoal;
            return goal <= 0 ? 0 : (int)Math.Min(100m, Math.Round(_alerts.TodaySales / goal * 100m));
        }
    }

    private int Badge(NavItem i) => i.Href switch
    {
        "/inventory" => _alerts.LowStock + _alerts.OutOfStock,
        "/sales" => _alerts.UnpaidCount,
        _ => 0
    };

    private string CurrentPath => "/" + Nav.ToBaseRelativePath(Nav.Uri).Split('?', '#')[0].Trim('/');

    private NavItem? ItemFor(IEnumerable<NavItem> items)
    {
        var path = CurrentPath;
        return items.FirstOrDefault(i => i.Href != "/" &&
            (path.Equals(i.Href, StringComparison.OrdinalIgnoreCase) ||
             path.StartsWith(i.Href + "/", StringComparison.OrdinalIgnoreCase)));
    }

    private NavItem? MoreActive => ItemFor(MoreItems);
    private string CurrentTitle => ItemFor(AllItems)?.Title ?? (CurrentPath == "/" ? "Dashboard" : Prefs.Current.BusinessName);

    protected override async Task OnInitializedAsync()
    {
        await Prefs.EnsureLoadedAsync();
        _theme = BuildTheme();
        Prefs.Changed += OnPrefsChanged;
        Nav.LocationChanged += OnLocationChanged;
        await RefreshAlertsAsync();
        if (Platform.IsNative) _ = CheckUpdateQuietlyAsync();
    }

    private void OnPrefsChanged() => _ = InvokeAsync(() =>
    {
        _theme = BuildTheme();
        StateHasChanged();
    });

    private void OnLocationChanged(object? sender, LocationChangedEventArgs e) => _ = InvokeAsync(async () =>
    {
        _moreOpen = false;
        _quickOpen = false;
        _boundary?.Recover();
        await RefreshAlertsAsync();
        try { await JS.InvokeVoidAsync("psScrollTop"); } catch (Exception) { }
    });

    private async Task RefreshAlertsAsync()
    {
        try { _alerts = await Alerts.GetAsync(); }
        catch (Exception) { /* the bell is optional; never break a page because of it */ }
        StateHasChanged();
    }

    private async Task CheckUpdateQuietlyAsync()
    {
        try { await Updates.CheckAsync(); }
        catch (Exception) { /* offline or no release yet */ }
        await InvokeAsync(StateHasChanged);
    }

    private void ToggleCollapse() => _collapsed = !_collapsed;
    private Task ToggleDark() => Prefs.UpdateAsync(p => p.DarkMode = !p.DarkMode);
    private void Recover() => _boundary?.Recover();
    private void OpenMore() { _quickOpen = false; _moreOpen = true; }
    private void OpenQuick() { _moreOpen = false; _quickOpen = true; }
    private void CloseSheets() { _moreOpen = false; _quickOpen = false; }

    private MudTheme BuildTheme()
    {
        var p = Prefs.Current;
        return new MudTheme
        {
            PaletteLight = new PaletteLight
            {
                Primary = p.Primary,
                Secondary = p.Secondary,
                Background = "#F3F5F7",
                Surface = "#FFFFFF",
                AppbarBackground = "#FFFFFF",
                DrawerBackground = "#FFFFFF",
                TextPrimary = "#111827",
                TextSecondary = "#6B7280",
                LinesDefault = "#E5E7EB",
                TableLines = "#E5E7EB",
                Success = "#16A34A",
                Warning = "#F59E0B",
                Error = "#DC2626",
                Info = "#0284C7"
            },
            PaletteDark = new PaletteDark
            {
                Primary = p.Primary,
                Secondary = p.Secondary,
                Background = "#0B1115",
                Surface = "#121A20",
                AppbarBackground = "#121A20",
                DrawerBackground = "#121A20",
                TextPrimary = "#E5E7EB",
                TextSecondary = "#9CA3AF",
                LinesDefault = "#223039",
                TableLines = "#223039",
                Success = "#22C55E",
                Warning = "#FBBF24",
                Error = "#F87171",
                Info = "#38BDF8"
            },
            LayoutProperties = new LayoutProperties { DefaultBorderRadius = p.Radius + "px" }
        };
    }

    public void Dispose()
    {
        Prefs.Changed -= OnPrefsChanged;
        Nav.LocationChanged -= OnLocationChanged;
    }
}
'@

# ================= 4. dialogs =================
Write-Host "`n[4/8] Dialogs (all Mud controls)"
Write-File "$shared\Components\Dialogs\SaleDialog.razor" @'
@inject IDbContextFactory<AppDbContext> Factory
@inject LookupService Lookups
@inject SettingsService Prefs
@inject ISnackbar Snackbar

<MudDialog>
    <DialogContent>
        <MudGrid Spacing="2">
            <MudItem xs="12">
                <MudSelect T="int" Value="_pickId" ValueChanged="OnPick" ToStringFunc="PickText" Label="Quick pick from price list"
                           Variant="Variant.Outlined" Margin="Margin.Dense" Dense="true">
                    <MudSelectItem T="int" Value="0">Choose a service (optional)</MudSelectItem>
                    @foreach (var p in _prices)
                    {
                        <MudSelectItem T="int" Value="@p.Id">@p.Category &middot; @p.Label() &middot; @Cur(p.Price)</MudSelectItem>
                    }
                </MudSelect>
            </MudItem>

            <MudItem xs="12" sm="6"><SuggestField Label="Customer (blank = WALK-IN)" @bind-Value="_m.CustomerName" Options="_customers" /></MudItem>
            <MudItem xs="12" sm="6"><SuggestField Label="Order" @bind-Value="_m.OrderName" Options="_orders" ErrorText="@_orderError" /></MudItem>

            <MudItem xs="6">
                <MudNumericField T="int" @bind-Value="_m.Quantity" Label="Quantity" Variant="Variant.Outlined" Margin="Margin.Dense"
                                 Immediate="true" Min="1" Error="@(_qtyError is not null)" ErrorText="@_qtyError" />
            </MudItem>
            <MudItem xs="6">
                <MudNumericField T="decimal" @bind-Value="_m.UnitPrice" Label="Price each" Variant="Variant.Outlined" Margin="Margin.Dense"
                                 Immediate="true" Adornment="Adornment.Start" AdornmentText="@Prefs.Current.Currency"
                                 Error="@(_priceError is not null)" ErrorText="@_priceError" />
            </MudItem>

            <MudItem xs="12"><div class="ps-total"><span>Total</span><span>@Cur(_m.Quantity * _m.UnitPrice)</span></div></MudItem>

            <MudItem xs="12" sm="6">
                <div class="ps-seg-group is-full">
                    <button type="button" class="@(_m.Status == PaymentStatus.Paid ? "ps-seg is-on" : "ps-seg")" @onclick="@(() => SetStatus(PaymentStatus.Paid))">Paid</button>
                    <button type="button" class="@(_m.Status == PaymentStatus.NotPaid ? "ps-seg is-on" : "ps-seg")" @onclick="@(() => SetStatus(PaymentStatus.NotPaid))">Not paid</button>
                </div>
            </MudItem>
            <MudItem xs="12" sm="6">
                <MudDatePicker Label="Date" @bind-Date="DateValue" Variant="Variant.Outlined" Margin="Margin.Dense" Editable="true" DateFormat="dd MMM yyyy" />
            </MudItem>

            <MudItem xs="6" sm="4">
                <MudSelect T="string" @bind-Value="_m.PaymentMode" Label="Payment mode" Variant="Variant.Outlined" Margin="Margin.Dense" Dense="true">
                    <MudSelectItem T="string" Value="@("")">-</MudSelectItem>
                    @foreach (var v in _modes) { <MudSelectItem T="string" Value="@v">@v</MudSelectItem> }
                </MudSelect>
            </MudItem>
            <MudItem xs="6" sm="4">
                <MudSelect T="string" @bind-Value="_m.Seller" Label="Seller" Variant="Variant.Outlined" Margin="Margin.Dense" Dense="true">
                    <MudSelectItem T="string" Value="@("")">-</MudSelectItem>
                    @foreach (var v in _sellers) { <MudSelectItem T="string" Value="@v">@v</MudSelectItem> }
                </MudSelect>
            </MudItem>
            <MudItem xs="12" sm="4">
                <MudSelect T="string" @bind-Value="_m.ProductType" Label="Product type" Variant="Variant.Outlined" Margin="Margin.Dense" Dense="true">
                    <MudSelectItem T="string" Value="@("")">-</MudSelectItem>
                    @foreach (var v in _types) { <MudSelectItem T="string" Value="@v">@v</MudSelectItem> }
                </MudSelect>
            </MudItem>

            <MudItem xs="12">
                <MudTextField T="string" @bind-Value="_m.Remark" Label="Remark" Variant="Variant.Outlined" Margin="Margin.Dense" Lines="2" MaxLength="500" />
            </MudItem>
        </MudGrid>
    </DialogContent>
    <DialogActions>
        <MudButton OnClick="Cancel">Cancel</MudButton>
        @if (_m.Id == 0)
        {
            <MudButton OnClick="@(() => SaveAsync(true))">Save &amp; new</MudButton>
        }
        <MudButton Color="Color.Primary" Variant="Variant.Filled" OnClick="@(() => SaveAsync(false))">Save</MudButton>
    </DialogActions>
</MudDialog>

@code {
    [CascadingParameter] public IMudDialogInstance MudDialog { get; set; } = default!;
    [Parameter] public Sale? Source { get; set; }

    private Sale _m = new();
    private List<ServicePrice> _prices = new();
    private List<string> _customers = new(), _orders = new(), _modes = new(), _sellers = new(), _types = new();
    private int _pickId;
    private string? _orderError, _qtyError, _priceError;

    private DateTime? DateValue
    {
        get => _m.Date;
        set => _m.Date = (value ?? DateTime.Today).Date;
    }

    protected override async Task OnInitializedAsync()
    {
        await Prefs.EnsureLoadedAsync();
        var modes = await Lookups.ValuesAsync(LookupGroups.PaymentMode);
        var sellers = await Lookups.ValuesAsync(LookupGroups.Seller);
        var types = await Lookups.ValuesAsync(LookupGroups.ProductType);

        if (Source is not null)
        {
            _m = new Sale { Id = Source.Id };
            Copy(Source, _m);
        }
        else
        {
            _m.PaymentMode = modes.FirstOrDefault();
            _m.Seller = sellers.FirstOrDefault();
            _m.ProductType = types.FirstOrDefault();
        }

        _modes = FormHelp.With(modes, _m.PaymentMode);
        _sellers = FormHelp.With(sellers, _m.Seller);
        _types = FormHelp.With(types, _m.ProductType);

        await using var db = await Factory.CreateDbContextAsync();
        _prices = await db.ServicePrices.AsNoTracking().Where(p => p.IsActive).OrderBy(p => p.SortOrder).ThenBy(p => p.Name).ToListAsync();

        var recent = await db.Sales.AsNoTracking().OrderByDescending(s => s.Date).ThenByDescending(s => s.Id).Take(400)
            .Select(s => new { s.CustomerName, s.OrderName }).ToListAsync();

        _customers = recent.Select(r => r.CustomerName).Where(c => c != "WALK-IN").Distinct(StringComparer.OrdinalIgnoreCase).Take(100).ToList();
        _orders = _prices.Select(p => p.Label()).Concat(recent.Select(r => r.OrderName)).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
    }

    private string PickText(int id) => id == 0 ? "Choose a service (optional)" : _prices.FirstOrDefault(x => x.Id == id)?.Label() ?? "";

    private void OnPick(int id)
    {
        var p = _prices.FirstOrDefault(x => x.Id == id);
        _pickId = 0;
        if (p is null) return;
        _m.OrderName = p.Label();
        _m.UnitPrice = p.Price;
        if (_m.Quantity < 1) _m.Quantity = 1;
    }

    private void SetStatus(PaymentStatus s) => _m.Status = s;

    private bool Validate()
    {
        _orderError = string.IsNullOrWhiteSpace(_m.OrderName) ? "What was ordered?" : null;
        _qtyError = _m.Quantity < 1 ? "At least 1" : null;
        _priceError = _m.UnitPrice < 0 ? "Cannot be negative" : null;
        return _orderError is null && _qtyError is null && _priceError is null;
    }

    private async Task SaveAsync(bool again)
    {
        if (!Validate()) return;
        var isNew = _m.Id == 0;
        try
        {
            await using var db = await Factory.CreateDbContextAsync();
            Sale entity;
            if (isNew) { entity = new Sale(); db.Sales.Add(entity); }
            else
            {
                var found = await db.Sales.FindAsync(_m.Id);
                if (found is null) { Snackbar.Add("This sale no longer exists.", Severity.Error); MudDialog.Cancel(); return; }
                entity = found;
            }
            Copy(_m, entity);
            await db.SaveChangesAsync();
            Snackbar.Add(isNew ? "Sale recorded" : "Sale updated", Severity.Success);
            MudDialog.Close(DialogResult.Ok(again ? "again" : "saved"));
        }
        catch (DbUpdateException ex)
        {
            Snackbar.Add("Could not save: " + ex.GetBaseException().Message, Severity.Error);
        }
    }

    private void Cancel() => MudDialog.Cancel();
    private string Cur(decimal d) => FormHelp.Cur(Prefs.Current.Currency, d);

    private static void Copy(Sale s, Sale d)
    {
        d.CustomerName = string.IsNullOrWhiteSpace(s.CustomerName) ? "WALK-IN" : s.CustomerName.Trim();
        d.OrderName = (s.OrderName ?? "").Trim();
        d.Quantity = s.Quantity;
        d.UnitPrice = s.UnitPrice;
        d.Status = s.Status;
        d.PaymentMode = FormHelp.N(s.PaymentMode);
        d.Date = s.Date.Date;
        d.Seller = FormHelp.N(s.Seller);
        d.ProductType = FormHelp.N(s.ProductType);
        d.Remark = FormHelp.N(s.Remark);
    }
}
'@

Write-File "$shared\Components\Dialogs\ExpenseDialog.razor" @'
@inject IDbContextFactory<AppDbContext> Factory
@inject LookupService Lookups
@inject SettingsService Prefs
@inject ISnackbar Snackbar

<MudDialog>
    <DialogContent>
        <MudGrid Spacing="2">
            <MudItem xs="12">
                <SuggestField Label="What did you buy?" Value="_m.Name" ValueChanged="OnNameChanged" Options="_names" ErrorText="@_nameError" />
            </MudItem>

            <MudItem xs="12" sm="6">
                <MudSelect T="string" @bind-Value="_m.ExpenseType" Label="Expense type" Variant="Variant.Outlined" Margin="Margin.Dense" Dense="true">
                    <MudSelectItem T="string" Value="@("")">-</MudSelectItem>
                    @foreach (var v in _expenseTypes) { <MudSelectItem T="string" Value="@v">@v</MudSelectItem> }
                </MudSelect>
            </MudItem>
            <MudItem xs="12" sm="6">
                <MudDatePicker Label="Date" @bind-Date="DateValue" Variant="Variant.Outlined" Margin="Margin.Dense" Editable="true" DateFormat="dd MMM yyyy" />
            </MudItem>

            <MudItem xs="6">
                <MudNumericField T="int" @bind-Value="_m.Quantity" Label="Quantity" Variant="Variant.Outlined" Margin="Margin.Dense"
                                 Immediate="true" Min="1" Error="@(_qtyError is not null)" ErrorText="@_qtyError" />
            </MudItem>
            <MudItem xs="6">
                <MudNumericField T="decimal" @bind-Value="_m.UnitCost" Label="Cost each" Variant="Variant.Outlined" Margin="Margin.Dense"
                                 Immediate="true" Adornment="Adornment.Start" AdornmentText="@Prefs.Current.Currency"
                                 Error="@(_costError is not null)" ErrorText="@_costError" />
            </MudItem>

            <MudItem xs="12"><div class="ps-total"><span>Total</span><span>@Cur(_m.Quantity * _m.UnitCost)</span></div></MudItem>

            @if (_m.Id == 0 && _match is not null)
            {
                <MudItem xs="12">
                    <div class="ps-hint">
                        <MudCheckBox T="bool" @bind-Value="_restock" Color="Color.Primary"
                                     Label="@($"Add {Num(_m.Quantity * _match.PackQty)} pcs to {_match.Name} stock in Inventory")" />
                    </div>
                </MudItem>
            }

            <MudItem xs="6" sm="4">
                <MudSelect T="string" @bind-Value="_m.PaymentMode" Label="Payment mode" Variant="Variant.Outlined" Margin="Margin.Dense" Dense="true">
                    <MudSelectItem T="string" Value="@("")">-</MudSelectItem>
                    @foreach (var v in _modes) { <MudSelectItem T="string" Value="@v">@v</MudSelectItem> }
                </MudSelect>
            </MudItem>
            <MudItem xs="6" sm="4">
                <MudSelect T="string" @bind-Value="_m.PurchasedBy" Label="Purchased by" Variant="Variant.Outlined" Margin="Margin.Dense" Dense="true">
                    <MudSelectItem T="string" Value="@("")">-</MudSelectItem>
                    @foreach (var v in _buyers) { <MudSelectItem T="string" Value="@v">@v</MudSelectItem> }
                </MudSelect>
            </MudItem>
            <MudItem xs="12" sm="4"><SuggestField Label="Supplier" @bind-Value="_m.Supplier" Options="_suppliers" /></MudItem>

            <MudItem xs="12">
                <MudTextField T="string" @bind-Value="_m.Remark" Label="Remark" Variant="Variant.Outlined" Margin="Margin.Dense" Lines="2" MaxLength="500" />
            </MudItem>
        </MudGrid>
    </DialogContent>
    <DialogActions>
        <MudButton OnClick="Cancel">Cancel</MudButton>
        @if (_m.Id == 0)
        {
            <MudButton OnClick="@(() => SaveAsync(true))">Save &amp; new</MudButton>
        }
        <MudButton Color="Color.Primary" Variant="Variant.Filled" OnClick="@(() => SaveAsync(false))">Save</MudButton>
    </DialogActions>
</MudDialog>

@code {
    [CascadingParameter] public IMudDialogInstance MudDialog { get; set; } = default!;
    [Parameter] public Expense? Source { get; set; }

    private sealed record MatInfo(int Id, string Name, decimal PackQty);

    private Expense _m = new();
    private List<MatInfo> _materials = new();
    private MatInfo? _match;
    private bool _restock;
    private List<string> _names = new(), _suppliers = new(), _expenseTypes = new(), _modes = new(), _buyers = new();
    private string? _nameError, _qtyError, _costError;

    private DateTime? DateValue
    {
        get => _m.Date;
        set => _m.Date = (value ?? DateTime.Today).Date;
    }

    protected override async Task OnInitializedAsync()
    {
        await Prefs.EnsureLoadedAsync();
        var types = await Lookups.ValuesAsync(LookupGroups.ExpenseType);
        var modes = await Lookups.ValuesAsync(LookupGroups.PaymentMode);
        var buyers = await Lookups.ValuesAsync(LookupGroups.Seller);

        if (Source is not null)
        {
            _m = new Expense { Id = Source.Id };
            Copy(Source, _m);
        }
        else
        {
            _m.ExpenseType = types.FirstOrDefault();
            _m.PaymentMode = modes.FirstOrDefault();
            _m.PurchasedBy = buyers.FirstOrDefault();
        }

        _expenseTypes = FormHelp.With(types, _m.ExpenseType);
        _modes = FormHelp.With(modes, _m.PaymentMode);
        _buyers = FormHelp.With(buyers, _m.PurchasedBy);

        await using var db = await Factory.CreateDbContextAsync();
        var mats = await db.Materials.AsNoTracking().Select(x => new { x.Id, x.Name, x.PackQty }).ToListAsync();
        _materials = mats.Select(x => new MatInfo(x.Id, x.Name, x.PackQty)).ToList();

        var past = await db.Expenses.AsNoTracking().OrderByDescending(x => x.Date).ThenByDescending(x => x.Id).Take(400)
            .Select(x => new { x.Name, x.Supplier }).ToListAsync();

        _names = _materials.Select(x => x.Name).Concat(past.Select(x => x.Name)).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        var stores = await Lookups.ValuesAsync(LookupGroups.PurchasedFrom);
        _suppliers = FormHelp.Merge(stores, past.Select(x => x.Supplier));
    }

    private void OnNameChanged(string? value)
    {
        _m.Name = value ?? "";
        var typed = _m.Name.Trim();
        _match = typed.Length == 0 ? null : _materials.FirstOrDefault(x => string.Equals(x.Name, typed, StringComparison.OrdinalIgnoreCase));
        _restock = _match is not null;
    }

    private bool Validate()
    {
        _nameError = string.IsNullOrWhiteSpace(_m.Name) ? "What did you buy?" : null;
        _qtyError = _m.Quantity < 1 ? "At least 1" : null;
        _costError = _m.UnitCost < 0 ? "Cannot be negative" : null;
        return _nameError is null && _qtyError is null && _costError is null;
    }

    private async Task SaveAsync(bool again)
    {
        if (!Validate()) return;
        var isNew = _m.Id == 0;
        try
        {
            await using var db = await Factory.CreateDbContextAsync();
            Expense entity;
            if (isNew) { entity = new Expense(); db.Expenses.Add(entity); }
            else
            {
                var found = await db.Expenses.FindAsync(_m.Id);
                if (found is null) { Snackbar.Add("This expense no longer exists.", Severity.Error); MudDialog.Cancel(); return; }
                entity = found;
            }
            Copy(_m, entity);

            var restocked = false;
            if (isNew && _restock && _match is not null)
            {
                var material = await db.Materials.FindAsync(_match.Id);
                if (material is not null) { material.InitialStock += entity.Quantity * material.PackQty; restocked = true; }
            }

            await db.SaveChangesAsync();
            Snackbar.Add(isNew ? (restocked ? "Expense saved - stock updated" : "Expense saved") : "Expense updated", Severity.Success);
            MudDialog.Close(DialogResult.Ok(again ? "again" : "saved"));
        }
        catch (DbUpdateException ex)
        {
            Snackbar.Add("Could not save: " + ex.GetBaseException().Message, Severity.Error);
        }
    }

    private void Cancel() => MudDialog.Cancel();
    private string Cur(decimal d) => FormHelp.Cur(Prefs.Current.Currency, d);
    private static string Num(decimal d) => d.ToString("0.##", System.Globalization.CultureInfo.InvariantCulture);

    private static void Copy(Expense s, Expense d)
    {
        d.Name = (s.Name ?? "").Trim();
        d.ExpenseType = FormHelp.N(s.ExpenseType);
        d.Quantity = s.Quantity;
        d.UnitCost = s.UnitCost;
        d.Date = s.Date.Date;
        d.PaymentMode = FormHelp.N(s.PaymentMode);
        d.PurchasedBy = FormHelp.N(s.PurchasedBy);
        d.Supplier = FormHelp.N(s.Supplier);
        d.Remark = FormHelp.N(s.Remark);
    }
}
'@

Write-File "$shared\Components\Dialogs\MaterialDialog.razor" @'
@inject IDbContextFactory<AppDbContext> Factory
@inject LookupService Lookups
@inject SettingsService Prefs
@inject ISnackbar Snackbar

<MudDialog>
    <DialogContent>
        <MudGrid Spacing="2">
            <MudItem xs="12">
                <MudTextField T="string" @bind-Value="_m.Name" Label="Material name" Variant="Variant.Outlined" Margin="Margin.Dense"
                              MaxLength="200" Immediate="true" Error="@(_nameError is not null)" ErrorText="@_nameError" />
            </MudItem>
            <MudItem xs="12" sm="6"><SuggestField Label="Category" @bind-Value="_m.Category" Options="_categories" /></MudItem>
            <MudItem xs="12" sm="6"><SuggestField Label="Type" @bind-Value="_m.Type" Options="_types" /></MudItem>
            <MudItem xs="12" sm="6"><SuggestField Label="Size" @bind-Value="_m.Size" Options="_sizes" /></MudItem>
            <MudItem xs="12" sm="6"><SuggestField Label="Brand" @bind-Value="_m.Brand" Options="_brands" /></MudItem>

            <MudItem xs="12" sm="6">
                <MudNumericField T="decimal" @bind-Value="_m.PackQty" Label="Quantity per pack" Variant="Variant.Outlined" Margin="Margin.Dense"
                                 Immediate="true" Error="@(_qtyError is not null)" ErrorText="@_qtyError" />
            </MudItem>
            <MudItem xs="12" sm="6">
                <MudNumericField T="decimal" @bind-Value="_m.PackPrice" Label="Pack price" Variant="Variant.Outlined" Margin="Margin.Dense"
                                 Immediate="true" Adornment="Adornment.Start" AdornmentText="@Prefs.Current.Currency"
                                 Error="@(_priceError is not null)" ErrorText="@_priceError" />
            </MudItem>
            <MudItem xs="12"><MudText Typo="Typo.caption" Color="Color.Secondary">Price per piece: @PerPieceText</MudText></MudItem>

            <MudItem xs="12" sm="6">
                <MudNumericField T="decimal" @bind-Value="_m.InitialStock" Label="Initial stock" Variant="Variant.Outlined" Margin="Margin.Dense"
                                 Immediate="true" Error="@(_stockError is not null)" ErrorText="@_stockError" />
            </MudItem>
            <MudItem xs="12" sm="6">
                <MudNumericField T="decimal" @bind-Value="_m.UsedStock" Label="Used stock" Variant="Variant.Outlined" Margin="Margin.Dense" Immediate="true" />
            </MudItem>
            <MudItem xs="12"><MudText Typo="Typo.caption" Color="Color.Secondary">Remaining: @RemainingText</MudText></MudItem>

            <MudItem xs="12" sm="6"><SuggestField Label="Where you purchased" @bind-Value="_m.WhereBought" Options="_sources" /></MudItem>
            <MudItem xs="12" sm="6">
                <MudTextField T="string" @bind-Value="_m.SupplierLink" Label="Supplier / link" Variant="Variant.Outlined" Margin="Margin.Dense" MaxLength="300" />
            </MudItem>
        </MudGrid>
    </DialogContent>
    <DialogActions>
        <MudButton OnClick="Cancel">Cancel</MudButton>
        <MudButton Color="Color.Primary" Variant="Variant.Filled" OnClick="SaveAsync">Save</MudButton>
    </DialogActions>
</MudDialog>

@code {
    [CascadingParameter] public IMudDialogInstance MudDialog { get; set; } = default!;
    [Parameter] public Material? Source { get; set; }

    private Material _m = new();
    private List<string> _categories = new(), _types = new(), _sizes = new(), _brands = new(), _sources = new();
    private string? _nameError, _qtyError, _priceError, _stockError;

    private string PerPieceText => _m.PackQty > 0
        ? Prefs.Current.Currency + _m.PricePerPiece.ToString("0.00##", System.Globalization.CultureInfo.InvariantCulture) : "-";
    private string RemainingText => _m.Remaining.ToString("0.##", System.Globalization.CultureInfo.InvariantCulture);

    protected override async Task OnInitializedAsync()
    {
        await Prefs.EnsureLoadedAsync();
        if (Source is not null) { _m = new Material { Id = Source.Id }; Copy(Source, _m); }

        await using var db = await Factory.CreateDbContextAsync();
        var used = await db.Materials.AsNoTracking().Select(x => new { x.Category, x.Type, x.Size, x.Brand, x.WhereBought }).ToListAsync();

        _categories = FormHelp.Merge(await Lookups.ValuesAsync(LookupGroups.MaterialCategory), used.Select(x => x.Category));
        _types = FormHelp.Merge(await Lookups.ValuesAsync(LookupGroups.MaterialType), used.Select(x => x.Type));
        _sizes = FormHelp.Merge(await Lookups.ValuesAsync(LookupGroups.PaperSize), used.Select(x => x.Size));
        _sources = FormHelp.Merge(await Lookups.ValuesAsync(LookupGroups.PurchasedFrom), used.Select(x => x.WhereBought));
        _brands = FormHelp.Merge(Enumerable.Empty<string>(), used.Select(x => x.Brand));
    }

    private bool Validate()
    {
        _nameError = string.IsNullOrWhiteSpace(_m.Name) ? "Name is required" : null;
        _qtyError = _m.PackQty <= 0 ? "Must be greater than 0" : null;
        _priceError = _m.PackPrice < 0 ? "Cannot be negative" : null;
        _stockError = _m.InitialStock < 0 || _m.UsedStock < 0 ? "Stock cannot be negative" : null;
        return _nameError is null && _qtyError is null && _priceError is null && _stockError is null;
    }

    private async Task SaveAsync()
    {
        if (!Validate()) return;
        var isNew = _m.Id == 0;
        try
        {
            await using var db = await Factory.CreateDbContextAsync();
            Material entity;
            if (isNew) { entity = new Material(); db.Materials.Add(entity); }
            else
            {
                var found = await db.Materials.FindAsync(_m.Id);
                if (found is null) { Snackbar.Add("This material no longer exists.", Severity.Error); MudDialog.Cancel(); return; }
                entity = found;
            }
            Copy(_m, entity);
            await db.SaveChangesAsync();
            Snackbar.Add(isNew ? "Material added" : "Material updated", Severity.Success);
            MudDialog.Close(DialogResult.Ok(true));
        }
        catch (DbUpdateException ex)
        {
            Snackbar.Add("Could not save: " + ex.GetBaseException().Message, Severity.Error);
        }
    }

    private void Cancel() => MudDialog.Cancel();

    private static void Copy(Material s, Material d)
    {
        d.Name = (s.Name ?? "").Trim();
        d.Category = FormHelp.N(s.Category);
        d.Type = FormHelp.N(s.Type);
        d.Size = FormHelp.N(s.Size);
        d.Brand = FormHelp.N(s.Brand);
        d.PackQty = s.PackQty;
        d.PackPrice = s.PackPrice;
        d.InitialStock = s.InitialStock;
        d.UsedStock = s.UsedStock;
        d.WhereBought = FormHelp.N(s.WhereBought);
        d.SupplierLink = FormHelp.N(s.SupplierLink);
    }
}
'@

Write-File "$shared\Components\Dialogs\PriceDialog.razor" @'
@inject IDbContextFactory<AppDbContext> Factory
@inject LookupService Lookups
@inject SettingsService Prefs
@inject ISnackbar Snackbar

<MudDialog>
    <DialogContent>
        <MudGrid Spacing="2">
            <MudItem xs="12" sm="6"><SuggestField Label="Category" @bind-Value="_m.Category" Options="_categories" ErrorText="@_catError" /></MudItem>
            <MudItem xs="12" sm="6">
                <MudTextField T="string" @bind-Value="_m.Name" Label="Service name" Variant="Variant.Outlined" Margin="Margin.Dense"
                              MaxLength="150" Error="@(_nameError is not null)" ErrorText="@_nameError" />
            </MudItem>
            <MudItem xs="12" sm="6"><SuggestField Label="Paper type" @bind-Value="_m.PaperType" Options="_papers" /></MudItem>
            <MudItem xs="12" sm="6"><SuggestField Label="Size / dimension" @bind-Value="_m.Size" Options="_sizes" /></MudItem>
            <MudItem xs="12" sm="6"><SuggestField Label="Color (B&W / colored)" @bind-Value="_m.ColorMode" Options="_colors" /></MudItem>
            <MudItem xs="12" sm="6">
                <MudTextField T="string" @bind-Value="_m.Layout" Label="Layout" Variant="Variant.Outlined" Margin="Margin.Dense" />
            </MudItem>
            <MudItem xs="12" sm="6">
                <MudTextField T="string" @bind-Value="_m.Pieces" Label="Pieces (e.g. 30 Pcs)" Variant="Variant.Outlined" Margin="Margin.Dense" />
            </MudItem>
            <MudItem xs="12" sm="6">
                <MudNumericField T="int?" @bind-Value="_m.Microns" Label="Microns (laminate)" Variant="Variant.Outlined" Margin="Margin.Dense" />
            </MudItem>
            <MudItem xs="12" sm="6">
                <MudNumericField T="decimal" @bind-Value="_m.Price" Label="Price" Variant="Variant.Outlined" Margin="Margin.Dense" Immediate="true"
                                 Adornment="Adornment.Start" AdornmentText="@Prefs.Current.Currency"
                                 Error="@(_priceError is not null)" ErrorText="@_priceError" />
            </MudItem>
            <MudItem xs="12" sm="6" Class="d-flex align-center">
                <MudCheckBox T="bool" @bind-Value="_m.IsActive" Color="Color.Primary" Label="Show in price list and sales quick-pick" />
            </MudItem>
        </MudGrid>
    </DialogContent>
    <DialogActions>
        <MudButton OnClick="Cancel">Cancel</MudButton>
        <MudButton Color="Color.Primary" Variant="Variant.Filled" OnClick="SaveAsync">Save</MudButton>
    </DialogActions>
</MudDialog>

@code {
    [CascadingParameter] public IMudDialogInstance MudDialog { get; set; } = default!;
    [Parameter] public ServicePrice? Source { get; set; }
    [Parameter] public bool AsCopy { get; set; }
    [Parameter] public string? DefaultCategory { get; set; }

    private ServicePrice _m = new();
    private List<string> _categories = new(), _papers = new(), _sizes = new(), _colors = new();
    private string? _catError, _nameError, _priceError;

    protected override async Task OnInitializedAsync()
    {
        await Prefs.EnsureLoadedAsync();
        if (Source is not null) { Copy(Source, _m); _m.Id = AsCopy ? 0 : Source.Id; }
        else if (!string.IsNullOrWhiteSpace(DefaultCategory)) _m.Category = DefaultCategory;

        await using var db = await Factory.CreateDbContextAsync();
        var all = await db.ServicePrices.AsNoTracking().ToListAsync();
        _categories = FormHelp.Merge(await Lookups.ValuesAsync(LookupGroups.ServiceCategory), all.Select(x => x.Category));
        _papers = FormHelp.Merge(Enumerable.Empty<string>(), all.Select(x => x.PaperType));
        _sizes = FormHelp.Merge(await Lookups.ValuesAsync(LookupGroups.PaperSize), all.Select(x => x.Size));
        _colors = FormHelp.Merge(new[] { "BLACK AND WHITE", "COLORED" }, all.Select(x => x.ColorMode));
    }

    private bool Validate()
    {
        _catError = string.IsNullOrWhiteSpace(_m.Category) ? "Category is required" : null;
        _nameError = string.IsNullOrWhiteSpace(_m.Name) ? "Name is required" : null;
        _priceError = _m.Price < 0 ? "Cannot be negative" : null;
        return _catError is null && _nameError is null && _priceError is null;
    }

    private async Task SaveAsync()
    {
        if (!Validate()) return;
        var isNew = _m.Id == 0;
        try
        {
            await using var db = await Factory.CreateDbContextAsync();
            ServicePrice entity;
            if (isNew)
            {
                entity = new ServicePrice { SortOrder = (await db.ServicePrices.MaxAsync(x => (int?)x.SortOrder) ?? -1) + 1 };
                db.ServicePrices.Add(entity);
            }
            else
            {
                var found = await db.ServicePrices.FindAsync(_m.Id);
                if (found is null) { Snackbar.Add("This service no longer exists.", Severity.Error); MudDialog.Cancel(); return; }
                entity = found;
            }
            Copy(_m, entity);
            var typed = entity.Category;
            entity.Category = _categories.FirstOrDefault(c => string.Equals(c, typed, StringComparison.OrdinalIgnoreCase)) ?? typed;

            await db.SaveChangesAsync();
            Snackbar.Add(isNew ? "Service added" : "Service updated", Severity.Success);
            MudDialog.Close(DialogResult.Ok(true));
        }
        catch (DbUpdateException ex)
        {
            Snackbar.Add("Could not save: " + ex.GetBaseException().Message, Severity.Error);
        }
    }

    private void Cancel() => MudDialog.Cancel();

    private static void Copy(ServicePrice s, ServicePrice d)
    {
        d.Category = (s.Category ?? "").Trim();
        d.Name = (s.Name ?? "").Trim();
        d.PaperType = FormHelp.N(s.PaperType);
        d.Size = FormHelp.N(s.Size);
        d.ColorMode = FormHelp.N(s.ColorMode);
        d.Layout = FormHelp.N(s.Layout);
        d.Pieces = FormHelp.N(s.Pieces);
        d.Microns = s.Microns is > 0 ? s.Microns : null;
        d.Price = s.Price;
        d.IsActive = s.IsActive;
    }
}
'@

# ================= 5. page patches =================
Write-Host "`n[5/8] Replacing native dropdowns on pages"
Patch-Regex "$shared\Components\Pages\Sales.razor" '<select\s+class="ps-select"\s+@bind="_seller".*?</select>' '<FilterSelect Label="Seller" AllLabel="All sellers" Items="_sellers" @bind-Value="_seller" @bind-Value:after="ApplyFilter" />' "Sales: seller dropdown" "<FilterSelect"
Patch-Regex "$shared\Components\Pages\Expenses.razor" '<select\s+class="ps-select"\s+@bind="_type".*?</select>' '<FilterSelect Label="Expense type" AllLabel="All types" Items="_types" @bind-Value="_type" @bind-Value:after="ApplyFilter" />' "Expenses: type dropdown" "<FilterSelect"
Patch-Regex "$shared\Components\Pages\Inventory.razor" '<select\s+class="ps-select"\s+@bind="_category".*?</select>' '<FilterSelect Label="Category" AllLabel="All categories" Items="_categories" @bind-Value="_category" @bind-Value:after="ApplyFilter" />' "Inventory: category dropdown" "<FilterSelect"
Patch-Regex "$shared\Components\Pages\CostingEditor.razor" '<select\s+class="ps-select ps-line-main"\s+@bind="l\.MaterialId".*?</select>' ('<MudSelect T="int" @bind-Value="l.MaterialId" Label="Material" Variant="Variant.Outlined" Margin="Margin.Dense" Dense="true" Class="ps-line-main">' + "`r`n" + '    <MudSelectItem T="int" Value="0">Choose material</MudSelectItem>' + "`r`n" + '    @foreach (var m in _materials) { <MudSelectItem T="int" Value="@m.Id">@m.Name &middot; @PerPc(m.PricePerPiece)/pc</MudSelectItem> }' + "`r`n" + '</MudSelect>') "Costing: material dropdown" "<MudSelect T=`"int`" @bind-Value=`"l.MaterialId`""
Patch-Regex "$shared\Components\Pages\Home.razor" '<DashboardHero\s*/>' ('<DashboardHero />' + "`r`n" + '<OnboardingCard />') "Dashboard: welcome card" "<OnboardingCard"

# ================= 6. settings, data, import =================
Write-Host "`n[6/8] Settings and Import"
Write-File "$shared\Components\Pages\Settings.razor" @'
@page "/settings"
@inject SettingsService Prefs
@inject ISnackbar Snackbar

<PageTitle>Settings</PageTitle>
<PageHeader Title="Settings" Subtitle="Make the system yours" />

<div class="ps-tabs" role="tablist">
    @foreach (var t in Tabs)
    {
        <button type="button" role="tab" class="@(_tab == t.Key ? "ps-tab is-on" : "ps-tab")" @onclick="@(() => _tab = t.Key)">
            <MudIcon Icon="@t.Icon" Size="Size.Small" />@t.Title
        </button>
    }
</div>

@switch (_tab)
{
    case "general":
        <div class="ps-card">
            <MudGrid Spacing="2">
                <MudItem xs="12" sm="6">
                    <MudTextField T="string" @bind-Value="_name" Label="Business name" Variant="Variant.Outlined" Margin="Margin.Dense" MaxLength="40" Immediate="true" />
                </MudItem>
                <MudItem xs="12" sm="6">
                    <MudTextField T="string" @bind-Value="_currency" Label="Currency symbol" Variant="Variant.Outlined" Margin="Margin.Dense" MaxLength="4" Immediate="true" />
                    <div class="ps-seg-group" style="margin-top:8px">
                        @foreach (var c in Currencies)
                        {
                            <button type="button" class="@(_currency == c ? "ps-seg is-on" : "ps-seg")" @onclick="@(() => _currency = c)">@c</button>
                        }
                    </div>
                </MudItem>
                <MudItem xs="12" sm="6">
                    <MudNumericField T="int" @bind-Value="_low" Label="Low-stock limit (pieces)" Variant="Variant.Outlined" Margin="Margin.Dense"
                                     Min="0" Immediate="true" HelperText="Materials at or below this show LOW STOCK" />
                </MudItem>
                <MudItem xs="12" sm="6">
                    <MudNumericField T="decimal" @bind-Value="_goal" Label="Daily sales goal" Variant="Variant.Outlined" Margin="Margin.Dense"
                                     Min="0" Immediate="true" HelperText="Drives the Today ring and sidebar progress" />
                </MudItem>
            </MudGrid>
            <div class="ps-form-actions">
                <MudButton Variant="Variant.Filled" Color="Color.Primary" StartIcon="@Icons.Material.Rounded.Save" OnClick="SaveGeneralAsync">Save changes</MudButton>
            </div>
        </div>
        break;

    case "look":
        <div class="ps-dash" style="margin-top:0">
            <div class="ps-card ps-s8">
                <div class="ps-card-head"><b>Accent colour</b><span class="ps-cell-sub">Applies instantly everywhere</span></div>
                <div class="ps-swatches">
                    @foreach (var a in Accents)
                    {
                        <button type="button" class="@SwatchClass(a)" style="background:@a.Primary" title="@a.Name" @onclick="@(() => SetAccent(a))"></button>
                    }
                </div>
                <div class="ps-colors">
                    <MudTextField T="string" Value="Prefs.Current.Primary" ValueChanged="OnPrimary" Label="Primary (#RRGGBB)" Variant="Variant.Outlined"
                                  Margin="Margin.Dense" MaxLength="7" Style="max-width:180px" />
                    <MudTextField T="string" Value="Prefs.Current.Secondary" ValueChanged="OnSecondary" Label="Highlight (#RRGGBB)" Variant="Variant.Outlined"
                                  Margin="Margin.Dense" MaxLength="7" Style="max-width:180px" />
                </div>

                <div class="ps-card-head" style="margin-top:8px"><b>Font</b><span class="ps-cell-sub">Applies to the whole app</span></div>
                <MudSelect T="string" Value="Prefs.Current.FontKey" ValueChanged="SetFont" ToStringFunc="FontName" Label="Font style"
                           Variant="Variant.Outlined" Margin="Margin.Dense" Dense="true">
                    @foreach (var f in Fonts.All)
                    {
                        <MudSelectItem T="string" Value="@f.Key">@f.Name</MudSelectItem>
                    }
                </MudSelect>
                <div class="ps-field" style="margin-top:12px">
                    <label>Text size &middot; @_scale%</label>
                    <MudSlider T="int" Min="85" Max="140" Step="5" Value="_scale" ValueChanged="OnScale" Color="Color.Primary" />
                </div>
                <div class="ps-fontprev">The quick brown fox jumps over the lazy dog. &#8369;1,234.50 &middot; 0123456789</div>

                <div class="ps-card-head" style="margin-top:16px"><b>Shape &amp; density</b></div>
                <div class="ps-field">
                    <label>Corner roundness &middot; @_radius px</label>
                    <MudSlider T="int" Min="4" Max="24" Step="1" Value="_radius" ValueChanged="OnRadius" Color="Color.Primary" />
                </div>
                <MudSwitch T="bool" Value="Prefs.Current.Compact" ValueChanged="SetCompact" Color="Color.Primary" Label="Compact tables and cards" />
                <MudSwitch T="bool" Value="Prefs.Current.DarkMode" ValueChanged="SetDark" Color="Color.Primary" Label="Dark mode" />

                <div class="ps-form-actions">
                    <MudButton Variant="Variant.Text" OnClick="ResetLook">Reset to default look</MudButton>
                </div>
            </div>

            <div class="ps-s4 ps-stack">
                <div class="ps-cell-sub">Live preview</div>
                <StatCard Title="Sales" Value="@Prefs.Money(12840)" Hint="42 orders" Icon="@Icons.Material.Rounded.Payments" Tone="primary" Spark="DemoSpark" />
                <div class="ps-card">
                    <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">
                        <MudButton Variant="Variant.Filled" Color="Color.Primary" Size="Size.Small">Primary</MudButton>
                        <MudButton Variant="Variant.Outlined" Color="Color.Primary" Size="Size.Small">Outlined</MudButton>
                        <span class="ps-badge ps-badge-ok">PAID</span>
                        <span class="ps-badge ps-badge-low">LOW STOCK</span>
                    </div>
                </div>
            </div>
        </div>
        break;

    case "lists":
        <SettingsLists />
        break;

    case "about":
        <SettingsAbout />
        break;

    default:
        <SettingsData />
        break;
}

@code {
    private sealed record Tab(string Key, string Title, string Icon);
    private sealed record Accent(string Name, string Primary, string Secondary);

    [Parameter, SupplyParameterFromQuery(Name = "tab")] public string? TabParam { get; set; }

    private static readonly Tab[] Tabs =
    [
        new Tab("general", "General", Icons.Material.Rounded.Tune),
        new Tab("look", "Appearance", Icons.Material.Rounded.Palette),
        new Tab("lists", "Lists", Icons.Material.Rounded.ListAlt),
        new Tab("data", "Data", Icons.Material.Rounded.Storage),
        new Tab("about", "About", Icons.Material.Rounded.SystemUpdate),
    ];

    private static readonly Accent[] Accents =
    [
        new Accent("Teal", "#0F766E", "#F59E0B"),
        new Accent("Indigo", "#4F46E5", "#06B6D4"),
        new Accent("Rose", "#E11D48", "#F59E0B"),
        new Accent("Emerald", "#059669", "#6366F1"),
        new Accent("Violet", "#7C3AED", "#F97316"),
        new Accent("Sky", "#0284C7", "#F43F5E"),
        new Accent("Slate", "#334155", "#0EA5E9"),
    ];

    private static readonly string[] Currencies = ["\u20B1", "$", "\u20AC", "\u00A3", "\u00A5", "RM", "Rp"];
    private static readonly decimal[] DemoSpark = [4, 7, 5, 9, 8, 12, 10, 14];

    private string _tab = "general";
    private string _name = "", _currency = "\u20B1";
    private int _low, _scale = 100, _radius = 12;
    private decimal _goal;
    private CancellationTokenSource? _cts;

    protected override void OnParametersSet()
    {
        if (!string.IsNullOrEmpty(TabParam) && Tabs.Any(t => t.Key == TabParam)) _tab = TabParam;
    }

    protected override async Task OnInitializedAsync()
    {
        await Prefs.EnsureLoadedAsync();
        var p = Prefs.Current;
        _name = p.BusinessName; _currency = p.Currency; _low = p.LowStockThreshold; _goal = p.DailyGoal;
        _scale = p.FontScale; _radius = p.Radius;
    }

    private async Task SaveGeneralAsync()
    {
        if (string.IsNullOrWhiteSpace(_name)) { Snackbar.Add("Business name can't be empty.", Severity.Warning); return; }
        if (string.IsNullOrWhiteSpace(_currency)) { Snackbar.Add("Pick a currency symbol.", Severity.Warning); return; }
        await Prefs.UpdateAsync(p =>
        {
            p.BusinessName = _name.Trim();
            p.Currency = _currency.Trim();
            p.LowStockThreshold = Math.Max(0, _low);
            p.DailyGoal = Math.Max(0, _goal);
        });
        Snackbar.Add("Settings saved", Severity.Success);
    }

    private async Task Debounced(Func<Task> save)
    {
        _cts?.Cancel();
        var cts = _cts = new CancellationTokenSource();
        try { await Task.Delay(350, cts.Token); await save(); }
        catch (TaskCanceledException) { }
    }

    private Task OnScale(int v) { _scale = v; return Debounced(() => Prefs.UpdateAsync(p => p.FontScale = v)); }
    private Task OnRadius(int v) { _radius = v; return Debounced(() => Prefs.UpdateAsync(p => p.Radius = v)); }

    private static string FontName(string? key) => Fonts.Get(key).Name;
    private Task SetFont(string? key) => Prefs.UpdateAsync(p => p.FontKey = Fonts.Get(key).Key);

    private string SwatchClass(Accent a) =>
        string.Equals(a.Primary, Prefs.Current.Primary, StringComparison.OrdinalIgnoreCase) ? "ps-swatch ps-swatch-lg is-on" : "ps-swatch ps-swatch-lg";

    private Task SetAccent(Accent a) => Prefs.UpdateAsync(p => { p.Primary = a.Primary; p.Secondary = a.Secondary; });

    private static bool IsHex(string? v) =>
        v is { Length: 7 } && v[0] == '#' && v.Skip(1).All(Uri.IsHexDigit);

    private Task OnPrimary(string? v)
    {
        if (!IsHex(v)) { Snackbar.Add("Use a colour like #0F766E", Severity.Warning); return Task.CompletedTask; }
        return Prefs.UpdateAsync(p => p.Primary = v!);
    }

    private Task OnSecondary(string? v)
    {
        if (!IsHex(v)) { Snackbar.Add("Use a colour like #F59E0B", Severity.Warning); return Task.CompletedTask; }
        return Prefs.UpdateAsync(p => p.Secondary = v!);
    }

    private Task SetCompact(bool on) => Prefs.UpdateAsync(p => p.Compact = on);
    private Task SetDark(bool on) => Prefs.UpdateAsync(p => p.DarkMode = on);

    private async Task ResetLook()
    {
        _scale = 100; _radius = 12;
        await Prefs.UpdateAsync(p =>
        {
            p.Primary = "#0F766E"; p.Secondary = "#F59E0B"; p.Radius = 12; p.Compact = true;
            p.DarkMode = false; p.FontKey = "inter"; p.FontScale = 100;
        });
    }
}
'@

Write-File "$shared\Components\Shared\SettingsData.razor" @'
@using System.Net.NetworkInformation
@using System.Net.Sockets
@inject DataService DataSvc
@inject IDialogService Dialogs
@inject ISnackbar Snackbar
@inject IPlatformService Platform
@inject NavigationManager Nav

<div class="ps-dash" style="margin-top:0">

    <div class="ps-card ps-s8">
        <div class="ps-card-head"><b>Import from Excel</b></div>
        <p class="ps-help">Bring in your existing spreadsheet (materials, sales and expenses). You see a preview first, duplicates are skipped, and it is safe to run more than once.</p>
        <MudButton Href="/import" Variant="Variant.Filled" Color="Color.Primary" StartIcon="@Icons.Material.Rounded.CloudUpload">Open the import page</MudButton>
    </div>

    <div class="ps-s4 ps-stack">
        <div class="ps-card">
            <div class="ps-card-head"><b>Backup &amp; restore</b></div>
            <p class="ps-help">Database file &middot; @Size(_info.Bytes)</p>
            <MudButton Variant="Variant.Filled" Color="Color.Primary" FullWidth="true" StartIcon="@Icons.Material.Rounded.Download"
                       OnClick="BackupAsync" Disabled="_busy">Download backup</MudButton>
            <label class="ps-filebtn" style="width:100%;justify-content:center;margin-top:10px">
                <MudIcon Icon="@Icons.Material.Rounded.Restore" Size="Size.Small" />
                Restore from a backup
                <InputFile OnChange="OnRestore" accept=".db,.sqlite,.sqlite3" class="ps-hidden" />
            </label>
        </div>

        @if (!Platform.IsNative)
        {
            <div class="ps-card">
                <div class="ps-card-head"><b>Use on phones &amp; tablets</b></div>
                <p class="ps-help">On the same Wi-Fi, open one of these addresses on the device:</p>
                @if (_urls.Count == 0) { <span class="ps-code">No network address found</span> }
                @foreach (var u in _urls) { <span class="ps-code">@u</span> }
            </div>
        }

        <div class="ps-card ps-danger">
            <div class="ps-card-head"><b>Start fresh</b></div>
            <p class="ps-help">Removes all sales, expenses, materials and costings. Your price list, lists and settings stay. Download a backup first.</p>
            <MudButton Variant="Variant.Outlined" Color="Color.Error" FullWidth="true" StartIcon="@Icons.Material.Rounded.DeleteForever"
                       OnClick="ClearAsync" Disabled="_busy">Clear business data</MudButton>
        </div>
    </div>
</div>

@code {
    private (string Path, long Bytes) _info;
    private List<string> _urls = new();
    private bool _busy;

    protected override void OnInitialized()
    {
        _info = DataSvc.GetInfo();
        if (!Platform.IsNative) _urls = LanUrls();
    }

    private async Task BackupAsync()
    {
        _busy = true;
        try
        {
            var bytes = await DataSvc.BackupAsync();
            await Platform.SaveFileAsync($"printshop-backup-{DateTime.Now:yyyyMMdd-HHmm}.db", bytes, "application/octet-stream");
            Snackbar.Add(Platform.IsNative ? "Choose where to save your backup (Drive, Files, WhatsApp...)" : "Backup downloaded - keep it somewhere safe", Severity.Success);
        }
        catch (Exception ex) { Snackbar.Add("Backup failed: " + ex.Message, Severity.Error); }
        finally { _busy = false; }
    }

    private async Task<bool> ConfirmAsync(string title, string message, string button)
    {
        var parameters = new DialogParameters<ConfirmDialog>();
        parameters.Add(x => x.Message, message);
        parameters.Add(x => x.ConfirmText, button);
        var dialog = await Dialogs.ShowAsync<ConfirmDialog>(title, parameters, new DialogOptions { MaxWidth = MaxWidth.ExtraSmall, FullWidth = true });
        var result = await dialog.Result;
        return result is { Canceled: false };
    }

    private async Task OnRestore(InputFileChangeEventArgs e)
    {
        var file = e.File;
        if (!await ConfirmAsync("Restore backup", $"Replace ALL current data with \"{file.Name}\"? This cannot be undone. Download a backup first if unsure.", "Restore")) return;

        _busy = true;
        try
        {
            await using var stream = file.OpenReadStream(maxAllowedSize: 200 * 1024 * 1024);
            var error = await DataSvc.RestoreAsync(stream);
            if (error is null) { Snackbar.Add("Backup restored", Severity.Success); Nav.NavigateTo("/", forceLoad: true); }
            else Snackbar.Add(error, Severity.Error);
        }
        catch (Exception ex) { Snackbar.Add("Restore failed: " + ex.Message, Severity.Error); }
        finally { _busy = false; }
    }

    private async Task ClearAsync()
    {
        if (!await ConfirmAsync("Clear business data", "Delete ALL sales, expenses, materials and costings? Your price list, lists and settings stay. This cannot be undone.", "Delete everything")) return;

        _busy = true;
        try
        {
            await DataSvc.ClearBusinessDataAsync();
            Snackbar.Add("All business data cleared", Severity.Success);
            Nav.NavigateTo("/", forceLoad: true);
        }
        catch (Exception ex) { Snackbar.Add("Couldn't clear data: " + ex.Message, Severity.Error); }
        finally { _busy = false; }
    }

    private List<string> LanUrls()
    {
        try
        {
            var uri = new Uri(Nav.BaseUri);
            return NetworkInterface.GetAllNetworkInterfaces()
                .Where(n => n.OperationalStatus == OperationalStatus.Up && n.NetworkInterfaceType != NetworkInterfaceType.Loopback)
                .SelectMany(n => n.GetIPProperties().UnicastAddresses)
                .Where(a => a.Address.AddressFamily == AddressFamily.InterNetwork)
                .Select(a => $"{uri.Scheme}://{a.Address}:{uri.Port}")
                .Distinct().ToList();
        }
        catch (Exception) { return new List<string>(); }
    }

    private static string Size(long bytes) => bytes < 1024 * 1024 ? $"{bytes / 1024.0:0.#} KB" : $"{bytes / 1048576.0:0.#} MB";
}
'@

Write-File "$shared\Components\Pages\Import.razor" @'
@page "/import"
@inject ExcelImportService Importer
@inject IDbContextFactory<AppDbContext> Factory
@inject IPlatformService Platform
@inject SettingsService Prefs
@inject ISnackbar Snackbar

<PageTitle>Import</PageTitle>
<PageHeader Title="Import from Excel" Subtitle="Bring in your existing spreadsheet records">
    <MudButton Variant="Variant.Outlined" Color="Color.Primary" StartIcon="@Icons.Material.Rounded.Download" OnClick="TemplateAsync">Excel template</MudButton>
</PageHeader>

<div class="ps-dash" style="margin-top:0">
    <div class="ps-s8 ps-stack">

        <div class="ps-card">
            <div class="ps-card-head"><b>1. Choose your spreadsheet</b><span class="ps-cell-sub">.xlsx</span></div>
            <p class="ps-help">Use your original printing-business file, or fill in the Excel template. Sheets read: LIST OF MATERIALS, SALES and EXPENSES.</p>
            <label class="ps-filebtn">
                <MudIcon Icon="@Icons.Material.Rounded.CloudUpload" Size="Size.Small" />
                Choose .xlsx file
                <InputFile OnChange="OnFile" accept=".xlsx" class="ps-hidden" />
            </label>
            @if (_fileName is not null) { <span class="ps-cell-sub" style="margin-left:10px">@_fileName</span> }
            @if (_busy) { <div style="margin-top:12px"><MudProgressLinear Indeterminate="true" Color="Color.Primary" /></div> }
        </div>

        @if (_preview is not null)
        {
            <div class="ps-card">
                <div class="ps-card-head"><b>2. Review</b><span class="ps-cell-sub">Duplicates are skipped automatically</span></div>

                <div class="ps-stats">
                    <StatCard Title="Materials" Value="@_new.Materials.ToString()" Hint="@($"of {_preview.Materials.Count} found")" Icon="@Icons.Material.Rounded.Inventory2" Tone="primary" />
                    <StatCard Title="Sales" Value="@_new.Sales.ToString()" Hint="@($"of {_preview.Sales.Count} found")" Icon="@Icons.Material.Rounded.Payments" Tone="success" />
                    <StatCard Title="Expenses" Value="@_new.Expenses.ToString()" Hint="@($"of {_preview.Expenses.Count} found")" Icon="@Icons.Material.Rounded.ReceiptLong" Tone="warning" />
                </div>

                @foreach (var n in _preview.Notes) { <div class="ps-hint" style="margin-top:8px">@n</div> }

                <div class="ps-checks">
                    <MudCheckBox T="bool" @bind-Value="_doM" Color="Color.Primary" Label="Materials" />
                    <MudCheckBox T="bool" @bind-Value="_doS" Color="Color.Primary" Label="Sales" />
                    <MudCheckBox T="bool" @bind-Value="_doE" Color="Color.Primary" Label="Expenses" />
                </div>

                @if (_preview.Sales.Count > 0)
                {
                    <div class="ps-cell-sub">Sample sales</div>
                    <div class="ps-scroll"><table class="ps-table"><thead><tr><th>Date</th><th>Customer</th><th>Order</th><th class="num">Total</th></tr></thead><tbody>
                        @foreach (var s in _preview.Sales.Take(4)) { <tr><td>@s.Date.ToString("dd MMM yyyy")</td><td>@s.CustomerName</td><td>@s.OrderName</td><td class="num">@Prefs.Money(s.Quantity * s.UnitPrice)</td></tr> }
                    </tbody></table></div>
                }
                @if (_preview.Expenses.Count > 0)
                {
                    <div class="ps-cell-sub" style="margin-top:8px">Sample expenses</div>
                    <div class="ps-scroll"><table class="ps-table"><thead><tr><th>Date</th><th>Item</th><th>Type</th><th class="num">Total</th></tr></thead><tbody>
                        @foreach (var x in _preview.Expenses.Take(4)) { <tr><td>@x.Date.ToString("dd MMM yyyy")</td><td>@x.Name</td><td>@x.ExpenseType</td><td class="num">@Prefs.Money(x.Quantity * x.UnitCost)</td></tr> }
                    </tbody></table></div>
                }
                @if (_preview.Materials.Count > 0)
                {
                    <div class="ps-cell-sub" style="margin-top:8px">Sample materials</div>
                    <div class="ps-scroll"><table class="ps-table"><thead><tr><th>Material</th><th>Size</th><th class="num">Pack</th><th class="num">Price</th></tr></thead><tbody>
                        @foreach (var m in _preview.Materials.Take(4)) { <tr><td>@m.Name</td><td>@m.Size</td><td class="num">@m.PackQty.ToString("0.##")</td><td class="num">@Prefs.Money(m.PackPrice)</td></tr> }
                    </tbody></table></div>
                }

                <div class="ps-form-actions">
                    <MudButton Variant="Variant.Filled" Color="Color.Primary" StartIcon="@Icons.Material.Rounded.Check" OnClick="CommitAsync"
                               Disabled="@(_busy || !(_doM || _doS || _doE) || _preview.Total == 0)">Import now</MudButton>
                </div>
            </div>
        }

        @if (_result is not null)
        {
            <div class="ps-card">
                <div class="ps-card-head"><b>Done</b></div>
                <p class="ps-help" style="margin:0 0 10px">Imported <b>@_result.Materials</b> material(s), <b>@_result.Sales</b> sale(s) and <b>@_result.Expenses</b> expense(s). @_result.Skipped duplicate(s) were skipped.</p>
                <div style="display:flex;gap:8px;flex-wrap:wrap">
                    <MudButton Href="/sales" Variant="Variant.Outlined" Color="Color.Primary">View sales</MudButton>
                    <MudButton Href="/expenses" Variant="Variant.Outlined" Color="Color.Primary">View expenses</MudButton>
                    <MudButton Href="/inventory" Variant="Variant.Outlined" Color="Color.Primary">View inventory</MudButton>
                </div>
            </div>
        }
    </div>

    <div class="ps-s4 ps-stack">
        <div class="ps-card">
            <div class="ps-card-head"><b>How it works</b></div>
            <p class="ps-help">Columns are matched by their heading, so extra columns are fine. Seller, store and category names found in the file are added to your lists. A blank paid/unpaid cell counts as paid. Rows without a date are skipped.</p>
            <p class="ps-help" style="margin:0">No file yet? Download the Excel template, fill it in and import it here.</p>
        </div>
    </div>
</div>

@code {
    private ImportPreview? _preview;
    private ImportResult? _result;
    private (int Materials, int Sales, int Expenses) _new;
    private string? _fileName;
    private bool _busy, _doM = true, _doS = true, _doE = true;

    protected override async Task OnInitializedAsync() => await Prefs.EnsureLoadedAsync();

    private async Task OnFile(InputFileChangeEventArgs e)
    {
        _result = null;
        _preview = null;
        _fileName = e.File.Name;
        _busy = true;
        try
        {
            await using var stream = e.File.OpenReadStream(maxAllowedSize: 30 * 1024 * 1024);
            using var ms = new MemoryStream();
            await stream.CopyToAsync(ms);
            _preview = await Importer.ParseAsync(ms.ToArray());
            _new = await ImportTools.CountNewAsync(Factory, _preview);
            _doM = _preview.Materials.Count > 0;
            _doS = _preview.Sales.Count > 0;
            _doE = _preview.Expenses.Count > 0;
        }
        catch (Exception ex) { Snackbar.Add("Couldn't read that file: " + ex.Message, Severity.Error); }
        finally { _busy = false; }
    }

    private async Task CommitAsync()
    {
        if (_preview is null) return;
        _busy = true;
        try
        {
            _result = await Importer.CommitAsync(_preview, _doM, _doS, _doE);
            _preview = null;
            Snackbar.Add("Import finished", Severity.Success);
        }
        catch (Exception ex) { Snackbar.Add("Import failed: " + ex.GetBaseException().Message, Severity.Error); }
        finally { _busy = false; }
    }

    private Task TemplateAsync() =>
        Platform.SaveFileAsync("PrintShop-import-template.xlsx", ImportTools.BuildTemplate(),
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
}
'@

# ================= 7. styles, script, font, boot screen =================
Write-Host "`n[7/8] Styles, script, font, boot screen"
$cssPath = "$shared\wwwroot\ps.css"
$css = [System.IO.File]::ReadAllText($cssPath)
$marker = "/* ==== UX-V4 ==== */"
$at = $css.IndexOf($marker)
if ($at -ge 0) { $css = $css.Substring(0, $at) }
$cssNew = @'
/* ==== UX-V4 ==== */
@font-face{font-family:'Inter';src:url('fonts/InterVariable.woff2') format('woff2');font-weight:100 900;font-style:normal;font-display:swap}
:root{--ps-bnav-h:64px;--ps-bottom-h:64px}
html{font-size:calc(100% * var(--ps-scale,1))}
body{font-family:var(--ps-font,'Inter','Segoe UI',Roboto,system-ui,sans-serif)}
:is(.mud-typography,.mud-button-root,.mud-input,.mud-input-slot,.mud-input-label,.mud-table,.mud-menu,.mud-list-item,.mud-select,.mud-popover,.mud-dialog,.mud-chip,.mud-picker,.mud-tabs){font-family:var(--ps-font,inherit)!important}

/* calmer page change: opacity only */
@keyframes ps-fade{from{opacity:0}to{opacity:1}}
.ps-content>*{animation:ps-fade .12s ease both}

/* Mud dropdowns, pickers */
.ps-sel{min-width:140px;max-width:100%}
.ps-period{display:flex;gap:8px;flex-wrap:nowrap}
.ps-toolbar .ps-sel{flex:0 0 auto}
.ps-fontprev{margin-top:12px;padding:12px 14px;border:1px dashed var(--mud-palette-lines-default);border-radius:var(--ps-radius);font-size:1rem}
.ps-logo-box{display:grid;place-items:center;flex:none;border-radius:28%;color:#111;background:linear-gradient(135deg,var(--mud-palette-secondary),color-mix(in srgb,var(--mud-palette-secondary) 55%,#fff));box-shadow:0 10px 20px -10px var(--mud-palette-secondary)}
.ps-onboard{display:flex;align-items:center;gap:16px;flex-wrap:wrap;margin-top:12px}
.ps-onboard .grow{flex:1;min-width:200px;display:flex;flex-direction:column;gap:2px}
.ps-onboard-actions{display:flex;gap:8px;flex-wrap:wrap}
@media (pointer:coarse){.mud-list-item,.mud-menu-item{min-height:44px}}

/* phone: fixed bottom navigation + bottom sheets */
.ps-bnav{display:none;position:fixed;left:0;right:0;bottom:0;z-index:40;height:calc(var(--ps-bnav-h) + env(safe-area-inset-bottom));padding-bottom:env(safe-area-inset-bottom);background:var(--mud-palette-surface);border-top:1px solid var(--mud-palette-lines-default);grid-template-columns:repeat(5,1fr)}
.ps-bn{position:relative;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:2px;min-width:0;border:0;background:transparent;color:var(--mud-palette-text-secondary);font:inherit;font-size:.6875rem;font-weight:600;text-decoration:none;cursor:pointer}
.ps-bn:active{background:color-mix(in srgb,var(--mud-palette-primary) 8%,transparent)}
.ps-bn.active{color:var(--mud-palette-primary)}
.ps-bn.active::before{content:"";position:absolute;top:0;left:28%;right:28%;height:3px;border-radius:0 0 3px 3px;background:var(--mud-palette-primary)}
.ps-bn-dot{position:absolute;top:8px;left:calc(50% + 8px);width:9px;height:9px;border-radius:50%;background:var(--mud-palette-error);border:2px solid var(--mud-palette-surface)}
.ps-fab{display:none;position:fixed;right:16px;bottom:calc(var(--ps-bnav-h) + 16px + env(safe-area-inset-bottom));z-index:39;width:56px;height:56px;place-items:center;border:0;border-radius:18px;color:var(--mud-palette-primary-text);background:var(--mud-palette-primary);box-shadow:0 10px 24px -8px color-mix(in srgb,var(--mud-palette-primary) 70%,#000);cursor:pointer}
.ps-fab:active{transform:scale(.95)}
.ps-backdrop{position:fixed;inset:0;z-index:60;background:rgba(0,0,0,.45);animation:ps-fade .15s ease}
.ps-sheet{position:fixed;left:0;right:0;bottom:0;z-index:61;max-height:80dvh;overflow:auto;padding:8px 16px calc(20px + env(safe-area-inset-bottom));border-radius:20px 20px 0 0;background:var(--mud-palette-surface);box-shadow:0 -12px 40px rgba(0,0,0,.3);animation:ps-sheet-up .2s ease}
@keyframes ps-sheet-up{from{transform:translateY(100%)}to{transform:none}}
.ps-sheet-grip{width:40px;height:4px;margin:4px auto 10px;border-radius:4px;background:var(--mud-palette-lines-default)}
.ps-sheet-title{margin-bottom:10px;font-size:1rem;font-weight:700}
.ps-sheet-grid{display:grid;grid-template-columns:repeat(3,1fr);gap:10px}
.ps-tile{display:flex;flex-direction:column;align-items:center;gap:8px;padding:14px 6px;border-radius:16px;background:color-mix(in srgb,var(--mud-palette-text-primary) 5%,transparent);color:inherit;font-size:.8125rem;font-weight:600;text-decoration:none;text-align:center}
.ps-tile:active{background:color-mix(in srgb,var(--mud-palette-primary) 14%,transparent)}
.ps-tile-ico{display:grid;place-items:center;width:44px;height:44px;border-radius:14px;color:#fff;background:linear-gradient(140deg,var(--mud-palette-primary),color-mix(in srgb,var(--mud-palette-primary) 60%,#000))}
@media (max-width:599.98px){
  .ps-bnav{display:grid}
  .ps-fab{display:grid}
  .ps-sel{min-width:0;flex:1 1 0}
  .ps-toolbar .ps-sel{flex:1 1 100%}
}
.ps-kb .ps-bnav,.ps-kb .ps-fab{display:none!important}
.ps-native .ps-bnav{background:var(--mud-palette-surface)}
'@
[System.IO.File]::WriteAllText($cssPath, ($css.TrimEnd() + "`r`n`r`n" + $cssNew), (New-Object System.Text.UTF8Encoding($false)))
Write-Host "  updated wwwroot\ps.css"

$jsPath = "$shared\wwwroot\app.js"
$js = if (Test-Path $jsPath) { [System.IO.File]::ReadAllText($jsPath) } else { "" }
if ($js -notmatch "psScrollTop") {
    [System.IO.File]::WriteAllText($jsPath, ($js.TrimEnd() + "`r`nwindow.psScrollTop = () => window.scrollTo(0, 0);`r`n"), (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "  updated wwwroot\app.js"
}

try {
    New-Item -ItemType Directory -Force "$shared\wwwroot\fonts" | Out-Null
    if (-not (Test-Path "$shared\wwwroot\fonts\InterVariable.woff2")) {
        Invoke-WebRequest "https://rsms.me/inter/font-files/InterVariable.woff2" -OutFile "$shared\wwwroot\fonts\InterVariable.woff2" -UseBasicParsing
        Write-Host "  downloaded Inter font (bundled for offline use)"
    }
} catch { $skipped.Add("Inter font download failed (offline?) - the app falls back to the system font; rerun later with internet") }

Write-File "$maui\wwwroot\index.html" @'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover" />
    <title>PrintShop</title>
    <base href="/" />
    <style>
        html,body{margin:0;height:100%;background:#0F766E}
        .boot{position:fixed;inset:0;display:grid;place-items:center;align-content:center;gap:22px;background:linear-gradient(160deg,#0F766E,#0a3d3a);color:#fff;font-family:system-ui,Roboto,sans-serif}
        .boot svg{width:84px;height:84px;filter:drop-shadow(0 10px 24px rgba(0,0,0,.35))}
        .boot-bar{width:120px;height:4px;overflow:hidden;border-radius:4px;background:rgba(255,255,255,.2)}
        .boot-bar i{display:block;width:40%;height:100%;border-radius:4px;background:#fff;animation:boot 1s ease-in-out infinite}
        @keyframes boot{0%{transform:translateX(-100%)}100%{transform:translateX(300%)}}
    </style>
    <link href="_content/MudBlazor/MudBlazor.min.css" rel="stylesheet" />
    <link href="_content/PrintShop.Shared/ps.css?v=4" rel="stylesheet" />
</head>
<body class="ps-native">
    <div id="app">
        <div class="boot">
            <svg viewBox="14 22 68 56" fill="#fff" aria-hidden="true"><path d="M30 34h36v-8H30zM24 38h48a6 6 0 0 1 6 6v20H66v10H30V64H18V44a6 6 0 0 1 6-6zm12 22v8h24v-8z"/></svg>
            <div class="boot-bar"><i></i></div>
        </div>
    </div>

    <div id="blazor-error-ui">
        An unhandled error has occurred.
        <a href="." class="reload">Reload</a>
        <span class="dismiss">x</span>
    </div>

    <script src="_framework/blazor.webview.js" autostart="false"></script>
    <script src="_content/MudBlazor/MudBlazor.min.js"></script>
    <script src="_content/PrintShop.Shared/app.js"></script>
</body>
</html>
'@

# ================= 8. release script =================
Write-Host "`n[8/8] Release script"
if ($GitHubOwner -and $GitHubRepo) {
    $us = "$shared\Services\UpdateService.cs"
    if (Test-Path $us) {
        $t = [System.IO.File]::ReadAllText($us)
        $t = [regex]::Replace($t, 'public const string Owner = "[^"]*";', "public const string Owner = `"$GitHubOwner`";")
        $t = [regex]::Replace($t, 'public const string Repo = "[^"]*";', "public const string Repo = `"$GitHubRepo`";")
        [System.IO.File]::WriteAllText($us, $t, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "  UpdateService now points at $GitHubOwner/$GitHubRepo"
    }
}
$repoLine = if ($GitHubOwner -and $GitHubRepo) { "$GitHubOwner/$GitHubRepo" } else { "your-github-username/your-repo" }
if (-not (Test-Path "$root\release.ps1")) {
    $rel = @'
param([Parameter(Mandatory = $true)][string]$Version)   # three parts, e.g. 1.0.1

$ErrorActionPreference = "Stop"
$repo = "REPO_PLACEHOLDER"
$proj = Join-Path $PSScriptRoot "PrintShop.Maui\PrintShop.Maui.csproj"
$ks   = Join-Path $PSScriptRoot "printshop.keystore"

if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Version must have three parts, like 1.0.1" }
if (-not (Test-Path $ks)) { throw "Keystore not found: $ks  (see the publishing guide, step 1)" }
if (-not $env:PS_KS_PASS) { throw "Set the keystore password first:  `$env:PS_KS_PASS = 'your-password'" }

# bump version name and version code
$text = [System.IO.File]::ReadAllText($proj)
$code = [int]([regex]::Match($text, '<ApplicationVersion>(\d+)</ApplicationVersion>').Groups[1].Value) + 1
$text = [regex]::Replace($text, '<ApplicationDisplayVersion>[^<]*</ApplicationDisplayVersion>', "<ApplicationDisplayVersion>$Version</ApplicationDisplayVersion>")
$text = [regex]::Replace($text, '<ApplicationVersion>\d+</ApplicationVersion>', "<ApplicationVersion>$code</ApplicationVersion>")
[System.IO.File]::WriteAllText($proj, $text)

dotnet publish $proj -f net9.0-android -c Release `
  -p:AndroidKeyStore=true -p:AndroidSigningKeyStore=$ks -p:AndroidSigningKeyAlias=printshop `
  -p:AndroidSigningKeyPass=env:PS_KS_PASS -p:AndroidSigningStorePass=env:PS_KS_PASS
if ($LASTEXITCODE -ne 0) { throw "Publish failed" }

$apk = Get-ChildItem (Split-Path $proj) -Recurse -Filter *-Signed.apk | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $apk) { throw "No signed APK found" }
New-Item -ItemType Directory -Force (Join-Path $PSScriptRoot "releases") | Out-Null
$dest = Join-Path $PSScriptRoot "releases\PrintShop-$Version.apk"
Copy-Item $apk.FullName $dest -Force
Write-Host "APK ready: $dest" -ForegroundColor Green

if (Get-Command gh -ErrorAction SilentlyContinue) {
    $notes = Read-Host "What's new in this version? (one line)"
    gh release create "v$Version" $dest --repo $repo --title "PrintShop $Version" --notes $notes
    Write-Host "Published v$Version to github.com/$repo" -ForegroundColor Green
} else {
    Write-Host "Upload it: github.com/$repo/releases -> Draft a new release -> tag v$Version -> attach the APK -> Publish."
}
'@
    Write-File "$root\release.ps1" ($rel.Replace("REPO_PLACEHOLDER", $repoLine))
} else { Write-Host "  release.ps1 already exists (left unchanged)" }

# clean build output
Get-ChildItem $root -Recurse -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -in 'bin','obj','.vs' } |
    ForEach-Object { Remove-Item $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ""
if ($skipped.Count -gt 0) {
    Write-Host "Some steps were skipped (not fatal):" -ForegroundColor Yellow
    $skipped | ForEach-Object { Write-Host "  - $_" -ForegroundColor Yellow }
}
Write-Host "`nDone. Open PrintShop.sln, wait for the NuGet restore, then Rebuild: Shared, then PrintShop (web), then PrintShop.Maui." -ForegroundColor Green