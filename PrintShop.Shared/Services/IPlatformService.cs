namespace PrintShop.Services;

/// <summary>Things that work differently in the browser and in the Android app.</summary>
public interface IPlatformService
{
    bool IsNative { get; }
    string AppVersion { get; }
    string CacheDirectory { get; }
    Task SaveFileAsync(string fileName, byte[] data, string mimeType);
    Task PrintAsync();
    Task<bool> InstallApkAsync(string apkPath);
}