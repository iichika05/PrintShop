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