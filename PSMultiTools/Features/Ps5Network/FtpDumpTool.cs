using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Packages;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>Copies games, discs, folders, decrypted programs and system libraries from a PS5 to the computer.</summary>
public sealed class FtpDumpTool : FormTool
{
    private enum Source { Game, GameAndMetadata, Metadata, Disc, Folder, Programs, Libraries }

    private readonly ChoiceField source = new(T("What to copy"),
    [
        new Choice(T("Running game with its metadata"), Source.GameAndMetadata, T("The game has to be open on the PS5. It is found automatically. Trophies, pictures and data of the console are copied into sce_sys.")),
        new Choice(T("Running game"), Source.Game, T("The game has to be open on the PS5. It is found automatically.")),
        new Choice(T("Only the metadata of the running game"), Source.Metadata, T("Trophies, pictures and data that the console keeps for the game, in the folder sce_sys.")),
        new Choice(T("Game disc"), Source.Disc, T("Everything below /mnt/disc.")),
        new Choice(T("Custom folder"), Source.Folder, T("Any folder of the PS5 with all its subfolders.")),
        new Choice(T("Decrypted programs of the running game"), Source.Programs, T("Needs a SELF dumper payload that sends its archive over the network. Saved as self-dump.tar.")),
        new Choice(T("System libraries"), Source.Libraries, T("All .sprx, .sbin and .self files of /system/common/lib and /system/priv/lib. The ftpsrv payload decrypts them. If the console crashes, start again: complete files are left out.")),
    ]);
    private readonly ConsoleAddressField ftp = ConsoleAddressField.Ftp(ConsoleId.PS5);
    private readonly ConsoleAddressField dumper = ConsoleAddressField.Service(ConsoleId.PS5, T("Dumper port"), "ps5.dump.port", GameDumper.ProgramPort);
    private readonly TextField folder = new(T("Folder on the PS5")) { IsRequired = true, IsCode = true, Placeholder = "/data", Text = "/data" };
    private readonly FolderField target = new(T("Save to")) { DialogKey = "ps5.dumps", Help = T("Empty: a new folder below Dumps in the download folder.") };
    private readonly CheckField resume = new(T("Leave out files that are already complete")) { Help = T("Continues a copy that was interrupted. Files with the same size are not copied again.") };

    public FtpDumpTool()
    {
        RunLabel = T("Copy");
        AddSection(null, source, ftp, dumper, folder);
        AddSection(T("Target"), target, resume);
        source.Changed += _ => ShowFields();
        ShowFields();
    }

    private Source Selected => source.ValueAs<Source>();

    protected override string JobTitle => source.Selected!.Label;

    public override void OnShown()
    {
        ftp.Refresh();
        dumper.Refresh();
    }

    protected override async Task<string?> ValidateAsync()
    {
        if (target.IsEmpty || resume.IsChecked || Selected == Source.Libraries || !Directory.Exists(target.Value) || !Directory.EnumerateFileSystemEntries(target.Value).Any()) return null;
        return await AppHost.Dialogs.ConfirmAsync(T("Folder is not empty"), T($"{target.Value} already contains files. Files with the same name are replaced."), T("Replace files")) ? null : "";
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        var what = Selected;
        if (what == Source.Programs)
        {
            var (file, complete) = await GameDumper.ReceiveProgramsAsync(dumper.Host, TargetFor("Programs"), operation, dumper.PortNumber);
            string size = ByteSize.Format(ByteSize.OfFile(file));
            return complete ? new ToolResult(T($"{Path.GetFileName(file)} was saved ({size}).")) { OutputPath = file }
                : new ToolResult(T($"The connection was lost before the archive was complete. The received part was saved as {Path.GetFileName(file)} ({size}).")) { OutputPath = file, IsWarning = true };
        }

        await using var connection = await ConsoleFtp.ConnectAsync(ftp.Address, operation.Token);
        string to;
        DumpResult result;
        switch (what)
        {
            case Source.Game or Source.GameAndMetadata or Source.Metadata:
                to = TargetFor((await GameDumper.FindRunningGameAsync(connection, Operation.None)).Folder);
                result = what == Source.Metadata ? await GameDumper.DumpMetadataAsync(connection, to, operation)
                    : await GameDumper.DumpGameAsync(connection, to, what == Source.GameAndMetadata, resume.IsChecked, operation);
                break;
            case Source.Disc:
                to = TargetFor("Disc");
                result = await GameDumper.DumpDiscAsync(connection, to, resume.IsChecked, operation);
                break;
            case Source.Folder:
                string remote = RemotePath.Clean(folder.Value);
                to = TargetFor(RemotePath.NameOf(remote) is { Length: > 0 } name ? name : "PS5");
                result = await GameDumper.DumpFolderAsync(connection, remote, to, resume.IsChecked, operation);
                break;
            default:
                to = TargetFor("System libraries", isNew: false);
                result = await SystemLibraries.DownloadAsync(connection, to, operation);
                break;
        }
        // The game on a disc is a package in several parts.
        ResultAction[] next = what == Source.Disc && Ps5DiscBackup.Find(to).Count > 0 ? [new ResultAction(T("Join the parts"), () => AppHost.Navigator.OpenTool("ps5.disc", [to]))] : [];
        return Describe(result) with { OutputPath = to, Actions = next };
    }

    /// <summary>The chosen folder, or a new one below "Dumps".</summary>
    private string TargetFor(string name, bool isNew = true)
    {
        if (!target.IsEmpty) return target.Value;
        string path = Path.Combine(AppHost.Settings.EffectiveDownloadFolder, "Dumps", FileNames.Clean(name));
        return isNew && !resume.IsChecked ? FileNames.MakeUnique(path) : path;
    }

    private static ToolResult Describe(DumpResult result)
    {
        var texts = new List<string> { T(result.Files, $"{result.Files} file was copied ({ByteSize.Format(result.Bytes)}).", $"{result.Files} files were copied ({ByteSize.Format(result.Bytes)}).") };
        if (result.Skipped > 0) texts.Add(T(result.Skipped, $"{result.Skipped} file was already complete.", $"{result.Skipped} files were already complete."));
        if (result.Failures is { Count: > 0 } failures)
        {
            string names = FirstOf([.. failures.Select(f => RemotePath.NameOf(f.Path))]);
            texts.Add(T(failures.Count, $"{failures.Count} file could not be copied: {names}. The log shows the reason.", $"{failures.Count} files could not be copied: {names}. The log shows the reasons."));
        }
        return new ToolResult(Sentences([.. texts, .. result.Notes])) { IsWarning = result.Failures.Count > 0 || result.Notes.Count > 0 };
    }

    private void ShowFields()
    {
        var what = Selected;
        dumper.IsVisible = what == Source.Programs;
        ftp.IsVisible = what != Source.Programs;
        folder.IsVisible = what == Source.Folder;
        resume.IsVisible = what is not (Source.Programs or Source.Libraries or Source.Metadata);
    }
}
