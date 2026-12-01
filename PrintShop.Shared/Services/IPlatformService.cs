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