namespace PrintShop.Services;

/// <summary>Tiny on-device error log, so problems can be shared from Settings → About.</summary>
public static class CrashLog
{
    private static string? _file;

    public static void Init(string folder) => _file = Path.Combine(folder, "printshop-log.txt");

    public static void Write(string where, Exception ex)
    {
        try
        {
            if (_file is null) return;
            if (File.Exists(_file) && new FileInfo(_file).Length > 200_000) File.WriteAllText(_file, "");
            File.AppendAllText(_file, $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {where}{Environment.NewLine}{ex}{Environment.NewLine}{Environment.NewLine}");
        }
        catch (Exception) { /* logging must never throw */ }
    }

    public static string ReadAll() => _file is not null && File.Exists(_file) ? File.ReadAllText(_file) : "";
}