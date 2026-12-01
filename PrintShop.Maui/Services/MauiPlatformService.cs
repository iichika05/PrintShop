using PrintShop.Services;

namespace PrintShop.Maui;

public sealed class MauiPlatformService : IPlatformService
{
    public bool IsNative => true;
    public string AppVersion => AppInfo.Current.VersionString;
    public string CacheDirectory => FileSystem.CacheDirectory;

    /// <summary>Opens the Android share sheet so you can save to Files/Drive or send via WhatsApp/email.</summary>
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

    public Task PrintAsync() => Task.CompletedTask;

    public Task<bool> InstallApkAsync(string apkPath) => Task.FromResult(ApkInstaller.Install(apkPath));
}