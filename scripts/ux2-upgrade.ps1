# ux2-upgrade.ps1 - run from the folder that contains PrintShop.sln, with Visual Studio CLOSED
$ErrorActionPreference = "Stop"
$root   = $PSScriptRoot
$shared = Join-Path $root "PrintShop.Shared"
$web    = Join-Path $root "PrintShop"
$maui   = Join-Path $root "PrintShop.Maui"
foreach ($d in $shared, $web, $maui) { if (-not (Test-Path $d)) { throw "Folder not found: $d (put this script next to PrintShop.sln)" } }
foreach ($f in "$shared\Components\Shared\Sheet.razor", "$shared\Services\UpdateService.cs", "$shared\wwwroot\ps.css") {
    if (-not (Test-Path $f)) { throw "Missing $f - run ux-upgrade.ps1 (the previous script) first." }
}
if (Get-Process devenv -ErrorAction SilentlyContinue) { throw "Close Visual Studio first, then run this again." }

function Write-File($path, $text) {
    $dir = Split-Path $path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host ("  wrote   " + $path.Substring($root.Length + 1))
}

# =====================================================================
Write-Host "`n[1/7] Shared services"
# =====================================================================
Write-File "$shared\Services\Accents.cs" @'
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
'@

Write-File "$shared\Services\SettingsService.cs" @'
using System.Globalization;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using PrintShop.Data;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

public class AppPreferences
{
    public string BusinessName { get; set; } = "PrintShop";
    public string Currency { get; set; } = "\u20B1";
    public int LowStockThreshold { get; set; } = 5;
    public string Primary { get; set; } = "#0F766E";
    public string Secondary { get; set; } = "#F59E0B";
    public bool DarkMode { get; set; }
    public bool Compact { get; set; } = true;
    public int Radius { get; set; } = 12;
    public decimal DailyGoal { get; set; } = 500;
    public string FontKey { get; set; } = "inter";
    public int FontScale { get; set; } = 100;

    public bool SetupDone { get; set; }
    public string UserName { get; set; } = "";
    public string UserRole { get; set; } = "Owner";
    public string AvatarKind { get; set; } = "initials";   // initials | icon | photo
    public string AvatarColor { get; set; } = "";
    public string AvatarIcon { get; set; } = "person";
    public string? AvatarPhoto { get; set; }
}

public class SettingsService(IDbContextFactory<AppDbContext> factory)
{
    private const string Key = "preferences";
    private bool _loaded, _setupChecked;

    public AppPreferences Current { get; private set; } = new();
    public event Action? Changed;

    public async Task EnsureLoadedAsync()
    {
        if (_loaded) return;

        await using var db = await factory.CreateDbContextAsync();
        var row = await db.AppSettings.AsNoTracking().FirstOrDefaultAsync(x => x.Key == Key);
        if (row is not null)
        {
            try { Current = JsonSerializer.Deserialize<AppPreferences>(row.Value) ?? new(); }
            catch (JsonException) { Current = new(); }
        }
        _loaded = true;
    }

    public async Task UpdateAsync(Action<AppPreferences> change)
    {
        await EnsureLoadedAsync();

        var next = JsonSerializer.Deserialize<AppPreferences>(JsonSerializer.Serialize(Current)) ?? new();
        change(next);
        var json = JsonSerializer.Serialize(next);

        await using var db = await factory.CreateDbContextAsync();
        var row = await db.AppSettings.FirstOrDefaultAsync(x => x.Key == Key);
        if (row is null) db.AppSettings.Add(new AppSetting { Key = Key, Value = json });
        else row.Value = json;
        await db.SaveChangesAsync();

        Current = next;
        Changed?.Invoke();
    }

    /// <summary>True on a brand-new install. If the database already has records, setup is marked done automatically.</summary>
    public async Task<bool> NeedsSetupAsync()
    {
        await EnsureLoadedAsync();
        if (Current.SetupDone) return false;
        if (_setupChecked) return true;
        _setupChecked = true;

        await using var db = await factory.CreateDbContextAsync();
        var hasData = await db.Sales.AnyAsync() || await db.Expenses.AnyAsync() || await db.Materials.AnyAsync();
        if (hasData)
        {
            await UpdateAsync(p => p.SetupDone = true);
            return false;
        }
        return true;
    }

    public string Money(decimal value) =>
        (value < 0 ? "-" : "") + Current.Currency + Math.Abs(value).ToString("N2", CultureInfo.InvariantCulture);
}
'@

Write-File "$shared\Services\AlertsService.cs" @'
using System.Globalization;
using Microsoft.EntityFrameworkCore;
using PrintShop.Data;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

public record AlertSummary(int LowStock, int OutOfStock, int UnpaidCount, decimal UnpaidAmount, decimal TodaySales, int TodayOrders)
{
    public int Total => LowStock + OutOfStock + UnpaidCount;
    public IReadOnlyList<string> OutNames { get; init; } = Array.Empty<string>();
    public IReadOnlyList<string> LowNames { get; init; } = Array.Empty<string>();
    public DateTime? OldestUnpaid { get; init; }
    public bool HasData { get; init; }
    public DateTime? LastBackupUtc { get; init; }
    public bool BackupDue => HasData && (LastBackupUtc is null || (DateTime.UtcNow - LastBackupUtc.Value).TotalDays >= 14);
}

public sealed class AlertsService(IDbContextFactory<AppDbContext> factory, SettingsService prefs)
{
    private static readonly TimeSpan Ttl = TimeSpan.FromSeconds(8);
    private AlertSummary? _cache;
    private DateTime _at;

    public async Task<AlertSummary> GetAsync(bool force = false)
    {
        if (!force && _cache is { } hit && DateTime.UtcNow - _at < Ttl) return hit;

        await prefs.EnsureLoadedAsync();
        var threshold = prefs.Current.LowStockThreshold;
        await using var db = await factory.CreateDbContextAsync();

        var stock = await db.Materials.AsNoTracking().Select(m => new { m.Name, m.InitialStock, m.UsedStock }).ToListAsync();
        var outNames = new List<string>();
        var lowNames = new List<string>();
        foreach (var m in stock.OrderBy(x => x.Name))
        {
            var remaining = m.InitialStock - m.UsedStock;
            if (remaining <= 0) outNames.Add(m.Name);
            else if (remaining <= threshold) lowNames.Add(m.Name);
        }

        var unpaid = await db.Sales.AsNoTracking().Where(s => s.Status == PaymentStatus.NotPaid)
            .Select(s => new { s.Total, s.Date }).ToListAsync();

        var today = DateTime.Today;
        var tomorrow = today.AddDays(1);
        var todays = await db.Sales.AsNoTracking().Where(s => s.Date >= today && s.Date < tomorrow).Select(s => s.Total).ToListAsync();

        var hasData = await db.Sales.AnyAsync() || await db.Expenses.AnyAsync();
        var backupRow = await db.AppSettings.AsNoTracking().FirstOrDefaultAsync(a => a.Key == "last-backup");
        DateTime? last = backupRow is not null && DateTime.TryParse(backupRow.Value, null, DateTimeStyles.RoundtripKind, out var parsed) ? parsed : null;

        var result = new AlertSummary(lowNames.Count, outNames.Count, unpaid.Count, unpaid.Sum(x => x.Total), todays.Sum(), todays.Count)
        {
            OutNames = outNames,
            LowNames = lowNames,
            OldestUnpaid = unpaid.Count == 0 ? null : unpaid.Min(x => x.Date),
            HasData = hasData,
            LastBackupUtc = last
        };

        _cache = result;
        _at = DateTime.UtcNow;
        return result;
    }
}
'@

Write-File "$shared\Services\IPlatformService.cs" @'
namespace PrintShop.Services;

/// <summary>Things that work differently in the browser and in the Android app.</summary>
public interface IPlatformService
{
    bool IsNative { get; }
    string AppVersion { get; }
    string CacheDirectory { get; }

    /// <summary>Share (Android share sheet) or download (browser).</summary>
    Task SaveFileAsync(string fileName, byte[] data, string mimeType);

    /// <summary>Let the user choose where to save the file (folder picker). Returns false if cancelled.</summary>
    Task<bool> SaveToDeviceAsync(string fileName, byte[] data, string mimeType);

    Task PrintAsync();
    Task<bool> InstallApkAsync(string apkPath);
}
'@

Write-File "$shared\Services\DataService.cs" @'
using System.Globalization;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using PrintShop.Data;
using PrintShop.Data.Entities;

namespace PrintShop.Services;

public sealed record DbInfo(string ConnectionString, string FilePath);

public class DataService(IDbContextFactory<AppDbContext> factory, DbInfo info)
{
    private const string LastBackupKey = "last-backup";

    public (string Path, long Bytes) GetInfo() =>
        (info.FilePath, File.Exists(info.FilePath) ? new FileInfo(info.FilePath).Length : 0);

    private static string BackupFileName() => $"printshop-backup-{DateTime.Now:yyyyMMdd-HHmm}.db";

    /// <summary>A consistent snapshot of the live database (does not record a backup date).</summary>
    public async Task<byte[]> CreateBackupBytesAsync()
    {
        var temp = Path.Combine(Path.GetTempPath(), $"printshop-{Guid.NewGuid():N}.db");
        try
        {
            await using (var src = new SqliteConnection(info.ConnectionString))
            await using (var dst = new SqliteConnection($"Data Source={temp};Pooling=False"))
            {
                await src.OpenAsync();
                await dst.OpenAsync();
                src.BackupDatabase(dst);
            }
            return await File.ReadAllBytesAsync(temp);
        }
        finally { TryDelete(temp); }
    }

    /// <summary>Snapshot + records the backup date (kept for older callers).</summary>
    public async Task<byte[]> BackupAsync()
    {
        var bytes = await CreateBackupBytesAsync();
        await MarkBackupAsync();
        return bytes;
    }

    /// <summary>Lets the user pick a folder / file location. Returns false if they cancelled.</summary>
    public async Task<bool> BackupToDeviceAsync(IPlatformService platform)
    {
        var bytes = await CreateBackupBytesAsync();
        var ok = await platform.SaveToDeviceAsync(BackupFileName(), bytes, "application/octet-stream");
        if (ok) await MarkBackupAsync();
        return ok;
    }

    /// <summary>Opens the share sheet (Android) or downloads the file (browser).</summary>
    public async Task ShareBackupAsync(IPlatformService platform)
    {
        var bytes = await CreateBackupBytesAsync();
        await platform.SaveFileAsync(BackupFileName(), bytes, "application/octet-stream");
        await MarkBackupAsync();
    }

    public async Task<DateTime?> LastBackupAsync()
    {
        await using var db = await factory.CreateDbContextAsync();
        var row = await db.AppSettings.AsNoTracking().FirstOrDefaultAsync(a => a.Key == LastBackupKey);
        return row is not null && DateTime.TryParse(row.Value, null, DateTimeStyles.RoundtripKind, out var d) ? d : null;
    }

    private async Task MarkBackupAsync()
    {
        await using var db = await factory.CreateDbContextAsync();
        var now = DateTime.UtcNow.ToString("O");
        var row = await db.AppSettings.FirstOrDefaultAsync(a => a.Key == LastBackupKey);
        if (row is null) db.AppSettings.Add(new AppSetting { Key = LastBackupKey, Value = now });
        else row.Value = now;
        await db.SaveChangesAsync();
    }

    /// <summary>Replaces ALL data with an uploaded backup. Returns an error message, or null on success.</summary>
    public async Task<string?> RestoreAsync(Stream upload)
    {
        var temp = Path.Combine(Path.GetTempPath(), $"printshop-restore-{Guid.NewGuid():N}.db");
        try
        {
            await using (var fs = File.Create(temp))
                await upload.CopyToAsync(fs);

            await using (var check = new SqliteConnection($"Data Source={temp};Mode=ReadOnly;Pooling=False"))
            {
                await check.OpenAsync();
                await using var cmd = check.CreateCommand();
                cmd.CommandText = "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name IN ('Sales','Expenses','Materials','LookupItems')";
                var found = Convert.ToInt32(await cmd.ExecuteScalarAsync());
                if (found < 4) return "That file doesn't look like a PrintShop backup.";
            }

            await using (var src = new SqliteConnection($"Data Source={temp};Mode=ReadOnly;Pooling=False"))
            await using (var dst = new SqliteConnection(info.ConnectionString))
            {
                await src.OpenAsync();
                await dst.OpenAsync();
                src.BackupDatabase(dst);
            }

            await using var db = await factory.CreateDbContextAsync();
            await db.Database.MigrateAsync();
            return null;
        }
        catch (Exception ex)
        {
            return "Restore failed: " + ex.Message;
        }
        finally { TryDelete(temp); }
    }

    /// <summary>Removes sales, expenses, materials and costings (keeps price list, lists and settings).</summary>
    public async Task ClearBusinessDataAsync()
    {
        await using var db = await factory.CreateDbContextAsync();
        await db.CostingMaterialLines.ExecuteDeleteAsync();
        await db.CostingOperationLines.ExecuteDeleteAsync();
        await db.CostingSheets.ExecuteDeleteAsync();
        await db.Sales.ExecuteDeleteAsync();
        await db.Expenses.ExecuteDeleteAsync();
        await db.Materials.ExecuteDeleteAsync();

        if (!await db.AppSettings.AnyAsync(a => a.Key == "demo-off"))
        {
            db.AppSettings.Add(new AppSetting { Key = "demo-off", Value = "1" });
            await db.SaveChangesAsync();
        }
    }

    private static void TryDelete(string path)
    {
        try { if (File.Exists(path)) File.Delete(path); } catch (IOException) { }
    }
}
'@

# =====================================================================
Write-Host "`n[2/7] Shared components"
# =====================================================================
Write-File "$shared\Components\Shared\Avatar.razor" @'
@implements IDisposable
@inject SettingsService Prefs

<span class="ps-avatar-c" style="@BoxStyle" aria-hidden="true">
    @if (Prefs.Current.AvatarKind == "photo" && !string.IsNullOrEmpty(Prefs.Current.AvatarPhoto))
    {
        <img src="@Prefs.Current.AvatarPhoto" alt="" />
    }
    else if (Prefs.Current.AvatarKind == "icon")
    {
        <MudIcon Icon="@AvatarSet.PathFor(Prefs.Current.AvatarIcon)" Style="@IconStyle" />
    }
    else
    {
        @Initials
    }
</span>

@code {
    [Parameter] public int Size { get; set; } = 36;

    protected override void OnInitialized() => Prefs.Changed += OnChanged;
    private void OnChanged() => _ = InvokeAsync(StateHasChanged);
    public void Dispose() => Prefs.Changed -= OnChanged;

    private string BoxStyle
    {
        get
        {
            var color = Prefs.Current.AvatarColor;
            var bg = string.IsNullOrWhiteSpace(color)
                ? "linear-gradient(135deg,var(--mud-palette-secondary),var(--mud-palette-primary))"
                : color;
            return "width:" + Size + "px;height:" + Size + "px;font-size:" + (Size * 40 / 100) + "px;background:" + bg;
        }
    }

    private string IconStyle => "width:" + (Size * 56 / 100) + "px;height:" + (Size * 56 / 100) + "px";

    private string Initials
    {
        get
        {
            var name = Prefs.Current.UserName;
            if (string.IsNullOrWhiteSpace(name)) name = Prefs.Current.BusinessName;
            var parts = (name ?? "").Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
            if (parts.Length == 0) return "P";
            return parts.Length == 1
                ? parts[0][..1].ToUpperInvariant()
                : (parts[0][..1] + parts[^1][..1]).ToUpperInvariant();
        }
    }
}
'@

Write-File "$shared\Components\Shared\Dropdown.razor" @'
@if (Open)
{
    <div class="ps-dd-backdrop" @onclick="Close"></div>
    <div class="@PanelClass" role="menu" aria-label="@Title">
        @ChildContent
    </div>
}

@code {
    [Parameter] public bool Open { get; set; }
    [Parameter] public EventCallback<bool> OpenChanged { get; set; }
    [Parameter] public string Title { get; set; } = "";
    [Parameter] public bool AlignLeft { get; set; }
    [Parameter] public RenderFragment? ChildContent { get; set; }

    private string PanelClass => AlignLeft ? "ps-dd left" : "ps-dd";
    private Task Close() => OpenChanged.InvokeAsync(false);
}
'@

Write-File "$shared\Components\Shared\DashboardHero.razor" @'
@inject AlertsService Alerts
@inject SettingsService Prefs

<section class="ps-hero">
    <div class="ps-hero-main">
        <span class="ps-hero-eyebrow">@DateTime.Now.ToString("dddd, MMMM d")</span>
        <h1 class="ps-hero-title">@Greeting</h1>
        <div class="ps-hero-actions">
            <a class="ps-hbtn" href="/sales?new=1"><MudIcon Icon="@Icons.Material.Rounded.Add" Size="Size.Small" />New sale</a>
            <a class="ps-hbtn ghost" href="/expenses?new=1">Expense</a>
            <a class="ps-hbtn ghost ps-hide-phone" href="/costing/0">Costing</a>
        </div>
    </div>

    <div class="ps-hero-side">
        <div class="ps-ring" style="--p:@Percent"><span>@Percent%</span></div>
        <div class="ps-hero-goal">
            <span class="ps-hero-eyebrow">Today</span>
            <b>@Prefs.Money(_a.TodaySales)</b>
            <span class="ps-hero-goal-sub">of @Prefs.Money(Prefs.Current.DailyGoal) goal &middot; @_a.TodayOrders orders</span>
        </div>
    </div>
</section>

@code {
    private AlertSummary _a = new(0, 0, 0, 0, 0, 0);

    private string Greeting
    {
        get
        {
            var hello = DateTime.Now.Hour switch { < 12 => "Good morning", < 18 => "Good afternoon", _ => "Good evening" };
            var first = (Prefs.Current.UserName ?? "").Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
            return string.IsNullOrEmpty(first) ? hello + "!" : hello + ", " + first + "!";
        }
    }

    private int Percent
    {
        get
        {
            var goal = Prefs.Current.DailyGoal;
            return goal <= 0 ? 0 : (int)Math.Min(100m, Math.Round(_a.TodaySales / goal * 100m));
        }
    }

    protected override async Task OnInitializedAsync()
    {
        await Prefs.EnsureLoadedAsync();
        try { _a = await Alerts.GetAsync(); }
        catch (Exception) { /* decoration only; never break the dashboard */ }
    }
}
'@

Write-File "$shared\Components\Shared\BackupReminder.razor" @'
@inject AlertsService Alerts
@inject DataService BackupSvc
@inject IPlatformService Platform
@inject ISnackbar Snackbar

@if (_show)
{
    <div class="ps-hint ps-remind">
        <MudIcon Icon="@Icons.Material.Rounded.Backup" Size="Size.Small" />
        <span>@_text</span>
        <MudButton Size="Size.Small" Variant="Variant.Filled" Color="Color.Primary" OnClick="BackupAsync">Back up now</MudButton>
    </div>
}

@code {
    private bool _show;
    private string _text = "";

    protected override async Task OnInitializedAsync()
    {
        var a = await Alerts.GetAsync();
        if (!a.BackupDue) return;

        _text = a.LastBackupUtc is null
            ? "You haven't backed up yet. Your data only lives on this device."
            : "Your last backup was " + (int)(DateTime.UtcNow - a.LastBackupUtc.Value).TotalDays + " days ago.";
        _show = true;
    }

    private async Task BackupAsync()
    {
        try
        {
            if (await BackupSvc.BackupToDeviceAsync(Platform))
            {
                _show = false;
                Snackbar.Add("Backup saved", Severity.Success);
            }
        }
        catch (Exception ex)
        {
            Snackbar.Add("Backup failed: " + ex.Message, Severity.Error);
        }
    }
}
'@

Write-File "$shared\Components\Shared\SettingsProfile.razor" @'
@inject SettingsService Prefs
@inject ISnackbar Snackbar
@inject IJSRuntime JS

<div class="ps-dash" style="margin-top:0">
    <div class="ps-card ps-s8">
        <div class="ps-card-head"><b>Your profile</b><span class="ps-cell-sub">Shown on the dashboard and in the menu</span></div>

        <MudGrid Spacing="2">
            <MudItem xs="12" sm="6">
                <MudTextField T="string" @bind-Value="_name" Label="Your name" Variant="Variant.Outlined" Margin="Margin.Dense" MaxLength="30" Immediate="true" />
            </MudItem>
            <MudItem xs="12" sm="6">
                <MudTextField T="string" @bind-Value="_role" Label="Role (e.g. Owner, Cashier)" Variant="Variant.Outlined" Margin="Margin.Dense" MaxLength="24" />
            </MudItem>
        </MudGrid>
        <div class="ps-form-actions">
            <MudButton Variant="Variant.Filled" Color="Color.Primary" StartIcon="@Icons.Material.Rounded.Save" OnClick="SaveAsync">Save profile</MudButton>
        </div>

        <div class="ps-card-head" style="margin-top:12px"><b>Profile picture</b></div>
        <div class="ps-seg-group">
            <button type="button" class="@Seg("initials")" @onclick="@(() => SetKindAsync("initials"))">Initials</button>
            <button type="button" class="@Seg("icon")" @onclick="@(() => SetKindAsync("icon"))">Icon</button>
            <button type="button" class="@Seg("photo")" @onclick="@(() => SetKindAsync("photo"))">Photo</button>
        </div>

        @if (_ui != "photo")
        {
            <div class="ps-cell-sub" style="margin-top:12px">Colour</div>
            <div class="ps-swatches">
                @foreach (var c in AvatarSet.Colors)
                {
                    <button type="button" class="@(string.Equals(Prefs.Current.AvatarColor, c, StringComparison.OrdinalIgnoreCase) ? "ps-swatch ps-swatch-lg is-on" : "ps-swatch ps-swatch-lg")"
                            style="background:@c" aria-label="Colour" @onclick="@(() => SetColorAsync(c))"></button>
                }
            </div>
        }

        @if (_ui == "icon")
        {
            <div class="ps-cell-sub" style="margin-top:12px">Icon</div>
            <div class="ps-iconpick">
                @foreach (var i in AvatarSet.All)
                {
                    <button type="button" class="@(Prefs.Current.AvatarIcon == i.Key && Prefs.Current.AvatarKind == "icon" ? "is-on" : "")"
                            aria-label="@i.Key" @onclick="@(() => SetIconAsync(i.Key))">
                        <MudIcon Icon="@i.Path" />
                    </button>
                }
            </div>
        }

        @if (_ui == "photo")
        {
            <p class="ps-help" style="margin-top:12px">Pick a picture from your device. It is cropped to a square and stored only on this device.</p>
            <div style="display:flex;gap:10px;flex-wrap:wrap;align-items:center">
                <label class="ps-filebtn">
                    <MudIcon Icon="@Icons.Material.Rounded.PhotoCamera" Size="Size.Small" />
                    Choose photo
                    <InputFile OnChange="OnPhoto" accept="image/*" class="ps-hidden" />
                </label>
                @if (!string.IsNullOrEmpty(Prefs.Current.AvatarPhoto))
                {
                    <MudButton Variant="Variant.Text" Color="Color.Error" OnClick="RemovePhotoAsync">Remove photo</MudButton>
                }
            </div>
        }
    </div>

    <div class="ps-s4 ps-stack">
        <div class="ps-card" style="display:grid;place-items:center;gap:10px;padding:24px">
            <Avatar Size="96" />
            <b>@(string.IsNullOrWhiteSpace(_name) ? "Your name" : _name)</b>
            <span class="ps-cell-sub">@(string.IsNullOrWhiteSpace(_role) ? "Owner" : _role) &middot; @Prefs.Current.BusinessName</span>
        </div>
    </div>
</div>

@code {
    private string _name = "", _role = "", _ui = "initials";

    protected override async Task OnInitializedAsync()
    {
        await Prefs.EnsureLoadedAsync();
        _name = Prefs.Current.UserName;
        _role = Prefs.Current.UserRole;
        _ui = Prefs.Current.AvatarKind;
    }

    private string Seg(string kind) => _ui == kind ? "ps-seg is-on" : "ps-seg";

    private async Task SaveAsync()
    {
        await Prefs.UpdateAsync(p =>
        {
            p.UserName = (_name ?? "").Trim();
            p.UserRole = string.IsNullOrWhiteSpace(_role) ? "Owner" : _role.Trim();
        });
        Snackbar.Add("Profile saved", Severity.Success);
    }

    private async Task SetKindAsync(string kind)
    {
        _ui = kind;
        if (kind == "photo" && string.IsNullOrEmpty(Prefs.Current.AvatarPhoto)) return;   // wait for an upload
        await Prefs.UpdateAsync(p => p.AvatarKind = kind);
    }

    private Task SetColorAsync(string color) => Prefs.UpdateAsync(p => p.AvatarColor = color);
    private Task SetIconAsync(string key) => Prefs.UpdateAsync(p => { p.AvatarIcon = key; p.AvatarKind = "icon"; });

    private async Task RemovePhotoAsync()
    {
        _ui = "initials";
        await Prefs.UpdateAsync(p => { p.AvatarPhoto = null; p.AvatarKind = "initials"; });
    }

    private async Task OnPhoto(InputFileChangeEventArgs e)
    {
        try
        {
            await using var stream = e.File.OpenReadStream(maxAllowedSize: 12 * 1024 * 1024);
            using var reference = new DotNetStreamReference(stream);
            var url = await JS.InvokeAsync<string>("psImageToDataUrl", reference, 192);
            await Prefs.UpdateAsync(p => { p.AvatarPhoto = url; p.AvatarKind = "photo"; });
            _ui = "photo";
        }
        catch (Exception ex)
        {
            Snackbar.Add("Couldn't use that picture: " + ex.Message, Severity.Error);
        }
    }
}
'@

Write-File "$shared\Components\Shared\SettingsData.razor" @'
@using System.Net.NetworkInformation
@using System.Net.Sockets
@inject DataService BackupSvc
@inject IDialogService Dialogs
@inject ISnackbar Snackbar
@inject IPlatformService Platform
@inject NavigationManager Nav

<div class="ps-dash" style="margin-top:0">

    <div class="ps-s8 ps-stack">
        <div class="ps-card">
            <div class="ps-card-head"><b>Backup</b><span class="ps-cell-sub">@LastBackupText</span></div>
            <p class="ps-help">Your records live on this device. Save a backup copy somewhere safe (a folder, Drive or an SD card) so you can restore it after a reset or on a new phone.</p>
            <div style="display:flex;gap:10px;flex-wrap:wrap">
                <MudButton Variant="Variant.Filled" Color="Color.Primary" StartIcon="@Icons.Material.Rounded.FolderOpen"
                           OnClick="SaveToFolderAsync" Disabled="_busy">Save to device folder</MudButton>
                <MudButton Variant="Variant.Outlined" Color="Color.Primary" StartIcon="@Icons.Material.Rounded.Share"
                           OnClick="ShareAsync" Disabled="_busy">@(Platform.IsNative ? "Share backup" : "Download backup")</MudButton>
            </div>
            <p class="ps-help" style="margin:12px 0 0">Database file &middot; @Size(_info.Bytes)</p>
        </div>

        <div class="ps-card">
            <div class="ps-card-head"><b>Restore</b></div>
            <p class="ps-help">Replace everything with a backup file. This cannot be undone.</p>
            <label class="ps-filebtn">
                <MudIcon Icon="@Icons.Material.Rounded.Restore" Size="Size.Small" />
                Restore from a backup
                <InputFile OnChange="OnRestore" accept=".db,.sqlite,.sqlite3" class="ps-hidden" />
            </label>
        </div>

        <div class="ps-card">
            <div class="ps-card-head"><b>Import from Excel</b></div>
            <p class="ps-help">Bring in your existing spreadsheet (materials, sales and expenses). You see a preview first and duplicates are skipped.</p>
            <MudButton Href="/import" Variant="Variant.Outlined" Color="Color.Primary" StartIcon="@Icons.Material.Rounded.CloudUpload">Open the import page</MudButton>
        </div>
    </div>

    <div class="ps-s4 ps-stack">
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
            <p class="ps-help">Removes all sales, expenses, materials and costings. Your price list, lists and settings stay. Save a backup first.</p>
            <MudButton Variant="Variant.Outlined" Color="Color.Error" FullWidth="true" StartIcon="@Icons.Material.Rounded.DeleteForever"
                       OnClick="ClearAsync" Disabled="_busy">Clear business data</MudButton>
        </div>
    </div>
</div>

@code {
    private (string Path, long Bytes) _info;
    private List<string> _urls = new();
    private DateTime? _last;
    private bool _busy;

    private string LastBackupText => _last is null ? "Never backed up" : "Last backup " + _last.Value.ToLocalTime().ToString("MMM d, h:mm tt");

    protected override async Task OnInitializedAsync()
    {
        _info = BackupSvc.GetInfo();
        if (!Platform.IsNative) _urls = LanUrls();
        _last = await BackupSvc.LastBackupAsync();
    }

    private async Task SaveToFolderAsync()
    {
        _busy = true;
        try
        {
            if (await BackupSvc.BackupToDeviceAsync(Platform))
            {
                Snackbar.Add("Backup saved", Severity.Success);
                _last = await BackupSvc.LastBackupAsync();
            }
        }
        catch (Exception ex) { Snackbar.Add("Backup failed: " + ex.Message, Severity.Error); }
        finally { _busy = false; }
    }

    private async Task ShareAsync()
    {
        _busy = true;
        try
        {
            await BackupSvc.ShareBackupAsync(Platform);
            _last = await BackupSvc.LastBackupAsync();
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
        if (!await ConfirmAsync("Restore backup", $"Replace ALL current data with \"{file.Name}\"? This cannot be undone. Save a backup first if unsure.", "Restore")) return;

        _busy = true;
        try
        {
            await using var stream = file.OpenReadStream(maxAllowedSize: 200 * 1024 * 1024);
            var error = await BackupSvc.RestoreAsync(stream);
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
            await BackupSvc.ClearBusinessDataAsync();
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

# =====================================================================
Write-Host "`n[3/7] Layout"
# =====================================================================
Write-File "$shared\Components\Layout\MainLayout.razor" @'
@inherits LayoutComponentBase
@implements IDisposable
@using System.Globalization
@inject SettingsService Prefs
@inject AlertsService Alerts
@inject UpdateService Updates
@inject IPlatformService Platform
@inject DataService BackupSvc
@inject NavigationManager Nav
@inject IJSRuntime JS
@inject ISnackbar Snackbar

<MudThemeProvider Theme="_theme" IsDarkMode="Prefs.Current.DarkMode" />
<MudPopoverProvider />
<MudDialogProvider />
<MudSnackbarProvider />
<style>@_themeCss</style>

@if (IsWelcome)
{
    <main class="ps-welcome-host">@Body</main>
}
else
{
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

                @* ---- quick add (desktop) ---- *@
                <div class="ps-dd-wrap ps-hide-phone">
                    <button type="button" class="ps-qa" @onclick="ToggleQuickMenu">
                        <MudIcon Icon="@Icons.Material.Rounded.Add" Size="Size.Small" /><span>New</span>
                    </button>
                    <Dropdown @bind-Open="_qaOpen" Title="Quick add">
                        <div class="ps-dd-head"><b>Quick add</b></div>
                        @foreach (var q in Quick)
                        {
                            <a class="ps-dd-item" href="@q.Href" @onclick="CloseAll">
                                <MudIcon Icon="@q.Icon" Size="Size.Small" /><span>@q.Title</span>
                            </a>
                        }
                    </Dropdown>
                </div>

                @* ---- notifications ---- *@
                <div class="ps-dd-wrap">
                    <button type="button" class="ps-iconbtn" aria-label="Notifications" @onclick="ToggleBell">
                        <MudIcon Icon="@Icons.Material.Rounded.Notifications" />
                        @if (_notes.Count > 0)
                        {
                            <span class="ps-bell-dot">@(_notes.Count > 9 ? "9+" : _notes.Count.ToString())</span>
                        }
                    </button>
                    <Dropdown @bind-Open="_bellOpen" Title="Notifications">
                        <div class="ps-dd-head">
                            <b>Notifications</b>
                            <span class="ps-cell-sub">@(_notes.Count == 0 ? "All clear" : _notes.Count + " need attention")</span>
                        </div>
                        @if (_notes.Count == 0)
                        {
                            <div class="ps-dd-empty">
                                <MudIcon Icon="@Icons.Material.Rounded.CheckCircle" Color="Color.Success" />
                                <b>You're all caught up</b>
                                <span class="ps-cell-sub">No unpaid orders, stock alerts or updates right now.</span>
                            </div>
                        }
                        @foreach (var n in _notes)
                        {
                            <div class="ps-note ps-tone-@n.Tone">
                                <span class="ps-note-ico"><MudIcon Icon="@n.Icon" Size="Size.Small" /></span>
                                <div class="ps-note-body">
                                    <b>@n.Title</b>
                                    @if (!string.IsNullOrEmpty(n.Detail))
                                    {
                                        <span class="ps-cell-sub">@n.Detail</span>
                                    }
                                </div>
                                @if (n.Href is not null)
                                {
                                    <a class="ps-note-act" href="@n.Href" @onclick="CloseAll">@n.Action</a>
                                }
                                else
                                {
                                    <button type="button" class="ps-note-act" @onclick="@(() => RunNoteAsync(n))">@n.Action</button>
                                }
                            </div>
                        }
                    </Dropdown>
                </div>

                <MudIconButton Icon="@(Prefs.Current.DarkMode ? Icons.Material.Rounded.LightMode : Icons.Material.Rounded.DarkMode)"
                               OnClick="ToggleDark" aria-label="Toggle dark mode" Class="ps-hide-phone" />

                @* ---- profile ---- *@
                <div class="ps-dd-wrap">
                    <button type="button" class="ps-avatar-btn" aria-label="Profile" @onclick="ToggleProfile"><Avatar Size="34" /></button>
                    <Dropdown @bind-Open="_profOpen" Title="Profile">
                        <div class="ps-prof-head">
                            <Avatar Size="52" />
                            <div class="ps-prof-who">
                                <b>@(string.IsNullOrWhiteSpace(Prefs.Current.UserName) ? "Your profile" : Prefs.Current.UserName)</b>
                                <span class="ps-cell-sub">@Prefs.Current.UserRole &middot; @Prefs.Current.BusinessName</span>
                            </div>
                        </div>
                        <div class="ps-dd-sep"></div>
                        <a class="ps-dd-item" href="/settings?tab=profile" @onclick="CloseAll"><MudIcon Icon="@Icons.Material.Rounded.Person" Size="Size.Small" /><span>Edit profile</span></a>
                        <a class="ps-dd-item" href="/settings?tab=look" @onclick="CloseAll"><MudIcon Icon="@Icons.Material.Rounded.Palette" Size="Size.Small" /><span>Appearance &amp; font</span></a>
                        <button type="button" class="ps-dd-item" @onclick="BackupNowAsync"><MudIcon Icon="@Icons.Material.Rounded.Backup" Size="Size.Small" /><span>Back up now</span></button>
                        <button type="button" class="ps-dd-item" @onclick="ToggleDarkAndClose">
                            <MudIcon Icon="@(Prefs.Current.DarkMode ? Icons.Material.Rounded.LightMode : Icons.Material.Rounded.DarkMode)" Size="Size.Small" />
                            <span>Dark mode</span><span class="ps-dd-state">@(Prefs.Current.DarkMode ? "On" : "Off")</span>
                        </button>
                        <div class="ps-dd-sep"></div>
                        <a class="ps-dd-item" href="/settings" @onclick="CloseAll"><MudIcon Icon="@Icons.Material.Rounded.Settings" Size="Size.Small" /><span>Settings</span></a>
                        <a class="ps-dd-item" href="/settings?tab=about" @onclick="CloseAll"><MudIcon Icon="@Icons.Material.Rounded.SystemUpdate" Size="Size.Small" /><span>About &amp; updates</span></a>
                    </Dropdown>
                </div>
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

        @if (ShowFab)
        {
            <button type="button" class="ps-fab ps-noprint" @onclick="OpenQuick" aria-label="Quick add">
                <MudIcon Icon="@Icons.Material.Rounded.Add" />
            </button>
        }

        <Sheet @bind-Open="_moreOpen" Title="More">
            <div class="ps-sheet-grid">
                @foreach (var item in MoreItems)
                {
                    <a class="ps-tile" href="@item.Href" @onclick="CloseAll">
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
                    <a class="ps-tile" href="@q.Href" @onclick="CloseAll">
                        <span class="ps-tile-ico"><MudIcon Icon="@q.Icon" /></span>
                        <span>@q.Title</span>
                    </a>
                }
            </div>
        </Sheet>
    </div>
}

<div id="blazor-error-ui" data-nosnippet>
    An unhandled error has occurred.
    <a href="." class="reload">Reload</a>
    <span class="dismiss">x</span>
</div>

@code {
    private sealed record NavItem(string Title, string Href, string Icon, NavLinkMatch Match = NavLinkMatch.Prefix);
    private sealed record Section(string Title, NavItem[] Items);
    private sealed record Note(string Icon, string Tone, string Title, string Detail, string Action, string? Href, Func<Task>? Click);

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

    // the quick-add button is only shown on these pages
    private static readonly string[] FabPaths = ["/", "/sales", "/expenses", "/inventory", "/prices", "/reports", "/costing"];

    private static IEnumerable<NavItem> AllItems => Sections.SelectMany(s => s.Items);
    private static NavItem[] MoreItems =>
        AllItems.Where(i => i.Href is not ("/" or "/sales" or "/expenses" or "/inventory")).ToArray();

    private MudTheme _theme = new();
    private MarkupString _themeCss;
    private AlertSummary _alerts = new(0, 0, 0, 0, 0, 0);
    private List<Note> _notes = new();
    private ErrorBoundary? _boundary;
    private bool _collapsed, _moreOpen, _quickOpen, _qaOpen, _bellOpen, _profOpen;

    private string ShellClass => _collapsed ? "ps-shell is-collapsed" : "ps-shell";
    private string CurrentPath => "/" + Nav.ToBaseRelativePath(Nav.Uri).Split('?', '#')[0].Trim('/');
    private bool IsWelcome => CurrentPath.StartsWith("/welcome", StringComparison.OrdinalIgnoreCase);
    private bool ShowFab => FabPaths.Contains(CurrentPath, StringComparer.OrdinalIgnoreCase);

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

        if (!IsWelcome && await Prefs.NeedsSetupAsync())
        {
            Nav.NavigateTo("/welcome", replace: true);
            return;
        }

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
        CloseAll();
        if (!IsWelcome && await Prefs.NeedsSetupAsync())
        {
            Nav.NavigateTo("/welcome", replace: true);
            return;
        }
        _boundary?.Recover();
        await RefreshAlertsAsync();
        try { await JS.InvokeVoidAsync("psScrollTop"); } catch (Exception) { }
    });

    private async Task RefreshAlertsAsync()
    {
        if (!IsWelcome)
        {
            try { _alerts = await Alerts.GetAsync(force: true); }
            catch (Exception) { /* the bell is optional; never break a page because of it */ }
            RebuildNotes();
        }
        StateHasChanged();
    }

    private async Task CheckUpdateQuietlyAsync()
    {
        try { await Updates.CheckAsync(); }
        catch (Exception) { /* offline or no release yet */ }
        RebuildNotes();
        await InvokeAsync(StateHasChanged);
    }

    private void RebuildNotes()
    {
        var list = new List<Note>();
        var a = _alerts;

        if (a.OutOfStock > 0)
            list.Add(new Note(Icons.Material.Rounded.Block, "error", a.OutOfStock + " material(s) out of stock", Names(a.OutNames), "Restock", "/inventory", null));
        if (a.LowStock > 0)
            list.Add(new Note(Icons.Material.Rounded.Warning, "warning", a.LowStock + " material(s) running low", Names(a.LowNames), "Review", "/inventory", null));
        if (a.UnpaidCount > 0)
        {
            var detail = Prefs.Money(a.UnpaidAmount) + " to collect";
            if (a.OldestUnpaid is { } d) detail += " \u00B7 oldest from " + d.ToString("MMM d", CultureInfo.InvariantCulture);
            list.Add(new Note(Icons.Material.Rounded.Schedule, "warning", a.UnpaidCount + " unpaid order(s)", detail, "Collect", "/sales", null));
        }
        if (a.BackupDue)
        {
            var detail = a.LastBackupUtc is null
                ? "You have never backed up."
                : "Last backup " + (int)(DateTime.UtcNow - a.LastBackupUtc.Value).TotalDays + " days ago.";
            list.Add(new Note(Icons.Material.Rounded.Backup, "info", "Back up your data", detail, "Back up now", null, BackupNowAsync));
        }
        if (Updates.Available is { } u)
            list.Add(new Note(Icons.Material.Rounded.SystemUpdate, "primary", "Version " + u.Version + " is available", FirstLine(u.Notes), "Update", "/settings?tab=about", null));

        _notes = list;
    }

    private static string Names(IReadOnlyList<string> names) =>
        names.Count == 0 ? "" : string.Join(", ", names.Take(3)) + (names.Count > 3 ? " +" + (names.Count - 3) + " more" : "");

    private static string FirstLine(string? s)
    {
        if (string.IsNullOrWhiteSpace(s)) return "Open About to download and install it.";
        var line = s.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).FirstOrDefault() ?? "";
        return line.Length > 90 ? line[..90] + "..." : line;
    }

    private async Task RunNoteAsync(Note n)
    {
        CloseAll();
        if (n.Click is not null) await n.Click();
    }

    private async Task BackupNowAsync()
    {
        CloseAll();
        try
        {
            if (await BackupSvc.BackupToDeviceAsync(Platform))
            {
                Snackbar.Add("Backup saved", Severity.Success);
                await RefreshAlertsAsync();
            }
        }
        catch (Exception ex)
        {
            Snackbar.Add("Backup failed: " + ex.Message, Severity.Error);
        }
    }

    private void ToggleCollapse() => _collapsed = !_collapsed;
    private Task ToggleDark() => Prefs.UpdateAsync(p => p.DarkMode = !p.DarkMode);
    private async Task ToggleDarkAndClose() { CloseAll(); await ToggleDark(); }
    private void Recover() => _boundary?.Recover();

    private void ToggleQuickMenu() { var open = !_qaOpen; CloseAll(); _qaOpen = open; }
    private void ToggleBell() { var open = !_bellOpen; CloseAll(); _bellOpen = open; }
    private void ToggleProfile() { var open = !_profOpen; CloseAll(); _profOpen = open; }
    private void OpenMore() { CloseAll(); _moreOpen = true; }
    private void OpenQuick() { CloseAll(); _quickOpen = true; }
    private void CloseAll() { _moreOpen = _quickOpen = _qaOpen = _bellOpen = _profOpen = false; }

    private MudTheme BuildTheme()
    {
        var p = Prefs.Current;
        var scale = (Math.Clamp(p.FontScale, 85, 140) / 100.0).ToString("0.###", CultureInfo.InvariantCulture);
        _themeCss = new MarkupString(":root{--ps-font:" + Fonts.Get(p.FontKey).Stack + ";--ps-scale:" + scale + "}");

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

# =====================================================================
Write-Host "`n[4/7] Pages (Welcome, Home, Settings)"
# =====================================================================
Write-File "$shared\Components\Pages\Welcome.razor" @'
@page "/welcome"
@inject SettingsService Prefs
@inject IDbContextFactory<AppDbContext> Factory
@inject NavigationManager Nav
@inject ISnackbar Snackbar

<PageTitle>Welcome</PageTitle>

<div class="ps-wz">
    <div class="ps-wz-top">
        <AppIcon Boxed="true" Size="36" />
        <b>PrintShop</b>
        <span class="ps-spacer"></span>
        <button type="button" class="ps-wz-skip" @onclick="SkipAsync">Skip</button>
    </div>

    @if (_step > 0)
    {
        <div class="ps-wz-progress"><i style="width:@(Math.Min(_step, 4) * 25)%"></i></div>
    }

    <div class="ps-wz-card" @key="_step">
        @switch (_step)
        {
            case 0:
                <div class="ps-wz-hero">
                    <AppIcon Boxed="true" Size="88" />
                    <h1 class="ps-wz-title">Welcome to PrintShop</h1>
                    <p class="ps-wz-sub">Let's set up your print shop. It takes less than a minute.</p>
                </div>
                <div class="ps-wz-actions">
                    <MudButton Variant="Variant.Filled" Color="Color.Primary" OnClick="Next" EndIcon="@Icons.Material.Rounded.ArrowForward">Get started</MudButton>
                </div>
                break;

            case 1:
                <div>
                    <h1 class="ps-wz-title">Your business</h1>
                    <p class="ps-wz-sub">What should we call your shop?</p>
                </div>
                <MudTextField T="string" @bind-Value="_business" Label="Business name" Variant="Variant.Outlined" MaxLength="40" Immediate="true" AutoFocus="true" />
                <div class="ps-field">
                    <label>Currency</label>
                    <div class="ps-seg-group">
                        @foreach (var c in Currencies)
                        {
                            <button type="button" class="@(_currency == c ? "ps-seg is-on" : "ps-seg")" @onclick="@(() => _currency = c)">@c</button>
                        }
                    </div>
                </div>
                <MudNumericField T="decimal" @bind-Value="_goal" Label="Daily sales goal" Variant="Variant.Outlined" Min="0" Immediate="true"
                                 HelperText="Used for the progress ring on your dashboard" />
                @if (_error is not null) { <div class="ps-hint ps-hint-err">@_error</div> }
                <div class="ps-wz-actions">
                    <MudButton Variant="Variant.Outlined" OnClick="Back">Back</MudButton>
                    <MudButton Variant="Variant.Filled" Color="Color.Primary" OnClick="Next">Next</MudButton>
                </div>
                break;

            case 2:
                <div>
                    <h1 class="ps-wz-title">About you</h1>
                    <p class="ps-wz-sub">Your name appears on the dashboard and in the menu.</p>
                </div>
                <div style="display:grid;place-items:center;padding:6px 0">
                    <div class="ps-avatar-c" style="@PreviewStyle">@PreviewInitials</div>
                </div>
                <MudTextField T="string" @bind-Value="_user" Label="Your name" Variant="Variant.Outlined" MaxLength="30" Immediate="true" AutoFocus="true" />
                <MudTextField T="string" @bind-Value="_role" Label="Role (optional, e.g. Owner)" Variant="Variant.Outlined" MaxLength="24" />
                <div class="ps-swatches" style="justify-content:center">
                    @foreach (var c in AvatarSet.Colors)
                    {
                        <button type="button" class="@(_avatarColor == c ? "ps-swatch ps-swatch-lg is-on" : "ps-swatch ps-swatch-lg")" style="background:@c" aria-label="Colour" @onclick="@(() => _avatarColor = c)"></button>
                    }
                </div>
                @if (_error is not null) { <div class="ps-hint ps-hint-err">@_error</div> }
                <div class="ps-wz-actions">
                    <MudButton Variant="Variant.Outlined" OnClick="Back">Back</MudButton>
                    <MudButton Variant="Variant.Filled" Color="Color.Primary" OnClick="Next">Next</MudButton>
                </div>
                break;

            case 3:
                <div>
                    <h1 class="ps-wz-title">Make it yours</h1>
                    <p class="ps-wz-sub">Pick a colour and decide how to start.</p>
                </div>
                <div class="ps-swatches">
                    @foreach (var a in Accents.All)
                    {
                        <button type="button" class="@(string.Equals(a.Primary, Prefs.Current.Primary, StringComparison.OrdinalIgnoreCase) ? "ps-swatch ps-swatch-lg is-on" : "ps-swatch ps-swatch-lg")"
                                style="background:@a.Primary" title="@a.Name" @onclick="@(() => SetAccent(a))"></button>
                    }
                </div>
                <MudSwitch T="bool" Value="Prefs.Current.DarkMode" ValueChanged="SetDark" Color="Color.Primary" Label="Dark mode" />

                <div class="ps-cell-sub" style="margin-top:6px">How do you want to start?</div>
                <button type="button" class="@Choice("fresh")" @onclick="@(() => _data = "fresh")">
                    <MudIcon Icon="@Icons.Material.Rounded.AutoAwesome" />
                    <span><b>Start fresh</b><small>An empty shop, ready for your first sale.</small></span>
                </button>
                <button type="button" class="@Choice("import")" @onclick="@(() => _data = "import")">
                    <MudIcon Icon="@Icons.Material.Rounded.CloudUpload" />
                    <span><b>Import my Excel file</b><small>Bring in materials, sales and expenses.</small></span>
                </button>
                <button type="button" class="@Choice("sample")" @onclick="@(() => _data = "sample")">
                    <MudIcon Icon="@Icons.Material.Rounded.Science" />
                    <span><b>Try it with sample data</b><small>See how everything looks. You can clear it later.</small></span>
                </button>
                <div class="ps-wz-actions">
                    <MudButton Variant="Variant.Outlined" OnClick="Back">Back</MudButton>
                    <MudButton Variant="Variant.Filled" Color="Color.Primary" OnClick="Next">Next</MudButton>
                </div>
                break;

            default:
                <div class="ps-wz-hero">
                    <div class="ps-wz-done"><MudIcon Icon="@Icons.Material.Rounded.Check" Size="Size.Large" /></div>
                    <h1 class="ps-wz-title">You're all set, @FirstName!</h1>
                    <p class="ps-wz-sub">@_business is ready to go.</p>
                </div>
                <div class="ps-card">
                    <div class="ps-sum"><span>Business</span><b>@_business</b></div>
                    <div class="ps-sum"><span>You</span><b>@_user @(string.IsNullOrWhiteSpace(_role) ? "" : "(" + _role + ")")</b></div>
                    <div class="ps-sum"><span>Currency</span><b>@_currency</b></div>
                    <div class="ps-sum"><span>Start</span><b>@DataLabel</b></div>
                </div>
                <div class="ps-wz-actions">
                    <MudButton Variant="Variant.Outlined" OnClick="Back" Disabled="_busy">Back</MudButton>
                    <MudButton Variant="Variant.Filled" Color="Color.Primary" OnClick="FinishAsync" Disabled="_busy">Start using PrintShop</MudButton>
                </div>
                break;
        }
    </div>
</div>

@code {
    [Parameter, SupplyParameterFromQuery(Name = "redo")] public string? Redo { get; set; }

    private static readonly string[] Currencies = ["\u20B1", "$", "\u20AC", "\u00A3", "\u00A5", "RM", "Rp"];

    private int _step;
    private string _business = "", _currency = "\u20B1", _user = "", _role = "Owner", _avatarColor = "#0F766E", _data = "fresh";
    private decimal _goal = 500;
    private string? _error;
    private bool _busy;

    private string FirstName => (_user ?? "").Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault() ?? "friend";
    private string DataLabel => _data switch { "import" => "Import my Excel file", "sample" => "Sample data", _ => "Fresh and empty" };
    private string Choice(string key) => _data == key ? "ps-choice is-on" : "ps-choice";
    private string PreviewStyle => "width:84px;height:84px;font-size:32px;background:" + _avatarColor;

    private string PreviewInitials
    {
        get
        {
            var parts = (_user ?? "").Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
            if (parts.Length == 0) return "?";
            return parts.Length == 1 ? parts[0][..1].ToUpperInvariant() : (parts[0][..1] + parts[^1][..1]).ToUpperInvariant();
        }
    }

    protected override async Task OnInitializedAsync()
    {
        await Prefs.EnsureLoadedAsync();
        var p = Prefs.Current;

        if (p.SetupDone && Redo != "1")
        {
            Nav.NavigateTo("/", replace: true);
            return;
        }

        _business = p.BusinessName == "PrintShop" ? "" : p.BusinessName;
        _currency = p.Currency;
        _goal = p.DailyGoal;
        _user = p.UserName;
        _role = string.IsNullOrWhiteSpace(p.UserRole) ? "Owner" : p.UserRole;
        if (!string.IsNullOrWhiteSpace(p.AvatarColor)) _avatarColor = p.AvatarColor;
    }

    private void Next()
    {
        _error = null;
        if (_step == 1 && string.IsNullOrWhiteSpace(_business)) { _error = "Please enter your business name."; return; }
        if (_step == 2 && string.IsNullOrWhiteSpace(_user)) { _error = "Please enter your name."; return; }
        _step++;
    }

    private void Back()
    {
        _error = null;
        if (_step > 0) _step--;
    }

    private Task SetAccent(Accents.Option a) => Prefs.UpdateAsync(p => { p.Primary = a.Primary; p.Secondary = a.Secondary; });
    private Task SetDark(bool on) => Prefs.UpdateAsync(p => p.DarkMode = on);

    private async Task SkipAsync()
    {
        await Prefs.UpdateAsync(p => p.SetupDone = true);
        Nav.NavigateTo("/", replace: true);
    }

    private async Task FinishAsync()
    {
        _busy = true;
        try
        {
            await Prefs.UpdateAsync(p =>
            {
                p.BusinessName = _business.Trim();
                p.Currency = _currency;
                p.DailyGoal = Math.Max(0, _goal);
                p.UserName = _user.Trim();
                p.UserRole = string.IsNullOrWhiteSpace(_role) ? "Owner" : _role.Trim();
                p.AvatarColor = _avatarColor;
                p.SetupDone = true;
            });

            await using var db = await Factory.CreateDbContextAsync();
            if (_data == "sample")
            {
                await DbSeeder.SeedAsync(db, true);
                await CostingSeed.SeedAsync(db);
            }
            else if (!await db.AppSettings.AnyAsync(a => a.Key == "demo-off"))
            {
                db.AppSettings.Add(new AppSetting { Key = "demo-off", Value = "1" });
                await db.SaveChangesAsync();
            }

            Nav.NavigateTo(_data == "import" ? "/import" : "/", replace: true);
        }
        catch (Exception ex)
        {
            Snackbar.Add("Couldn't finish setup: " + ex.GetBaseException().Message, Severity.Error);
            _busy = false;
        }
    }
}
'@

Write-File "$shared\Components\Pages\Home.razor" @'
@page "/"
@using System.Globalization
@inject IDbContextFactory<AppDbContext> Factory
@inject SettingsService Prefs
@inject ISnackbar Snackbar

<PageTitle>Dashboard</PageTitle>

<DashboardHero />
<OnboardingCard />
<BackupReminder />

<div class="ps-toolbar ps-dash-toolbar">
    <PeriodPicker @bind-Year="_year" @bind-Year:after="LoadAsync" @bind-Month="_month" @bind-Month:after="Compute" AvailableYears="_years" />
</div>

@if (_loading)
{
    <PageSkeleton Cards="4" Rows="3" />
}
else
{
    <div class="ps-stats ps-kpis">
        <StatCard Title="Sales" Value="@Prefs.Money(_salesTotal)" Hint="@OrdersHint" Icon="@Icons.Material.Rounded.Payments" Tone="primary" Href="/sales" Spark="_mSales" />
        <StatCard Title="Expenses" Value="@Prefs.Money(_expTotal)" Icon="@Icons.Material.Rounded.ReceiptLong" Tone="warning" Href="/expenses" Spark="_mExp" />
        <StatCard Title="@ProfitTitle" Value="@Prefs.Money(_profit)" Hint="@MarginHint" Icon="@Icons.Material.Rounded.TrendingUp" Tone="@ProfitTone" Href="/reports" />
        <StatCard Title="Unpaid" Value="@Prefs.Money(_unpaidTotal)" Hint="@UnpaidHint" Icon="@Icons.Material.Rounded.Schedule" Tone="@(_unpaid.Count > 0 ? "warning" : "success")" Href="/sales" />
        <StatCard Title="Average order" Value="@Prefs.Money(_avg)" Icon="@Icons.Material.Rounded.ShoppingCart" Tone="info" Href="/sales" />
        <StatCard Title="Stock alerts" Value="@_lowItems.Count.ToString()" Icon="@Icons.Material.Rounded.Inventory2" Tone="@(_lowItems.Count > 0 ? "error" : "success")" Href="/inventory" />
    </div>

    <div class="ps-dash">
        <div class="ps-card ps-s8">
            <div class="ps-card-head"><b>Sales vs expenses</b><span class="ps-cell-sub">@_year</span></div>
            <MonthlyChart Sales="_mSales" Expenses="_mExp" Currency="@Prefs.Current.Currency" />
        </div>

        <div class="ps-card ps-s4">
            <div class="ps-card-head"><b>Unpaid orders</b><a class="ps-cell-sub" href="/sales">View all</a></div>
            @if (_unpaid.Count == 0)
            {
                <div class="ps-empty-inline">Everything is paid. Nice!</div>
            }
            @foreach (var s in _unpaid.Take(4))
            {
                <div class="ps-mini">
                    <div class="ps-cell-main">
                        <b>@s.CustomerName</b>
                        <span class="ps-cell-sub">@s.OrderName &middot; @D(s.Date)</span>
                    </div>
                    <div class="ps-mini-right">
                        <span class="ps-money">@Prefs.Money(s.Total)</span>
                        <MudIconButton Icon="@Icons.Material.Rounded.CheckCircle" Size="Size.Small" Color="Color.Success"
                                       OnClick="@(() => MarkPaidAsync(s))" aria-label="Mark as paid" />
                    </div>
                </div>
            }
        </div>

        <div class="ps-card ps-s4">
            <div class="ps-card-head"><b>Stock alerts</b><a class="ps-cell-sub" href="/inventory">Inventory</a></div>
            @if (_lowItems.Count == 0)
            {
                <div class="ps-empty-inline">All materials are well stocked.</div>
            }
            @foreach (var m in _lowItems.Take(4))
            {
                var level = m.GetLevel(Prefs.Current.LowStockThreshold);
                <div class="ps-mini">
                    <div class="ps-cell-main">
                        <b>@m.Name</b>
                        <span class="ps-cell-sub">@Num(m.Remaining) of @Num(m.InitialStock) left</span>
                    </div>
                    <span class="@(level == StockLevel.Out ? "ps-badge ps-badge-out" : "ps-badge ps-badge-low")">@(level == StockLevel.Out ? "NO STOCK" : "LOW")</span>
                </div>
            }
        </div>

        <div class="ps-card ps-s8">
            <div class="ps-card-head"><b>Recent sales</b><a class="ps-cell-sub" href="/sales">View all</a></div>
            @if (_recent.Count == 0)
            {
                <div class="ps-empty-inline">No sales yet. Tap the + button to record your first one.</div>
            }
            @foreach (var s in _recent.Take(5))
            {
                <div class="ps-mini">
                    <div class="ps-cell-main">
                        <b>@s.CustomerName</b>
                        <span class="ps-cell-sub">@s.OrderName &middot; @D(s.Date)</span>
                    </div>
                    <div class="ps-mini-right">
                        <span class="ps-money">@Prefs.Money(s.Total)</span>
                        <span class="@(s.Status == PaymentStatus.Paid ? "ps-badge ps-badge-ok" : "ps-badge ps-badge-low")">@(s.Status == PaymentStatus.Paid ? "PAID" : "UNPAID")</span>
                    </div>
                </div>
            }
        </div>
    </div>

    <button type="button" class="ps-more-toggle ps-phone-only" @onclick="ToggleInsights">
        <MudIcon Icon="@(_insights ? Icons.Material.Rounded.ExpandLess : Icons.Material.Rounded.ExpandMore)" Size="Size.Small" />
        @(_insights ? "Hide insights" : "Show more insights")
    </button>

    <div class="@(_insights ? "ps-dash ps-insights is-open" : "ps-dash ps-insights")">
        <BreakdownCard Class="ps-s4" Title="Top services" Hint="@PeriodText" Currency="@Prefs.Current.Currency" Items="_topServices" />
        <BreakdownCard Class="ps-s4" Title="Top customers" Hint="@PeriodText" Currency="@Prefs.Current.Currency" Items="_topCustomers" />
        <BreakdownCard Class="ps-s4" Title="Spending by category" Hint="@PeriodText" Currency="@Prefs.Current.Currency" Items="_expByCat" />
    </div>
}

@code {
    private List<Sale> _sales = new(), _unpaid = new(), _recent = new();
    private List<Expense> _expenses = new();
    private List<Material> _lowItems = new();
    private List<int> _years = new();
    private int _year = DateTime.Today.Year, _month, _orders;
    private bool _loading = true, _insights;
    private decimal _salesTotal, _expTotal, _profit, _avg, _margin, _unpaidTotal;
    private decimal[] _mSales = new decimal[12], _mExp = new decimal[12];
    private List<(string Label, decimal Value)> _topServices = new(), _topCustomers = new(), _expByCat = new();

    private string PeriodText => _month == 0
        ? "Year " + _year
        : CultureInfo.InvariantCulture.DateTimeFormat.GetMonthName(_month) + " " + _year;
    private string OrdersHint => _orders + " orders";
    private string ProfitTitle => _profit >= 0 ? "Profit" : "Loss";
    private string ProfitTone => _profit >= 0 ? "success" : "error";
    private string MarginHint => _salesTotal > 0 ? _margin.ToString("0.#", CultureInfo.InvariantCulture) + "% margin" : "No sales yet";
    private string UnpaidHint => _unpaid.Count + " orders";

    protected override async Task OnInitializedAsync()
    {
        await Prefs.EnsureLoadedAsync();
        await LoadAsync();
    }

    private void ToggleInsights() => _insights = !_insights;

    private async Task LoadAsync()
    {
        await using var db = await Factory.CreateDbContextAsync();

        var sd = await db.Sales.AsNoTracking().Select(s => s.Date).ToListAsync();
        var ed = await db.Expenses.AsNoTracking().Select(e => e.Date).ToListAsync();
        _years = sd.Concat(ed).Select(d => d.Year).Distinct().ToList();

        var start = new DateTime(_year, 1, 1);
        var end = start.AddYears(1);
        _sales = await db.Sales.AsNoTracking().Where(s => s.Date >= start && s.Date < end).ToListAsync();
        _expenses = await db.Expenses.AsNoTracking().Where(e => e.Date >= start && e.Date < end).ToListAsync();

        _unpaid = await db.Sales.AsNoTracking().Where(s => s.Status == PaymentStatus.NotPaid).OrderBy(s => s.Date).ToListAsync();
        _unpaidTotal = _unpaid.Sum(s => s.Total);
        _recent = await db.Sales.AsNoTracking().OrderByDescending(s => s.Date).ThenByDescending(s => s.Id).Take(6).ToListAsync();

        var threshold = Prefs.Current.LowStockThreshold;
        _lowItems = (await db.Materials.AsNoTracking().ToListAsync())
            .Where(m => m.GetLevel(threshold) != StockLevel.Ok)
            .OrderBy(m => m.Remaining).ToList();

        Compute();
        _loading = false;
    }

    private void Compute()
    {
        var s = _month == 0 ? _sales : _sales.Where(x => x.Date.Month == _month).ToList();
        var e = _month == 0 ? _expenses : _expenses.Where(x => x.Date.Month == _month).ToList();

        _salesTotal = s.Sum(x => x.Total);
        _expTotal = e.Sum(x => x.Total);
        _profit = _salesTotal - _expTotal;
        _orders = s.Count;
        _avg = _orders == 0 ? 0 : _salesTotal / _orders;
        _margin = _salesTotal > 0 ? _profit / _salesTotal * 100 : 0;

        _mSales = Enumerable.Range(1, 12).Select(m => _sales.Where(x => x.Date.Month == m).Sum(x => x.Total)).ToArray();
        _mExp = Enumerable.Range(1, 12).Select(m => _expenses.Where(x => x.Date.Month == m).Sum(x => x.Total)).ToArray();

        _topServices = Rollups.Group(s, x => x.OrderName, x => x.Total, 6);
        _topCustomers = Rollups.Group(s.Where(x => x.CustomerName != "WALK-IN"), x => x.CustomerName, x => x.Total, 6);
        _expByCat = Rollups.Group(e, x => x.ExpenseType, x => x.Total, 6, "Uncategorized");
    }

    private async Task MarkPaidAsync(Sale s)
    {
        await using var db = await Factory.CreateDbContextAsync();
        var entity = await db.Sales.FindAsync(s.Id);
        if (entity is null) return;

        entity.Status = PaymentStatus.Paid;
        await db.SaveChangesAsync();
        Snackbar.Add(entity.CustomerName + " marked as paid", Severity.Success);
        await LoadAsync();
    }

    private static string D(DateTime d) => d.ToString("MMM d", CultureInfo.InvariantCulture);
    private static string Num(decimal d) => d.ToString("0.##", CultureInfo.InvariantCulture);
}
'@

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
            <div class="ps-form-actions" style="justify-content:space-between;gap:10px;flex-wrap:wrap">
                <MudButton Href="/welcome?redo=1" Variant="Variant.Text" StartIcon="@Icons.Material.Rounded.AutoAwesome">Run welcome setup again</MudButton>
                <MudButton Variant="Variant.Filled" Color="Color.Primary" StartIcon="@Icons.Material.Rounded.Save" OnClick="SaveGeneralAsync">Save changes</MudButton>
            </div>
        </div>
        break;

    case "profile":
        <SettingsProfile />
        break;

    case "look":
        <div class="ps-dash" style="margin-top:0">
            <div class="ps-card ps-s8">
                <div class="ps-card-head"><b>Accent colour</b><span class="ps-cell-sub">Applies instantly everywhere</span></div>
                <div class="ps-swatches">
                    @foreach (var a in Accents.All)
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

    [Parameter, SupplyParameterFromQuery(Name = "tab")] public string? TabParam { get; set; }

    private static readonly Tab[] Tabs =
    [
        new Tab("general", "General", Icons.Material.Rounded.Tune),
        new Tab("profile", "Profile", Icons.Material.Rounded.Person),
        new Tab("look", "Appearance", Icons.Material.Rounded.Palette),
        new Tab("lists", "Lists", Icons.Material.Rounded.ListAlt),
        new Tab("data", "Data", Icons.Material.Rounded.Storage),
        new Tab("about", "About", Icons.Material.Rounded.SystemUpdate),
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

    private string SwatchClass(Accents.Option a) =>
        string.Equals(a.Primary, Prefs.Current.Primary, StringComparison.OrdinalIgnoreCase) ? "ps-swatch ps-swatch-lg is-on" : "ps-swatch ps-swatch-lg";

    private Task SetAccent(Accents.Option a) => Prefs.UpdateAsync(p => { p.Primary = a.Primary; p.Secondary = a.Secondary; });

    private static bool IsHex(string? v) => v is { Length: 7 } && v[0] == '#' && v.Skip(1).All(Uri.IsHexDigit);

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

# =====================================================================
Write-Host "`n[5/7] Web and Android platform code"
# =====================================================================
Write-File "$web\Services\WebPlatformService.cs" @'
using Microsoft.JSInterop;

namespace PrintShop.Services;

public sealed class WebPlatformService(IJSRuntime js) : IPlatformService
{
    public bool IsNative => false;
    public string AppVersion => typeof(IPlatformService).Assembly.GetName().Version?.ToString(3) ?? "1.0.0";
    public string CacheDirectory => Path.GetTempPath();

    public async Task SaveFileAsync(string fileName, byte[] data, string mimeType)
    {
        using var stream = new MemoryStream(data);
        using var reference = new DotNetStreamReference(stream);
        await js.InvokeVoidAsync("psDownloadStream", fileName, reference);
    }

    public async Task<bool> SaveToDeviceAsync(string fileName, byte[] data, string mimeType)
    {
        using var stream = new MemoryStream(data);
        using var reference = new DotNetStreamReference(stream);
        return await js.InvokeAsync<bool>("psSaveAs", fileName, reference);
    }

    public async Task PrintAsync() => await js.InvokeVoidAsync("psPrint");

    public Task<bool> InstallApkAsync(string apkPath) => Task.FromResult(false);
}
'@

Write-File "$maui\Services\MauiPlatformService.cs" @'
using PrintShop.Services;

namespace PrintShop.Maui;

public sealed class MauiPlatformService : IPlatformService
{
    public bool IsNative => true;
    public string AppVersion => AppInfo.Current.VersionString;
    public string CacheDirectory => FileSystem.CacheDirectory;

    /// <summary>Opens the Android share sheet (Drive, WhatsApp, email...).</summary>
    public async Task SaveFileAsync(string fileName, byte[] data, string mimeType)
    {
        var path = Path.Combine(FileSystem.CacheDirectory, fileName);
        await File.WriteAllBytesAsync(path, data);

        await MainThread.InvokeOnMainThreadAsync(() => Share.Default.RequestAsync(new ShareFileRequest
        {
            Title = fileName,
            File = new ShareFile(path, mimeType)
        }));
    }

    /// <summary>Opens Android's "Save as" screen so the user picks the folder.</summary>
    public Task<bool> SaveToDeviceAsync(string fileName, byte[] data, string mimeType) =>
        AndroidFileSaver.SaveAsync(fileName, data, mimeType);

    public Task PrintAsync() => Task.CompletedTask;

    public Task<bool> InstallApkAsync(string apkPath) => Task.FromResult(ApkInstaller.Install(apkPath));
}
'@

Write-File "$maui\Platforms\Android\AndroidFileSaver.cs" @'
using Android.App;
using Android.Content;
using Microsoft.Maui.ApplicationModel;

namespace PrintShop.Maui;

public static class AndroidFileSaver
{
    private const int RequestCode = 4721;
    private static TaskCompletionSource<Android.Net.Uri?>? _pending;

    public static async Task<bool> SaveAsync(string fileName, byte[] data, string mimeType)
    {
        var activity = Platform.CurrentActivity ?? throw new InvalidOperationException("The app window is not ready.");

        _pending = new TaskCompletionSource<Android.Net.Uri?>();

        var intent = new Intent(Intent.ActionCreateDocument);
        intent.AddCategory(Intent.CategoryOpenable);
        intent.SetType(string.IsNullOrWhiteSpace(mimeType) ? "application/octet-stream" : mimeType);
        intent.PutExtra(Intent.ExtraTitle, fileName);

        await MainThread.InvokeOnMainThreadAsync(() => activity.StartActivityForResult(intent, RequestCode));

        var uri = await _pending.Task;
        _pending = null;
        if (uri is null) return false;

        var resolver = activity.ContentResolver ?? throw new InvalidOperationException("No content resolver.");
        await using var stream = resolver.OpenOutputStream(uri, "wt") ?? throw new IOException("Could not open the chosen file.");
        await stream.WriteAsync(data);
        await stream.FlushAsync();
        return true;
    }

    public static void OnResult(int requestCode, Result resultCode, Intent? data)
    {
        if (requestCode != RequestCode) return;
        _pending?.TrySetResult(resultCode == Result.Ok ? data?.Data : null);
    }
}
'@

Write-File "$maui\Platforms\Android\MainActivity.cs" @'
using Android.App;
using Android.Content;
using Android.Content.PM;
using Android.Runtime;

namespace PrintShop.Maui;

[Activity(Theme = "@style/Maui.SplashTheme", MainLauncher = true, LaunchMode = LaunchMode.SingleTop,
    ConfigurationChanges = ConfigChanges.ScreenSize | ConfigChanges.Orientation | ConfigChanges.UiMode |
                           ConfigChanges.ScreenLayout | ConfigChanges.SmallestScreenSize | ConfigChanges.Density)]
public class MainActivity : MauiAppCompatActivity
{
    protected override void OnActivityResult(int requestCode, [GeneratedEnum] Result resultCode, Intent? data)
    {
        base.OnActivityResult(requestCode, resultCode, data);
        AndroidFileSaver.OnResult(requestCode, resultCode, data);
    }
}
'@

# =====================================================================
Write-Host "`n[6/7] JavaScript"
# =====================================================================
Write-File "$shared\wwwroot\app.js" @'
window.psDownload = (filename, content) => {
  const blob = new Blob([content], { type: 'text/csv;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url; a.download = filename;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
};

window.psDownloadStream = async (filename, streamRef) => {
  const buffer = await streamRef.arrayBuffer();
  const blob = new Blob([buffer], { type: 'application/octet-stream' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url; a.download = filename;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
};

// browser "Save as": lets the user pick the folder (Chrome/Edge on https or localhost); otherwise a normal download
window.psSaveAs = async (filename, streamRef) => {
  const buffer = await streamRef.arrayBuffer();
  const blob = new Blob([buffer], { type: 'application/octet-stream' });
  if (window.showSaveFilePicker) {
    try {
      const handle = await window.showSaveFilePicker({ suggestedName: filename });
      const writable = await handle.createWritable();
      await writable.write(blob);
      await writable.close();
      return true;
    } catch (e) {
      if (e && e.name === 'AbortError') return false;
    }
  }
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url; a.download = filename;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
  return true;
};

// crop to a square and shrink, returns a small JPEG data URL for the profile photo
window.psImageToDataUrl = async (streamRef, max) => {
  const buffer = await streamRef.arrayBuffer();
  const bitmap = await createImageBitmap(new Blob([buffer]));
  const side = Math.min(bitmap.width, bitmap.height);
  const sx = (bitmap.width - side) / 2;
  const sy = (bitmap.height - side) / 2;
  const out = Math.min(max, side);
  const canvas = document.createElement('canvas');
  canvas.width = out; canvas.height = out;
  canvas.getContext('2d').drawImage(bitmap, sx, sy, side, side, 0, 0, out, out);
  return canvas.toDataURL('image/jpeg', 0.85);
};

window.psPrint = () => window.print();
window.psBack = () => history.back();
window.psScrollTop = () => window.scrollTo({ top: 0, behavior: 'instant' });

// hide the bottom bar / quick-add button while the on-screen keyboard is up
(() => {
  let t;
  const field = 'input:not([type=checkbox]):not([type=radio]):not([type=range]):not([type=color]):not([type=file]),textarea,select';
  addEventListener('focusin', e => {
    if (e.target && e.target.matches && e.target.matches(field)) {
      clearTimeout(t);
      document.body.classList.add('ps-kb');
    }
  });
  addEventListener('focusout', () => {
    t = setTimeout(() => document.body.classList.remove('ps-kb'), 150);
  });
})();

// quick-add button: slides away when scrolling down, comes back when scrolling up
(() => {
  let last = window.scrollY, ticking = false;
  addEventListener('scroll', () => {
    if (ticking) return;
    ticking = true;
    requestAnimationFrame(() => {
      const y = window.scrollY;
      const d = y - last;
      if (Math.abs(d) > 8) {
        document.body.classList.toggle('ps-hide-fab', d > 0 && y > 80);
        last = y;
      }
      ticking = false;
    });
  }, { passive: true });
})();
'@

# =====================================================================
Write-Host "`n[7/7] Styles"
# =====================================================================
$cssPath = "$shared\wwwroot\ps.css"
$css = [System.IO.File]::ReadAllText($cssPath)
$marker = "/* ==== UX-V5 ==== */"
$at = $css.IndexOf($marker)
if ($at -ge 0) { $css = $css.Substring(0, $at) }
$cssNew = @'
/* ==== UX-V5 ==== */
:root{--ps-ease:cubic-bezier(.2,.8,.2,1)}

/* header: no blur (keeps dropdown positioning correct and is cheaper), sits above the bottom bar */
.ps-hdr{z-index:65;backdrop-filter:none;-webkit-backdrop-filter:none;background:color-mix(in srgb,var(--mud-palette-background) 94%,transparent)}
button.ps-iconbtn{border:0;background:transparent;padding:0;font:inherit}
.ps-qa{border:0;font:inherit}
.ps-backdrop{z-index:80}
.ps-sheet{z-index:81;animation-timing-function:var(--ps-ease)}

/* smooth, consistent motion */
.ps-stats,.ps-dash,.ps-tablewrap,.ps-mlist,.ps-cards,.ps-rowlist{animation:ps-fade .22s var(--ps-ease) both}
.ps-tile,.ps-bn,.ps-seg,.ps-chipbtn,.ps-iconbtn,.ps-qa,.ps-hbtn,.ps-dd-item,.ps-choice,.ps-note-act,.ps-fab,.ps-more-toggle,.ps-avatar-btn{transition:transform .12s var(--ps-ease),background-color .16s ease,border-color .16s ease,color .16s ease,opacity .2s ease}
.ps-tile:active,.ps-bn:active,.ps-seg:active,.ps-chipbtn:active,.ps-iconbtn:active,.ps-qa:active,.ps-hbtn:active,.ps-dd-item:active,.ps-choice:active,.ps-note-act:active,.ps-more-toggle:active{transform:scale(.97)}
@media (hover:hover){.ps-card{transition:box-shadow .2s ease,border-color .2s ease}}
.ps-mcard,.ps-row{content-visibility:auto;contain-intrinsic-size:auto 96px}

/* quick-add button hides on scroll down, returns on scroll up */
.ps-fab{transition:transform .28s var(--ps-ease),opacity .2s ease;will-change:transform}
body.ps-hide-fab .ps-fab{transform:translateY(calc(100% + 40px));opacity:0;pointer-events:none}

/* dropdown panels (notifications, profile, quick add). On phones they become bottom sheets. */
.ps-dd-wrap{position:relative;display:inline-flex;align-items:center}
.ps-dd-backdrop{position:fixed;inset:0;z-index:70;background:transparent}
.ps-dd{position:absolute;z-index:71;top:calc(100% + 8px);right:0;width:min(380px,92vw);max-height:min(72dvh,580px);overflow:auto;padding:8px;border:1px solid var(--mud-palette-lines-default);border-radius:16px;background:var(--mud-palette-surface);box-shadow:0 24px 48px -16px rgba(0,0,0,.35);transform-origin:top right;animation:ps-pop .16s var(--ps-ease)}
.ps-dd.left{right:auto;left:0;transform-origin:top left}
@keyframes ps-pop{from{opacity:0;transform:scale(.96) translateY(-4px)}to{opacity:1;transform:none}}
.ps-dd-head{display:flex;align-items:baseline;justify-content:space-between;gap:8px;padding:8px 10px 6px}
.ps-dd-head b{font-size:.9375rem}
.ps-dd-item{display:flex;align-items:center;gap:12px;width:100%;padding:11px 12px;border:0;border-radius:12px;background:transparent;color:inherit;font:inherit;font-size:.875rem;font-weight:500;text-align:left;text-decoration:none;cursor:pointer}
.ps-dd-item:hover{background:color-mix(in srgb,var(--mud-palette-text-primary) 6%,transparent)}
.ps-dd-item>span:first-of-type{flex:1}
.ps-dd-state{margin-left:auto;color:var(--mud-palette-text-secondary);font-size:.75rem}
.ps-dd-sep{height:1px;margin:6px 4px;background:var(--mud-palette-lines-default)}
.ps-dd-empty{display:flex;flex-direction:column;align-items:center;gap:6px;padding:22px 12px;text-align:center}
.ps-note{display:flex;align-items:flex-start;gap:12px;padding:10px;border-radius:12px}
.ps-note+.ps-note{border-top:1px solid var(--mud-palette-lines-default)}
.ps-note-ico{display:grid;place-items:center;flex:none;width:34px;height:34px;border-radius:11px;color:#fff;background:linear-gradient(140deg,var(--tone,var(--mud-palette-primary)),color-mix(in srgb,var(--tone,var(--mud-palette-primary)) 60%,#000))}
.ps-note-body{display:flex;flex-direction:column;flex:1;min-width:0;gap:2px}
.ps-note-body b{font-size:.875rem}
.ps-note-act{flex:none;align-self:center;padding:7px 12px;border:1px solid color-mix(in srgb,var(--mud-palette-primary) 45%,transparent);border-radius:999px;background:color-mix(in srgb,var(--mud-palette-primary) 8%,transparent);color:var(--mud-palette-primary);font:inherit;font-size:.75rem;font-weight:700;text-decoration:none;white-space:nowrap;cursor:pointer}
.ps-note-act:hover{background:color-mix(in srgb,var(--mud-palette-primary) 16%,transparent)}
.ps-prof-head{display:flex;align-items:center;gap:12px;padding:10px}
.ps-prof-who{display:flex;flex-direction:column;min-width:0}
.ps-prof-who b{font-size:1rem;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}

/* avatar */
.ps-avatar-c{display:inline-grid;place-items:center;flex:none;overflow:hidden;border-radius:50%;color:#fff;font-weight:700;line-height:1;user-select:none}
.ps-avatar-c img{width:100%;height:100%;object-fit:cover}
.ps-avatar-btn{display:grid;place-items:center;padding:0;border:2px solid transparent;border-radius:50%;background:transparent;cursor:pointer}
.ps-avatar-btn:hover{border-color:color-mix(in srgb,var(--mud-palette-primary) 50%,transparent)}
.ps-iconpick{display:flex;flex-wrap:wrap;gap:8px}
.ps-iconpick button{display:grid;place-items:center;width:46px;height:46px;border:1.5px solid var(--mud-palette-lines-default);border-radius:14px;background:var(--mud-palette-surface);color:var(--mud-palette-text-secondary);cursor:pointer}
.ps-iconpick button.is-on{border-color:var(--mud-palette-primary);color:var(--mud-palette-primary);background:color-mix(in srgb,var(--mud-palette-primary) 10%,transparent)}

/* dashboard */
.ps-hero-main{position:relative;z-index:1;min-width:0}
.ps-phone-only{display:none}
.ps-more-toggle{display:none;align-items:center;justify-content:center;gap:6px;width:100%;height:44px;margin-top:12px;border:1px dashed var(--mud-palette-lines-default);border-radius:var(--ps-radius);background:transparent;color:var(--mud-palette-primary);font:inherit;font-size:.875rem;font-weight:700;cursor:pointer}
.ps-dash-toolbar{margin:14px 0 12px}

/* welcome setup */
.ps-welcome-host{min-height:100dvh;background:radial-gradient(700px 360px at 90% -10%,color-mix(in srgb,var(--mud-palette-primary) 14%,transparent),transparent 70%),radial-gradient(600px 320px at -10% 110%,color-mix(in srgb,var(--mud-palette-secondary) 12%,transparent),transparent 70%),var(--mud-palette-background)}
.ps-wz{max-width:560px;margin:0 auto;min-height:100dvh;display:flex;flex-direction:column;padding:16px 16px calc(16px + env(safe-area-inset-bottom))}
.ps-wz-top{display:flex;align-items:center;gap:10px;padding:4px 0 12px}
.ps-wz-skip{border:0;background:transparent;color:var(--mud-palette-text-secondary);font:inherit;font-size:.875rem;font-weight:600;cursor:pointer;padding:8px}
.ps-wz-progress{height:4px;margin-bottom:18px;overflow:hidden;border-radius:4px;background:var(--mud-palette-lines-default)}
.ps-wz-progress>i{display:block;height:100%;border-radius:4px;background:linear-gradient(90deg,var(--mud-palette-primary),var(--mud-palette-secondary));transition:width .35s var(--ps-ease)}
.ps-wz-card{flex:1;display:flex;flex-direction:column;gap:14px;animation:ps-fade .25s var(--ps-ease) both}
.ps-wz-hero{flex:1;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:12px;text-align:center}
.ps-wz-title{margin:0;font-size:1.625rem;font-weight:800;letter-spacing:-.02em}
.ps-wz-sub{margin:4px 0 0;color:var(--mud-palette-text-secondary);font-size:.9375rem;line-height:1.5}
.ps-wz-actions{display:flex;gap:10px;margin-top:auto;padding-top:14px}
.ps-wz-actions .mud-button-root{flex:1;height:48px}
.ps-wz-done{display:grid;place-items:center;width:84px;height:84px;border-radius:50%;color:#fff;background:linear-gradient(140deg,var(--mud-palette-success),color-mix(in srgb,var(--mud-palette-success) 60%,#000));box-shadow:0 16px 30px -14px var(--mud-palette-success)}
.ps-hint-err{background:color-mix(in srgb,var(--mud-palette-error) 12%,transparent);color:var(--mud-palette-error)}
.ps-choice{display:flex;align-items:center;gap:12px;width:100%;padding:12px 14px;border:1.5px solid var(--mud-palette-lines-default);border-radius:14px;background:var(--mud-palette-surface);color:inherit;font:inherit;text-align:left;cursor:pointer}
.ps-choice.is-on{border-color:var(--mud-palette-primary);background:color-mix(in srgb,var(--mud-palette-primary) 8%,var(--mud-palette-surface))}
.ps-choice>span{display:flex;flex-direction:column;gap:2px}
.ps-choice small{color:var(--mud-palette-text-secondary);font-size:.75rem}

/* phones */
@media (max-width:599.98px){
  .ps-dd-backdrop{background:rgba(0,0,0,.45)}
  .ps-dd,.ps-dd.left{position:fixed;left:0;right:0;top:auto;bottom:0;width:auto;max-height:82dvh;padding:8px 12px calc(16px + env(safe-area-inset-bottom));border-width:1px 0 0;border-radius:20px 20px 0 0;transform-origin:bottom;animation:ps-sheet-up .24s var(--ps-ease)}
  .ps-phone-only{display:flex}
  .ps-more-toggle{display:flex}
  .ps-insights:not(.is-open){display:none}

  /* dashboard hero: slim */
  .ps-hero{flex-direction:row;align-items:center;gap:12px;padding:14px 16px}
  .ps-hero-title{margin:2px 0 10px;font-size:1.2rem}
  .ps-hero-actions{gap:6px}
  .ps-hbtn{height:36px;padding:0 12px;font-size:.8125rem}
  .ps-hero-side{width:auto;flex-direction:column;gap:6px}
  .ps-ring{width:64px;height:64px}
  .ps-ring::before{inset:7px}
  .ps-ring span{font-size:.8125rem}
  .ps-hero-goal{align-items:center;text-align:center}
  .ps-hero-goal b{font-size:.9375rem}
  .ps-hero-goal .ps-hero-eyebrow,.ps-hero-goal-sub{display:none}

  /* KPI cards: swipe sideways instead of a tall stack */
  .ps-kpis{display:flex;gap:10px;margin:0 -12px;padding:2px 12px 8px;overflow-x:auto;scroll-snap-type:x mandatory;scrollbar-width:none}
  .ps-kpis::-webkit-scrollbar{display:none}
  .ps-kpis>*{flex:0 0 64%;scroll-snap-align:start}
  .ps-kpis .ps-spark{display:none}
  .ps-dash{gap:10px}
  .ps-card{padding:12px 14px}
  .ps-chart-bars{height:104px}
  .ps-wz-title{font-size:1.4rem}
}

@media (prefers-reduced-motion:reduce){
  .ps-stats,.ps-dash,.ps-tablewrap,.ps-mlist,.ps-cards,.ps-rowlist,.ps-wz-card,.ps-dd,.ps-sheet,.ps-backdrop{animation:none}
  .ps-fab,.ps-wz-progress>i{transition:none}
}
'@
[System.IO.File]::WriteAllText($cssPath, ($css.TrimEnd() + "`r`n`r`n" + $cssNew), (New-Object System.Text.UTF8Encoding($false)))
Write-Host "  updated wwwroot\ps.css"

# clean build output
Get-ChildItem $root -Recurse -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -in 'bin','obj','.vs' } |
    ForEach-Object { Remove-Item $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host "`nDone. Open PrintShop.sln, wait for the NuGet restore, then Rebuild: PrintShop.Shared, then PrintShop (web), then PrintShop.Maui." -ForegroundColor Green