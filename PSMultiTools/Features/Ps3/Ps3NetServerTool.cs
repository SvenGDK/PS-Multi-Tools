using System.ComponentModel;
using System.Globalization;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps3;

/// <summary>Starts and stops the bundled ps3netsrv, with which webMAN MOD plays backups from this computer.</summary>
public sealed partial class Ps3NetServerTool : ToolViewModel
{
    private const string FolderKey = "ps3.netsrv.folder", PortKey = "ps3.netsrv.port", ListsKey = "ps3.netsrv.lists", OnlyKey = "ps3.netsrv.only";
    private readonly DispatcherTimer timer;
    private readonly ChoiceField source = new(T("Share"), [new Choice(T("One folder"), false), new Choice(T("Folder lists"), true)]) { AsButtons = true };
    private readonly FolderField folder = new(T("Folder")) { IsRequired = true, MustExist = true, DialogKey = "ps3.netsrv",
        Help = T("The PS3 looks for backups in the subfolders GAMES, PS3ISO, PS2ISO, PSXISO, PSPISO and others.") };
    private readonly ButtonField structure;
    private readonly NoteField lists = new("") { IsVisible = false };
    private readonly ButtonField editLists;
    private readonly NumberField port = new(T("Port"), 1024, 65535, NetIsoClient.DefaultPort) { Help = T("webMAN MOD uses 38008 if nothing else is set.") };
    private readonly CheckField only = new(T("Only the PS3 from the settings may connect"));

    public Ps3NetServerTool()
    {
        structure = new ButtonField(T("Create the subfolders"), "Icon.FolderTree", CreateStructureAsync);
        editLists = new ButtonField(T("Edit the lists"), "Icon.Pencil", () => { AppHost.Navigator.OpenTool("ps3.folders"); return Task.CompletedTask; }) { IsVisible = false };
        Sections = [new FormSection(T("What is shared"), [source, folder, structure, lists, editLists]), new FormSection(T("Options"), [port, only])];
        var values = AppHost.Settings.Values;
        folder.Path = values.GetValueOrDefault(FolderKey) ?? "";
        port.Number = int.TryParse(values.GetValueOrDefault(PortKey), NumberStyles.None, CultureInfo.InvariantCulture, out int saved) ? saved : NetIsoClient.DefaultPort;
        only.IsChecked = values.GetValueOrDefault(OnlyKey) == "1";
        source.Select(values.GetValueOrDefault(ListsKey) == "1");
        source.Changed += _ => ShowSource();
        Server.Listen(this, static (page, _) => page.ShowServer());
        timer = new DispatcherTimer(TimeSpan.FromSeconds(2), DispatcherPriority.Background, (_, _) => _ = RefreshAsync());
        timer.Stop();
        ShowSource();
    }

    public Ps3Server Server => Ps3Server.Current;

    public IReadOnlyList<FormSection> Sections { get; }

    /// <summary>The fields cannot be changed while the server runs.</summary>
    public bool CanEdit => !Server.IsRunning;

    /// <summary>Title of the card with the state.</summary>
    [ObservableProperty]
    public partial string StateTitle { get; private set; } = "";

    [ObservableProperty]
    public partial string StateText { get; private set; } = "";

    /// <summary>What has to be entered in the setup of webMAN MOD.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasAddress))]
    public partial string AddressText { get; private set; } = "";

    public bool HasAddress => AddressText.Length > 0;

    public string FirewallHint => OperatingSystem.IsWindows()
        ? T("When ps3netsrv starts for the first time, Windows asks whether it may use the network. Allow it for private networks, otherwise the PS3 does not find the server.")
        : OperatingSystem.IsMacOS() ? T("macOS may ask whether ps3netsrv may accept connections. Allow it, otherwise the PS3 does not find the server.")
            : T("A firewall on this computer has to let connections to this port through.");

    private bool UsesLists => source.ValueAs<bool>();

    public override void OnShown()
    {
        ShowSource();
        _ = RefreshAsync();
        timer.Start();
    }

    public override void OnHidden() => timer.Stop();

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (!CanEdit || !folder.TryDrop(files[0])) return;
        source.Select(false);
    }

    /// <summary>Selects the folder lists, used by the page that edits them.</summary>
    internal void UseLists()
    {
        if (CanEdit) source.Select(true);
    }

    [RelayCommand]
    private async Task StartAsync()
    {
        Result = null;
        folder.Error = UsesLists ? null : folder.Check();
        port.Error = port.Check();
        if (folder.HasError || port.HasError) return;
        try
        {
            var managed = NetServerFolders.OpenDefault();
            if (UsesLists && !managed.HasFolders) throw new UserException(T("The folder lists are empty. Add folders to them first."));
            string? host = null;
            if (only.IsChecked)
            {
                if (await Ps3Console.RequireAddressAsync() is not { } address) return;
                host = address.Host;
            }
            AppHost.SettingsStore.Update(s =>
            {
                s.Values[FolderKey] = folder.Value;
                s.Values[PortKey] = port.Value.ToString(CultureInfo.InvariantCulture);
                s.Values[ListsKey] = UsesLists ? "1" : "0";
                s.Values[OnlyKey] = only.IsChecked ? "1" : "0";
            });
            await Server.StartAsync(new NetServerOptions(UsesLists ? managed.Root : folder.Value, port.Value, host));
        }
        catch (Exception ex) { ShowError(ex); }
        await RefreshAsync();
    }

    [RelayCommand]
    private void Stop() => Server.Stop();

    [RelayCommand]
    private async Task CopyAddressAsync()
    {
        if (await SystemClipboard.SetTextAsync(AddressText)) AppHost.Toasts.Info(T("The address was copied."));
    }

    [RelayCommand]
    private void ShowInLibrary()
    {
        folder.Error = UsesLists ? null : folder.Check();
        if (!folder.HasError) Ps3Server.ShowInLibrary(Server.Options?.Folder ?? (UsesLists ? NetServerFolders.OpenDefault().Root : folder.Value));
    }

    [RelayCommand]
    private static void OpenWebMan() => AppHost.Navigator.OpenTool("ps3.webman");

    internal async Task RefreshAsync()
    {
        if (Server.Options is not { } options)
        {
            StateTitle = T("Nothing is shared");
            StateText = Server.Problem ?? T("Start sharing to play backups from this computer.");
            AddressText = "";
            return;
        }
        string console = AppHost.Settings.Ps3.Host;
        var (listening, clients, addresses) = await Task.Run(() => (NetServer.IsInUse(options.Port), NetServer.Clients(options.Port), NetServer.AddressesFor(console)));
        if (!ReferenceEquals(Server.Options, options)) return;
        StateTitle = listening ? T("The PS3 can use the shared folders") : T("The server is starting");
        string connected = clients.Count == 0 ? T("No console is connected at the moment.") : T($"Connected: {ListOf(clients)}");
        StateText = Sentences(UsesLists ? T($"The folders of the lists on port {options.Port}.") : T($"{options.Folder} on port {options.Port}."), connected);
        AddressText = addresses.Count == 0 ? "" : AnyOf(addresses.Select(a => $"{a}:{options.Port}"));
    }

    private void ShowServer()
    {
        OnPropertyChanged(nameof(CanEdit));
        _ = RefreshAsync();
    }

    private void ShowSource()
    {
        folder.IsVisible = structure.IsVisible = !UsesLists;
        lists.IsVisible = editLists.IsVisible = UsesLists;
        if (!UsesLists) return;
        var managed = NetServerFolders.OpenDefault();
        var used = NetServerFolders.Contents.Select(c => (c.Name, managed.Load(c.Name).Count)).Where(c => c.Count > 0).Select(c => $"{c.Name} ({c.Count})").ToList();
        lists.Text = used.Count == 0 ? T("The lists are empty. With them, folders from different drives appear as one folder on the PS3.")
            : T($"These folders are on the lists: {ListOf(used)}.");
    }

    private async Task CreateStructureAsync()
    {
        try
        {
            if (folder.IsEmpty)
            {
                if (await AppHost.Files.OpenFolderAsync(T("Folder for the backups"), "ps3.netsrv") is not { } chosen) return;
                folder.Path = chosen;
            }
            if ((folder.Error = folder.Check()) is not null) return;
            string root = folder.Value;
            var created = await Task.Run(() => NetServerFolders.CreateStructure(root));
            AppHost.Toasts.Success(created.Count == 0 ? T("All subfolders already exist.") : T(created.Count, $"{created.Count} subfolder was created.", $"{created.Count} subfolders were created."),
                new ToastAction(T("Open folder"), () => SystemOpen.Folder(root)));
        }
        catch (Exception ex) { ShowError(ex); }
    }
}
