using Avalonia;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Drives;
using PsxDriveHelper = PSMultiTools.Core.Psx.Drives.DriveHelper;
using PSMultiTools.Core.Updates;
using PSMultiTools.Services;

namespace PSMultiTools;

internal static class Program
{
    [STAThread]
    public static int Main(string[] args)
    {
        // Parts with administrator rights can run for another user, so they get the language from the window.
        Texts.Use(args is [DriveHelper.Argument or PsxDriveHelper.Argument, .., var language] ? language : AppHost.Settings.Language);

        // The new version starts itself this way to replace the old files, without a window.
        if (args is [UpdateService.FinishArgument, _, _, ..]) return UpdateService.Finish(args[1..]);

        // The part of the USB drive writer that needs administrator rights.
        if (args is [DriveHelper.Argument, .. var drive]) return DriveHelper.Run(drive);
        // The same for the drive of the PSX. It runs without a window and ends with the program.
        if (args is [PsxDriveHelper.Argument, var pipe, ..]) return PsxDriveHelper.Run(pipe);

        AppDomain.CurrentDomain.UnhandledException += (_, e) => AppLog.Error("The program ended with an error", e.ExceptionObject as Exception);
        TaskScheduler.UnobservedTaskException += (_, e) =>
        {
            AppLog.Error("Background task", e.Exception);
            e.SetObserved();
        };
        if (args.Length > 0 && args.All(Path.Exists) && new RunningInstance().TrySend(args)) return 0;
        AppLog.Info($"Start of version {AppInfo.VersionText} on {FreeBsd.SystemText}");
        return BuildAvaloniaApp().StartWithClassicDesktopLifetime(args);
    }

    /// <summary>Also used by the designer.</summary>
    public static AppBuilder BuildAvaloniaApp()
    {
        var builder = AppBuilder.Configure<App>().UsePlatformDetect().WithInterFont().LogToTrace();
#if DEBUG
        builder = builder.WithDeveloperTools();
#endif
        return builder;
    }
}
