using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>Adds the web browser to the home screen of a PS5.</summary>
public sealed class BrowserAppTool : FormTool
{
    private enum Way { Automatic, System, Database, Restore }

    private readonly ConsoleAddressField ftp = ConsoleAddressField.Ftp(ConsoleId.PS5);
    private readonly ChoiceField way = new(T("Method"),
    [
        new Choice(T("Automatic"), Way.Automatic, T("Uses /system_ex if the FTP server can make it writable (command MTRW of ftpsrv and FTPS5), otherwise app.db.")),
        new Choice(T("As a system app in /system_ex"), Way.System, T("The FTP server has to support the command MTRW, which makes the system folders writable until the next restart.")),
        new Choice(T("As an entry in app.db"), Way.Database, T("Adds the browser for all users. Works with the layout of app.db before firmware 4.00 and with the newer one.")),
        new Choice(T("Restore app.db from a backup"), Way.Restore, T("Writes the original app.db back to the console.")),
    ]);
    private readonly TextField startPage = new(T("Start page")) { Placeholder = BrowserInstaller.StartPage, Help = T("Empty: the usual start page."), Validate = Checks.WebAddress };
    private readonly FolderField systemFiles = new(T("Files of the system app (NPXS40169)")) { DialogKey = "ps5.browser" };
    private readonly FolderField appFiles = new(T("Files of the entry in app.db (NPXS20102)")) { DialogKey = "ps5.browser" };
    private readonly BackupChoice backup = new(BrowserInstaller.ToolId);
    private readonly NoteField warning = new(Sentences(T("Back up your saved games on the PS5 before app.db is changed, because a damaged database can make the console delete installed packages and saved games."),
        T("Then open the Settings and stay there until the PS5 is restarted.")), NoteKind.Warning);

    public BrowserAppTool()
    {
        RunLabel = T("Install");
        AddSection(null, ftp, way, startPage, backup, warning);
        AddSection(T("Files"), systemFiles, appFiles, new ButtonField(T("Check the connection and the files"), "Icon.ListChecks", CheckAsync) { Help = T("Changes nothing on the console.") });
        way.Changed += _ => ShowFields();
        ShowFields();
    }

    private Way Selected => way.ValueAs<Way>();

    private string SystemFolder => systemFiles.IsEmpty ? AppPaths.Tool(BrowserInstaller.SystemId) : systemFiles.Value;

    private string AppFolder => appFiles.IsEmpty ? AppPaths.Tool(BrowserInstaller.AppId) : appFiles.Value;

    private string? MissingSystemFile => BrowserInstaller.MissingFile(SystemFolder, BrowserInstaller.SystemFiles);

    private string? MissingAppFile => BrowserInstaller.MissingFile(AppFolder, BrowserInstaller.AppFiles);

    public override void OnShown()
    {
        ftp.Refresh();
        if (!IsBusy) backup.Refresh();
        systemFiles.Help = Describe(AppPaths.Tool(BrowserInstaller.SystemId), BrowserInstaller.SystemFiles);
        appFiles.Help = Describe(AppPaths.Tool(BrowserInstaller.AppId), BrowserInstaller.AppFiles);
    }

    protected override async Task<string?> ValidateAsync()
    {
        if (Selected == Way.Restore)
        {
            string text = Sentences(T($"The app.db from the backup \"{backup.Backup!.Title}\" will be written to the PS5 at {ftp.Host}. Apps that were installed since then will disappear from the home screen until the database is rebuilt."), AppDatabaseTool.SettingsQuestion);
            return await AppHost.Dialogs.ConfirmAsync(T("Restore app.db"), text, T("Restore"), dangerous: true) ? null : "";
        }
        string? system = MissingSystemFile, app = MissingAppFile;
        if (Selected == Way.System && system is not null) return Missing(system);
        if (Selected == Way.Database && app is not null) return Missing(app);
        if (system is not null && app is not null) return Missing(system);
        return await AppHost.Dialogs.ConfirmAsync(T("Install the web browser"), Sentences(T($"System files of the PS5 at {ftp.Host} will be changed."), AppDatabaseTool.SettingsQuestion), T("Install")) ? null : "";
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        await using var connection = await ConsoleFtp.ConnectAsync(ftp.Address, operation.Token);
        if (Selected == Way.Restore)
        {
            await backup.Backup!.RestoreAsync(connection, operation);
            return new ToolResult(Sentences(T("The original app.db is back on the PS5."), AppDatabaseTool.RestartText));
        }
        if (Selected == Way.System || (Selected == Way.Automatic && MissingSystemFile is null))
        {
            if (await BrowserInstaller.MakeSystemWritableAsync(connection, operation))
            {
                await BrowserInstaller.InstallToSystemAsync(connection, SystemFolder, startPage.Value, operation);
                return new ToolResult(T("The web browser is installed. If it does not appear on the home screen, restart the PS5."));
            }
            if (Selected == Way.System) throw new UserException(T("The FTP server cannot make /system_ex writable. Use the ftpsrv payload, or add the browser to app.db."));
            if (MissingAppFile is { } missing) throw new UserException(Missing(missing));
        }
        var saved = await BrowserInstaller.InstallToDatabaseAsync(connection, AppFolder, startPage.Value, operation);
        return new ToolResult(Sentences(T("The web browser was added to the home screen of all users."), AppDatabaseTool.RestartText)) { OutputPath = saved.Folder };
    }

    /// <summary>Looks what is possible without changing anything.</summary>
    private async Task CheckAsync()
    {
        if (!ftp.IsComplete()) return;
        await RunJobAsync(T("Check", "name of a running job"), async operation =>
        {
            await using var connection = await ConsoleFtp.ConnectAsync(ftp.Address, operation.Token);
            operation.Log(T($"Connected to {connection.Host}:{connection.Port}."));
            bool hasDatabase = await connection.ExistsAsync(UpdateBlocker.AppPath, operation.Token), hasSystem = await connection.ExistsAsync("/system_ex/rnps/apps", operation.Token);
            bool isInstalled = await connection.ExistsAsync($"/system_ex/rnps/apps/{BrowserInstaller.SystemId}/manifest.json", operation.Token);
            operation.Log(hasDatabase ? T("app.db is there.") : T("The FTP server has no access to app.db."));
            operation.Log(hasSystem ? T("/system_ex is there.") : T("The FTP server has no access to /system_ex."));
            string? system = MissingSystemFile, app = MissingAppFile;
            operation.Log(system is null ? T($"The files of the system app are complete: {SystemFolder}") : T($"Missing: {system}"));
            operation.Log(app is null ? T($"The files of the entry are complete: {AppFolder}") : T($"Missing: {app}"));
            if (isInstalled) return new ToolResult(T("The system app is already installed. Installing it again replaces its files."));
            bool isReady = (hasSystem && system is null) || (hasDatabase && app is null);
            return new ToolResult(isReady ? T("The web browser can be installed.") : T("The web browser cannot be installed yet. The log shows what is missing.")) { IsWarning = !isReady };
        });
    }

    private static string Describe(string folder, string[] files)
        => BrowserInstaller.MissingFile(folder, files) is null ? T($"Empty: the folder {folder} is used.") : T($"Not found in {folder}. Copy the folder from PS Multi Tools 16 there or choose it.");

    private static string Missing(string file)
    {
        string folder = file.Contains(BrowserInstaller.SystemId, StringComparison.Ordinal) ? BrowserInstaller.SystemId : BrowserInstaller.AppId;
        return T($"The file {file} is missing. It is part of PS Multi Tools 16. Copy its folder {folder} into {AppPaths.Tools} or choose the folder below.");
    }

    private void ShowFields()
    {
        var now = Selected;
        RunLabel = now == Way.Restore ? T("Restore") : T("Install");
        backup.IsVisible = now == Way.Restore;
        startPage.IsVisible = now != Way.Restore;
        systemFiles.IsVisible = now is Way.Automatic or Way.System;
        appFiles.IsVisible = now is Way.Automatic or Way.Database;
        warning.IsVisible = now != Way.System;
        if (Sections.Count > 1) Sections[1].IsVisible = now != Way.Restore;
    }
}
