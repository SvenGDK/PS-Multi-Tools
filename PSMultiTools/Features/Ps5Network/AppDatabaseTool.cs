using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>Blocks the updates of an app in the databases of a PS5, on the console or in copies of the files.</summary>
public sealed class AppDatabaseTool : FormTool
{
    internal static string RestartText => T("Restart the PS5 now: press the PS button, choose Power and Restart PS5.");
    internal static string SettingsQuestion => T("Are the Settings open on the PS5 now?");

    private enum Mode { Console, Folder, Restore }

    private readonly ChoiceField mode = new(T("What to do"),
    [
        new Choice(T("Block on the console"), Mode.Console, T("Changes the files over FTP. The originals are saved on this computer first.")),
        new Choice(T("Block in a folder"), Mode.Folder, T("Changes copies of appinfo.db, app.db and param.json on this computer. Files that are missing are left out.")),
        new Choice(T("Restore a backup"), Mode.Restore, T("Writes the original files back to the console.")),
    ]) { AsButtons = true };
    private readonly ConsoleAddressField ftp = ConsoleAddressField.Ftp(ConsoleId.PS5);
    private readonly FolderField folder = new(T("Folder with the files")) { IsRequired = true, MustExist = true, DialogKey = "ps5.databases" };
    private readonly TextField titleId = new(T("Title ID")) { IsRequired = true, IsCode = true, MaxLength = 9, Text = UpdateBlocker.YouTubeId, Help = T("PPSA01650 is YouTube."), Validate = Checks.TitleId };
    private readonly CheckField appInfo = new("appinfo.db", true), app = new("app.db", true), param = new("param.json", true);
    private readonly BackupChoice backup = new(UpdateBlocker.ToolId);
    private readonly NoteField warning = new(Sentences(T("Back up your saved games on the PS5 first: if a database is damaged, the console can delete installed packages and saved games."),
        T("Then close the app, wait until running installations are finished, open the Settings and stay there until the PS5 is restarted.")), NoteKind.Warning);
    private readonly FormSection files;

    public AppDatabaseTool()
    {
        AddSection(null, mode, ftp, folder, titleId, backup, warning);
        files = AddSection(T("Files to change"), appInfo, app, param);
        mode.Changed += _ => ShowFields();
        ShowFields();
    }

    private Mode Selected => mode.ValueAs<Mode>();

    protected override string JobTitle => Selected == Mode.Restore ? T("Restore a backup", "name of a running job") : T("Block updates", "name of a running job");

    /// <summary>Opens the page for one title.</summary>
    public void Use(string id) => (titleId.Text, mode.Selected) = (id, mode.Choices[0]);

    public override void OnShown()
    {
        ftp.Refresh();
        if (!IsBusy) backup.Refresh();
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        string path = files[0];
        folder.Path = Directory.Exists(path) ? path : Path.GetDirectoryName(path)!;
        mode.Select(Mode.Folder);
    }

    protected override async Task<string?> ValidateAsync()
    {
        if (Selected != Mode.Restore && Chosen == 0) return T("Choose at least one file to change.");
        bool goOn = Selected switch
        {
            Mode.Console => await AppHost.Dialogs.ConfirmAsync(T("Change the files of the console"), Sentences(T($"Updates for {Id} will be blocked on the PS5 at {ftp.Host}."), SettingsQuestion), T("Block updates")),
            Mode.Restore => await AppHost.Dialogs.ConfirmAsync(T("Restore the backup"),
                Sentences(T($"The files from the backup \"{backup.Backup!.Title}\" will be written to the PS5 at {ftp.Host}. Changes that the console has made since then will be lost."), SettingsQuestion), T("Restore"), dangerous: true),
            _ => true,
        };
        return goOn ? null : "";
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        if (Selected == Mode.Folder)
        {
            string saved = UpdateBlocker.BlockInFolder(folder.Value, Id, Chosen, operation);
            return new ToolResult(T($"Updates for {Id} are blocked in the files. The originals are in {Path.GetFileName(saved)}.")) { OutputPath = folder.Value };
        }
        await using var connection = await ConsoleFtp.ConnectAsync(ftp.Address, operation.Token);
        if (Selected == Mode.Restore)
        {
            await backup.Backup!.RestoreAsync(connection, operation);
            return new ToolResult(Sentences(T("The original files are back on the PS5."), RestartText));
        }
        var done = await UpdateBlocker.BlockOnConsoleAsync(connection, Id, Chosen, operation);
        return new ToolResult(Sentences(T($"Updates for {Id} are blocked."), RestartText)) { OutputPath = done.Folder };
    }

    private string Id => titleId.Value.ToUpperInvariant();

    private BlockedFiles Chosen => (appInfo.IsChecked ? BlockedFiles.AppInfo : 0) | (app.IsChecked ? BlockedFiles.App : 0) | (param.IsChecked ? BlockedFiles.Param : 0);

    private void ShowFields()
    {
        var now = Selected;
        RunLabel = now == Mode.Restore ? T("Restore") : T("Block updates");
        ftp.IsVisible = warning.IsVisible = now != Mode.Folder;
        folder.IsVisible = now == Mode.Folder;
        titleId.IsVisible = files.IsVisible = now != Mode.Restore;
        backup.IsVisible = now == Mode.Restore;
    }
}
