using System.Diagnostics;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Services;

/// <summary>Opens folders, files and web pages with the programs of the system.</summary>
public static class SystemOpen
{
    public static void Folder(string folder)
    {
        if (!Directory.Exists(folder)) { AppHost.Toasts.Error(T($"The folder {folder} does not exist.")); return; }
        Start(folder);
    }

    /// <summary>Opens the folder of a file and selects the file where the system can do that.</summary>
    public static void Reveal(string path)
    {
        if (Directory.Exists(path)) { Folder(path); return; }
        if (!File.Exists(path)) { AppHost.Toasts.Error(T($"{path} does not exist.")); return; }
        if (OperatingSystem.IsWindows()) Run("explorer.exe", $"/select,\"{path}\"");
        else if (OperatingSystem.IsMacOS()) Run("open", null, "-R", path);
        else Start(Path.GetDirectoryName(path)!);
    }

    /// <summary>Opens a web page. Only http and https addresses are allowed.</summary>
    public static void Url(string address)
    {
        if (Uri.TryCreate(address, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https") Start(uri.AbsoluteUri);
        else AppHost.Toasts.Error(T($"{address} is not a web address."));
    }

    private static void Start(string target)
    {
        if (OperatingSystem.IsWindows()) Run(target, null);
        else Run(OperatingSystem.IsMacOS() ? "open" : "xdg-open", null, target);
    }

    private static void Run(string program, string? rawArguments, params string[] arguments)
    {
        var start = new ProcessStartInfo(program) { UseShellExecute = OperatingSystem.IsWindows() };
        if (rawArguments is not null) start.Arguments = rawArguments;
        foreach (string argument in arguments) start.ArgumentList.Add(argument);
        try { Process.Start(start)?.Dispose(); }
        catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or InvalidOperationException or FileNotFoundException)
        {
            AppLog.Error($"Could not open {program}", ex);
            AppHost.Toasts.Error(T($"Could not open {program}. {UserException.Describe(ex)}"));
        }
    }
}
