using PSMultiTools.Core.App;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Shell;
using PSMultiTools.Tools;

namespace PSMultiTools;

/// <summary>The services every page can use.</summary>
public static class AppHost
{
    private static SettingsStore? settings;

    public static SettingsStore SettingsStore => settings ??= new SettingsStore();

    public static AppSettings Settings => SettingsStore.Current;

    /// <summary>Which page is shown.</summary>
    public static Navigator Navigator { get; } = new();

    /// <summary>Questions and messages inside the window.</summary>
    public static DialogService Dialogs { get; } = new();

    /// <summary>File and folder dialogs of the system.</summary>
    public static FilePicker Files { get; } = new();

    /// <summary>Short messages in the corner of the window.</summary>
    public static ToastService Toasts { get; } = new();

    /// <summary>Everything that runs in the background.</summary>
    public static ActivityCenter Activity { get; } = new();

    public static DownloadCenter Downloads { get; } = new();

    /// <summary>Functions that return the reason why the program must not close right now, or null. For example while a drive is written.</summary>
    public static List<Func<string?>> ExitBlockers { get; } = [];

    /// <summary>All tools of all consoles.</summary>
    public static ToolRegistry Tools { get; } = new();

    /// <summary>Music of the libraries.</summary>
    public static SoundPlayer Sound { get; } = new();
}
