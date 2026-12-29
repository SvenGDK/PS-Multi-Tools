using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Library;
using PSMultiTools.Features.Emulators;
using PSMultiTools.Library;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps4;

/// <summary>Library of the PS4: packages and extracted applications, sorted into games, updates, add-ons and others.</summary>
public sealed class Ps4Library() : LibraryViewModel(ConsoleId.PS4)
{
    public override string EmptyText => T("Add a folder with PS4 packages (.pkg) or extracted apps. Games, updates and add-ons are listed separately.");

    public override double CoverHeight => 200;

    protected override Task ScanFolderAsync(string folder, ILibrarySink sink, Operation operation)
        => Task.Run(() => Ps4LibraryScanner.Scan(folder, sink, operation, AppHost.Settings.Library.ScanThreads), operation.Token);

    protected override IReadOnlyList<LibraryAction> CreateActions(LibraryEntry entry)
    {
        var backup = (Ps4Backup)entry.Item;
        var actions = new List<LibraryAction>();
        if (backup.IsPackage)
        {
            if (AppHost.Tools.Find("ps4.pkg") is not null) actions.Add(new LibraryAction(T("Extract package"), "Icon.PackageOpen", _ => OpenTool("ps4.pkg", backup)) { IsPrimary = true });
            if (AppHost.Tools.Find("pkg.info") is not null) actions.Add(new LibraryAction(T("Package details"), "Icon.FileSearch", _ => OpenTool("pkg.info", backup)) { IsButton = true });
            actions.Add(new LibraryAction(T("Send to console"), "Icon.Send", _ => OpenTool("ps5.pkg-sender", backup)) { IsButton = true });
            if (backup.ContentId.Length > 0 && AppHost.Tools.Find("ps4.psn-info") is not null) actions.Add(new LibraryAction(T("Store details"), "Icon.Globe", _ => OpenTool("ps4.psn-info", backup)) { IsButton = true });
        }
        else actions.Add(new LibraryAction(T("Play with an emulator"), "Icon.Play", async e => await EmulatorLauncher.PlayAsync(ConsoleId.PS4, e.Item.Path)) { IsPrimary = true });

        actions.Add(CopyAction());
        actions.Add(CopyIdAction());
        if (!backup.IsPackage) actions.Add(OpenFolderAction());
        return actions;
    }

    private static Task OpenTool(string id, Ps4Backup backup)
    {
        AppHost.Navigator.OpenTool(id, tool =>
        {
            if (tool is PSMultiTools.Features.Ps4.PsnInfoTool store) store.Show(backup.ContentId, backup.Title);
            else tool.UseFiles([backup.Path]);
        });
        return Task.CompletedTask;
    }
}
