using Avalonia.Threading;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Library;
using PSMultiTools.Features.Emulators;
using PSMultiTools.Library;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>Library of PS1 or PS2 backups.</summary>
public sealed class Ps1Ps2Library(ConsoleId console) : LibraryViewModel(console)
{
    public override string EmptyText => Console == ConsoleId.PS1 ? T("PS Multi Tools finds PS1 discs as BIN/CUE, ISO and VCD (POPS) in the folder and in all subfolders.")
        : T("PS Multi Tools finds PS2 discs as ISO, CSO, ZSO and BIN/CUE in the folder and in all subfolders.");

    /// <summary>PS1 covers are square, PS2 covers are upright.</summary>
    public override double CoverHeight => Console == ConsoleId.PS1 ? 150 : 200;

    protected override Task ScanFolderAsync(string folder, ILibrarySink sink, Operation operation) => Ps1Ps2Scanner.ScanAsync(Console, folder, sink, operation, UseInternet);

    protected override IReadOnlyList<LibraryAction> CreateActions(LibraryEntry entry)
    {
        var item = (Ps1Ps2Item)entry.Item;
        var actions = new List<LibraryAction>();
        if (item.IsPops) actions.Add(OpenTool(T("Convert to BIN/CUE"), "Icon.Repeat", "ps1.pops") with { IsPrimary = true });
        else actions.Add(new LibraryAction(T("Play", "game"), "Icon.Play", e => EmulatorLauncher.PlayAsync(Console, e.Item.Path)) { IsPrimary = true });

        actions.Add(CopyAction(e => ((Ps1Ps2Item)e.Item).Files) with { IsButton = true });
        // The network loader reads plain images only.
        if (Console == ConsoleId.PS2 && item.Format == "ISO" && AppHost.Tools.Find("payload.sender") is not null)
            actions.Add(OpenTool(T("Send to PS4 or PS5"), "Icon.Send", "payload.sender") with { IsButton = true });
        if (ProjectAction(item) is { } project) actions.Add(project);

        actions.AddRange(ConvertActions(item));
        actions.Add(OpenFolderAction() with { StartsGroup = true });
        if (item.Id.Length > 0)
        {
            actions.Add(CopyIdAction());
            actions.Add(new LibraryAction(T("Show game on psxdatacenter.com"), "Icon.Globe", ShowWebPageAsync));
        }
        else actions.Add(new LibraryAction(T("Search the whole file for the ID"), "Icon.Search", SearchIdAsync));
        actions.Add(new LibraryAction(T("Emulator settings"), "Icon.Gamepad2", _ => { AppHost.Navigator.OpenTool("emulators"); return Task.CompletedTask; }));
        return actions;
    }

    private static bool UseInternet() => AppHost.Settings.Library.DownloadCovers;

    private IEnumerable<LibraryAction> ConvertActions(Ps1Ps2Item item)
    {
        if (item.IsPops) yield break;
        bool isCd = item.HasSheet || item.Format == "BIN";
        if (isCd)
        {
            yield return OpenTool(T("Convert to ISO and WAV"), "Icon.Repeat", "disc.convert", DiscConvertTask.Export) with { StartsGroup = true };
            if (item.Files.Count > 2) yield return OpenTool(T("Merge tracks into one BIN"), "Icon.Merge", "disc.convert", DiscConvertTask.Merge);
            if (Console == ConsoleId.PS1) yield return OpenTool(T("Convert to VCD for POPS"), "Icon.Disc3", "ps1.pops");
        }
        if (Console != ConsoleId.PS2) yield break;
        if (item.Format == "ISO") yield return OpenTool(T("Add or remove ESR patch"), "Icon.Wrench", "ps2.esr") with { StartsGroup = !isCd };
        if (isCd || AppHost.Tools.Find("disc.cso") is null) yield break;
        yield return OpenTool(item.Format == "ISO" ? T("Compress to CSO or ZSO") : T("Unpack to ISO"), "Icon.ArchiveArrowDown", "disc.cso");
    }

    /// <summary>A project installs the game on the drive of the PSX. PS1 games have to be VCD files for that.</summary>
    private LibraryAction? ProjectAction(Ps1Ps2Item item)
    {
        string id = Console == ConsoleId.PS1 ? "psx.ps1-project" : "psx.ps2-project";
        if (AppHost.Tools.Find(id) is null || item.Format is "CSO" or "ZSO") return null;
        return new LibraryAction(T("Create PSX project"), "Icon.HardDriveUpload", async entry =>
        {
            string file = entry.Item.Path;
            if (Console == ConsoleId.PS1 && !item.IsPops)
            {
                string text = T("The PSX plays PS1 games only as VCD files for POPS. Convert the game first, then create the project with the new file.");
                if (await AppHost.Dialogs.ConfirmAsync(T("VCD file needed"), text, T("Convert to VCD"))) OpenWith("ps1.pops", item);
                return;
            }
            AppHost.Navigator.OpenTool(id, [file]);
        }) { IsButton = true };
    }

    private static LibraryAction OpenTool(string label, string icon, string tool, DiscConvertTask? task = null) => new(label, icon, entry =>
    {
        OpenWith(tool, (Ps1Ps2Item)entry.Item, task);
        return Task.CompletedTask;
    });

    private static void OpenWith(string tool, Ps1Ps2Item item, DiscConvertTask? task = null) => AppHost.Navigator.OpenTool(tool, (ToolViewModel page) =>
    {
        if (page is DiscConvertTool converter) converter.Prepare(item.Path, task ?? DiscConvertTask.Export);
        else page.UseFiles([item.Path]);
    });

    private async Task ShowWebPageAsync(LibraryEntry entry)
    {
        var item = (Ps1Ps2Item)entry.Item;
        string? page = item.WebPage ?? await Task.Run(() => Ps1Ps2DataCenter.FindPageAsync(Console, item.Id, item.Title, CancellationToken.None));
        if (page is null) AppHost.Toasts.Info(T($"psxdatacenter.com has no page for {item.Id}."));
        else SystemOpen.Url(page);
    }

    /// <summary>Reads the complete image. That takes up to a minute, so it runs in the background.</summary>
    private Task SearchIdAsync(LibraryEntry entry)
    {
        var item = (Ps1Ps2Item)entry.Item;
        _ = AppHost.Activity.RunAsync(new ActivityItem { Title = T($"Search for the ID of {entry.Title}"), Icon = "Icon.Search", Detail = item.Path }, async operation =>
        {
            operation.Begin(T("Searching"));
            var found = Ps1Ps2Scanner.Read(Console, item.Path, item.Files, UseInternet, operation.Token, searchWholeFile: true);
            if (found is not { Id.Length: > 0 }) throw new UserException(T("The image contains no title ID."));
            await Dispatcher.UIThread.InvokeAsync(() =>
            {
                item.TakeOver(found);
                entry.Refresh();
                if (ReferenceEquals(Selected, entry)) { Selected = null; Selected = entry; }
            });
            return null;
        });
        return Task.CompletedTask;
    }
}
