using CommunityToolkit.Mvvm.ComponentModel;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Library;
using PSMultiTools.Services;

namespace PSMultiTools.Features.Ps3;

/// <summary>
/// The ps3netsrv server that this program has started. It is a job in the list of activities, so it ends with the program and the program asks before it closes.
/// </summary>
public sealed partial class Ps3Server : ObservableObject
{
    /// <summary>Lists whose backups the library can show.</summary>
    private static readonly string[] LibraryLists = ["GAMES", "PS3ISO", "PS2ISO", "PSXISO", "PSPISO", "GAMEI", "PKG"];
    private ActivityItem? job;

    private Ps3Server() { }

    public static Ps3Server Current { get; } = new();

    /// <summary>What is shared now, null while the server is stopped.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsRunning))]
    public partial NetServerOptions? Options { get; private set; }

    public bool IsRunning => Options is not null;

    /// <summary>Why the server ended by itself.</summary>
    [ObservableProperty]
    public partial string? Problem { get; private set; }

    /// <summary>Starts the server. Fails with a message when something is missing or the port is in use.</summary>
    public async Task StartAsync(NetServerOptions options)
    {
        if (IsRunning) return;
        Problem = null;
        await Task.Run(() => NetServer.Check(options));
        job = new ActivityItem { Title = T("Share folders with the PS3"), Icon = "Icon.Server", Detail = options.Folder, ShowPage = () => AppHost.Navigator.OpenTool("ps3.netsrv") };
        Options = options;
        _ = WatchAsync(job, options);
    }

    /// <summary>Stops the server. Other copies of ps3netsrv on the computer are not touched.</summary>
    public void Stop() => job?.Cancel();

    /// <summary>Path of a local file for webMAN MOD, for example "/net0/PS3ISO/Game.iso". Null when the console has no connection to this server or the file is not shared.</summary>
    /// <param name="client">Web server of the console.</param>
    /// <param name="local">The file or folder.</param>
    public async Task<string?> FindOnConsoleAsync(WebManClient client, string local)
    {
        if (Options is not { } options || await Task.Run(() => NetServerFolders.WebPathOf(options.Folder, local)) is not { } path) return null;
        var own = NetServer.LocalAddresses();
        var servers = await Task.Run(() => client.ListServersAsync(CancellationToken.None));
        return servers.FirstOrDefault(s => s.Port == options.Port && IsThisComputer(s.Host)) is { } server ? $"/{server.Name}{path}" : null;

        bool IsThisComputer(string host) => own.Contains(host) || host is "127.0.0.1" or "localhost" || host.Equals(Environment.MachineName, StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>Adds shared folders to the PS3 library and shows it.</summary>
    /// <param name="folder">The shared folder, or the folder with the lists.</param>
    public static void ShowInLibrary(string folder)
    {
        var lists = new NetServerFolders(folder);
        var folders = lists.HasFolders ? LibraryLists.SelectMany(lists.Load).Where(Directory.Exists).Distinct().ToList() : [folder];
        if (AppHost.Navigator.OpenConsole(ConsoleId.PS3) is not { } page) return;
        page.ShowTab("First");
        if (page.SelectedTab.Content is LibraryViewModel library) _ = library.AddFoldersAsync(folders);
    }

    private async Task WatchAsync(ActivityItem item, NetServerOptions options)
    {
        await AppHost.Activity.RunAsync(item, async operation =>
        {
            await NetServer.RunAsync(options, operation);
            return null;
        }, notify: false);
        Options = null;
        if (item.State != ActivityState.Failed) return;
        Problem = item.Status;
        AppHost.Toasts.Error(item.Status);
    }
}
