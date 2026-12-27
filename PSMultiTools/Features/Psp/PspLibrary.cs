using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Library;
using PSMultiTools.Features.Emulators;
using PSMultiTools.Library;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Psp;

/// <summary>Library of the PSP: folders, disc images, PBP files and packages.</summary>
public sealed class PspLibrary() : LibraryViewModel(ConsoleId.PSP)
{
    public override string EmptyText => T("Add a folder with PSP games: extracted folders, ISO, CSO, ZSO and DAX images, EBOOT.PBP files or packages.");

    public override double CoverHeight => 140;

    protected override Task ScanFolderAsync(string folder, ILibrarySink sink, Operation operation)
        => Task.Run(() => PspLibraryScanner.Scan(folder, sink, operation, AppHost.Settings.Library.ScanThreads), operation.Token);

    protected override IReadOnlyList<LibraryAction> CreateActions(LibraryEntry entry)
    {
        var backup = (PspBackup)entry.Item;
        var actions = new List<LibraryAction>
        {
            new(T("Play with an emulator"), "Icon.Play", async e => await EmulatorLauncher.PlayAsync(ConsoleId.PSP, e.Item.Path)) { IsPrimary = true },
        };

        if (backup.IsDiscImage && AppHost.Tools.Find("disc.cso") is not null)
            actions.Add(new LibraryAction(backup.Format == "ISO" ? T("Compress to CSO") : T("Unpack to ISO"), "Icon.Combine", e => Open("disc.cso", e)) { IsButton = true });
        if (backup.Format == "ISO" && AppHost.Tools.Find("psp.pbp.iso") is not null && OperatingSystem.IsWindows())
            actions.Add(new LibraryAction(T("Convert to PBP"), "Icon.Package", e => Open("psp.pbp.iso", e)) { StartsGroup = true });
        if (backup.Format == "PBP" && AppHost.Tools.Find("psp.pbp") is not null)
            actions.Add(new LibraryAction(T("Unpack the PBP"), "Icon.PackageOpen", e => Open("psp.pbp", e)) { StartsGroup = true });

        actions.Add(CopyAction() with { StartsGroup = true });
        actions.Add(CopyIdAction());
        if (backup.Format == "Folder") actions.Add(OpenFolderAction());
        return actions;
    }

    private static Task Open(string id, LibraryEntry entry)
    {
        AppHost.Navigator.OpenTool(id, [entry.Item.Path]);
        return Task.CompletedTask;
    }
}
