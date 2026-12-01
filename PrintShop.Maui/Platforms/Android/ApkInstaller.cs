using Android.Content;
using Android.OS;
using Android.Provider;

namespace PrintShop.Maui;

public static class ApkInstaller
{
    /// <returns>true when the installer was launched; false when the user must first allow "Install unknown apps".</returns>
    public static bool Install(string apkPath)
    {
        var context = Android.App.Application.Context;

        if (Build.VERSION.SdkInt >= BuildVersionCodes.O && !context.PackageManager!.CanRequestPackageInstalls())
        {
            var settings = new Intent(Settings.ActionManageUnknownAppSources,
                Android.Net.Uri.Parse("package:" + context.PackageName));
            settings.AddFlags(ActivityFlags.NewTask);
            context.StartActivity(settings);
            return false;
        }

        var file = new Java.IO.File(apkPath);
        var uri = AndroidX.Core.Content.FileProvider.GetUriForFile(context, context.PackageName + ".updates", file)!;

        var intent = new Intent(Intent.ActionView);
        intent.SetDataAndType(uri, "application/vnd.android.package-archive");
        intent.AddFlags(ActivityFlags.NewTask | ActivityFlags.GrantReadUriPermission);
        context.StartActivity(intent);
        return true;
    }
}