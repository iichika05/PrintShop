using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;
using MudBlazor.Services;
using PrintShop.Data;
using PrintShop.Services;

namespace PrintShop.Maui;

public static class MauiProgram
{
    public static MauiApp CreateMauiApp()
    {
        var builder = MauiApp.CreateBuilder();
        builder.UseMauiApp<App>();

        builder.Services.AddMauiBlazorWebView();
#if DEBUG
        builder.Services.AddBlazorWebViewDeveloperTools();
        builder.Logging.AddDebug();
#endif

        builder.Services.AddMudServices(config =>
        {
            config.SnackbarConfiguration.PositionClass = MudBlazor.Defaults.Classes.Position.TopCenter;
            config.SnackbarConfiguration.VisibleStateDuration = 3000;
        });

        // database inside the app's private storage (survives app updates, removed on uninstall)
        var dbFile = Path.Combine(FileSystem.AppDataDirectory, "printshop.db");
        var connectionString = $"Data Source={dbFile}";

        builder.Services.AddSingleton(new DbInfo(connectionString, dbFile));
        builder.Services.AddDbContextFactory<AppDbContext>(o => o.UseSqlite(connectionString));
        builder.Services.AddSingleton<IPlatformService, MauiPlatformService>();
        builder.Services.AddScoped<SettingsService>();
        builder.Services.AddScoped<LookupService>();
        builder.Services.AddScoped<AlertsService>();
        builder.Services.AddScoped<DataService>();
        builder.Services.AddScoped<ExcelImportService>();
        builder.Services.AddScoped<UpdateService>();

        var app = builder.Build();

        // create / upgrade the database before the first screen appears
        var factory = app.Services.GetRequiredService<IDbContextFactory<AppDbContext>>();
        Task.Run(() => DbInit.RunAsync(factory, demo: false)).GetAwaiter().GetResult();

        return app;
    }
}