using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Library;
using PSMultiTools.Features.Emulators;
using PSMultiTools.Library;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Vita;

/// <summary>Library of the PS Vita: folders, packages and VPK homebrew, with online covers.</summary>
public sealed class VitaLibrary() : LibraryViewModel(ConsoleId.Vita)
{
    public override string EmptyText => T("Add a folder with PS Vita backups: game folders, packages (.pkg) or homebrew (.vpk). Covers are downloaded from the internet.");

    public override double CoverHeight => 200;

    protected override Task ScanFolderAsync(string folder, ILibrarySink sink, Operation operation)
        => Task.Run(() => VitaLibraryScanner.Scan(folder, sink, operation, AppHost.Settings.Library.ScanThreads), operation.Token);

    protected override IReadOnlyList<LibraryAction> CreateActions(LibraryEntry entry)
    {
        var backup = (VitaBackup)entry.Item;
        var actions = new List<LibraryAction>
        {
            new(T("Play with Vita3K"), "Icon.Play", e => PlayAsync((VitaBackup)e.Item)) { IsPrimary = true },
        };

        if (backup.Format == "PKG" && AppHost.Tools.Find("vita.pkg") is not null)
            actions.Add(new LibraryAction(T("Extract package"), "Icon.PackageOpen", e => Open("vita.pkg", e)) { IsButton = true });
        if (backup is { Format: "Folder", IsProtected: true } && AppHost.Tools.Find("vita.pfs") is not null)
            actions.Add(new LibraryAction(T("Decrypt the files"), "Icon.LockOpen", e => Open("vita.pfs", e)) { IsButton = true });
        if (backup.Format == "PKG" && AppHost.Tools.Find("pkg.info") is not null)
            actions.Add(new LibraryAction(T("Package details"), "Icon.FileSearch", e => Open("pkg.info", e)) { StartsGroup = true });

        actions.Add(CopyAction() with { StartsGroup = true });
        actions.Add(CopyIdAction());
        if (backup.Format == "Folder") actions.Add(OpenFolderAction());
        return actions;
    }

    /// <summary>Starts a backup with Vita3K. A package is installed first, folders and installed games start directly.</summary>
    private async Task PlayAsync(VitaBackup backup)
    {
        if (backup.Format != "PKG")
        {
            await EmulatorLauncher.PlayAsync(ConsoleId.Vita, backup.Path);
            return;
        }
        if (backup.Id.Length == 0) { await AppHost.Dialogs.MessageAsync(T("No title ID"), T("This package has no title ID, so Vita3K cannot start it.")); return; }

        // An installed game can start at once. ux0/app/<id> is below the storage folder of Vita3K.
        if (EmulatorLauncher.StorageFolder(ConsoleId.Vita) is { } storage && Directory.Exists(Path.Combine(storage, "ux0", "app", backup.Id)))
        {
            await EmulatorLauncher.PlayAsync(ConsoleId.Vita, backup.Id, "-r");
            return;
        }
        if (!await AppHost.Dialogs.ConfirmAsync(T("Install and play"), T($"{backup.Title} is a package. Vita3K installs it first and then starts it. A Vita game needs its zRIF key for the installation."), T("Continue"))) return;

        string[] arguments = ["--pkg", backup.Path];
        if (backup.IsVita)
        {
            string? zrif = await AppHost.Dialogs.AskTextAsync(T("zRIF key"), T("Paste the zRIF key of the game. PS Multi Tools does not look up keys."), confirm: T("Install"), placeholder: T("zRIF key"));
            if (string.IsNullOrWhiteSpace(zrif)) return;
            arguments = ["--pkg", backup.Path, "--zrif", zrif.Trim()];
        }
        if (await EmulatorLauncher.RunAsync(ConsoleId.Vita, T($"Install {backup.Title}"), arguments))
            await EmulatorLauncher.PlayAsync(ConsoleId.Vita, backup.Id, "-r");
    }

    private static Task Open(string id, LibraryEntry entry)
    {
        AppHost.Navigator.OpenTool(id, [entry.Item.Path]);
        return Task.CompletedTask;
    }
}
