using Microsoft.AspNetCore.Components;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.JSInterop;
using Microsoft.Maui.ApplicationModel;

namespace PrintShop.Maui;

public partial class MainPage : ContentPage
{
    public MainPage() => InitializeComponent();

    // Android Back goes back inside the app; from the dashboard it just minimises
    protected override bool OnBackButtonPressed()
    {
        _ = blazorWebView.TryDispatchAsync(sp =>
        {
            var nav = sp.GetRequiredService<NavigationManager>();
            var atRoot = nav.ToBaseRelativePath(nav.Uri).Split('?', '#')[0].Trim('/').Length == 0;

            if (atRoot)
                MainThread.BeginInvokeOnMainThread(() => Platform.CurrentActivity?.MoveTaskToBack(true));
            else
                _ = sp.GetRequiredService<IJSRuntime>().InvokeVoidAsync("psBack").AsTask();
        });
        return true;
    }
}