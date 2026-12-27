using System.IO.Compression;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Payloads;
using PSMultiTools.Features.Shared;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Builds two payloads with own settings in a GitHub repository of the user and restores the icons that "App titles" has changed.</summary>
public sealed class PayloadBuilderTool : FormTool
{
    private enum Work { Decrypter, Titles, Restore }

    private const string RepositoryKey = "ps5pkg.payload.repository";
    private const string BranchKey = "ps5pkg.payload.branch";
    private readonly ChoiceField work = new(T("What to do"),
    [
        new(T("SELF decrypter"), Work.Decrypter, T("Dumps decrypted programs and libraries of the PS5.")),
        new(T("App titles"), Work.Titles, T("Writes the name of each app on its icon on the home screen.")),
        new(T("Restore original icons"), Work.Restore, T("Removes the names that \"App titles\" has written on the icons. This works over FTP and needs no build.")),
    ]) { AsButtons = true };

    private readonly TextField host = new(T("Computer that receives the messages"))
    {
        Placeholder = "192.168.0.10", Validate = t => HostNames.IsValid(t) ? null : T("Enter an IP address such as 192.168.0.10."), Help = T("Empty: the address in the source is kept."),
    };
    private readonly TextField port = new(T("Port on this computer"))
    {
        MaxLength = 5, Placeholder = "9023", Validate = t => int.TryParse(t, out int p) && HostNames.IsValidPort(p) ? null : T("Enter a port from 1 to 65535."),
        Help = T("Empty: the port in the source is kept."),
    };
    private readonly ChoiceField dump = new(T("Save the files to"), [new(T("Internal storage (/data/dump)"), false), new(T("USB drive (/mnt/usb0/PS5)"), true)]);
    private readonly CheckField system = new(T("Also dump kernel files and system libraries"));
    private readonly NumberField size = new(T("Font size"), 8, 200, 60);
    private readonly ChoiceField place = new(T("Position of the name"),
        [new(T("Bottom"), TitlePlace.Bottom), new(T("Top"), TitlePlace.Top), new(T("Left"), TitlePlace.Left), new(T("Right"), TitlePlace.Right)])
    {
        AsButtons = true,
    };
    private readonly TextField repository = new(T("Repository"))
    {
        IsRequired = true, Placeholder = "owner/name", Validate = t => PayloadRepository.ParseName(t) is null ? T("Enter the repository as owner/name.") : null,
    };
    private readonly TextField branch = new(T("Branch")) { IsRequired = true, Text = "main" };
    private readonly SecretField token = new(T("Access token"))
    {
        IsRequired = true, Help = T("Needs the rights to read and write contents and actions of this repository. It is only sent to GitHub and forgotten when the program closes."),
    };
    private readonly CheckField unpack = new(T("Unpack the download"), true);
    private readonly NoteField needs = new("");
    private readonly ConsoleAddressField address = ConsoleAddressField.Ftp(ConsoleId.PS5);
    private readonly FormSection decrypterSection, titleSection, buildSection, consoleSection;

    public PayloadBuilderTool()
    {
        AddSection(null, work);
        decrypterSection = AddSection(T("SELF decrypter"), host, port, dump, system);
        titleSection = AddSection(T("App titles"), size, place);
        buildSection = AddSection(T("Build on GitHub"), needs, repository, branch, token, unpack);
        consoleSection = AddSection(T("Console"), address);
        repository.Text = AppHost.Settings.Values.GetValueOrDefault(RepositoryKey, "");
        branch.Text = AppHost.Settings.Values.GetValueOrDefault(BranchKey, "main");
        work.Changed += _ => ShowWork();
        ShowWork();
    }

    protected override string JobTitle => work.ValueAs<Work>() == Work.Restore ? T("Restoring icons") : T("Building the payload");

    public override void OnShown()
    {
        base.OnShown();
        if (IsIdle) address.Refresh();
    }

    protected override async Task<string?> ValidateAsync()
    {
        if (work.ValueAs<Work>() == Work.Restore) return null;
        AppHost.SettingsStore.Update(s => (s.Values[RepositoryKey], s.Values[BranchKey]) = (repository.Value, branch.Value));
        string target = Target;
        return File.Exists(target) && !await AppHost.Dialogs.ConfirmAsync(T("Replace the payload?"),
            T($"{Path.GetFileName(target)} is already in {Path.GetDirectoryName(target)}."), T("Replace")) ? "" : null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation) => work.ValueAs<Work>() == Work.Restore ? RestoreAsync(operation) : BuildAsync(operation);

    private PayloadSource Payload => work.ValueAs<Work>() == Work.Titles
        ? new AppTitleSource(size.Value, place.ValueAs<TitlePlace>())
        : new SelfDecrypterSource(host.Value.Length > 0 ? host.Value : null, int.TryParse(port.Value, out int number) ? number : null, dump.ValueAs<bool>(), system.IsChecked);

    private string Target => Path.Combine(AppHost.Settings.EffectiveDownloadFolder, Payload.DownloadName);

    private void ShowWork()
    {
        var chosen = work.ValueAs<Work>();
        decrypterSection.IsVisible = chosen == Work.Decrypter;
        titleSection.IsVisible = chosen == Work.Titles;
        buildSection.IsVisible = chosen != Work.Restore;
        consoleSection.IsVisible = chosen == Work.Restore;
        work.Help = work.Selected?.Help;
        RunLabel = chosen == Work.Restore ? T("Restore icons") : T("Build payload");
        if (chosen != Work.Restore)
            needs.Text = T($"The repository has to contain {Payload.SourcePath} and the workflow .github/workflows/{Payload.Workflow}. The settings are saved there as a commit, then GitHub Actions builds the payload.");
        Result = null;
    }

    private async Task<ToolResult?> BuildAsync(Operation operation)
    {
        var target = new PayloadRepository(PayloadRepository.ParseName(repository.Value)!, branch.Value, token.Value);
        string file;
        try { file = await new PayloadBuild(Http.Web, target).RunAsync(Payload, Target, operation); }
        catch (PayloadBuildException ex)
        {
            return new ToolResult(ex.Message)
            {
                IsError = true, Actions = ex.LogAddress.Length > 0 ? [new ResultAction(T("Open the build on GitHub"), () => SystemOpen.Url(ex.LogAddress))] : [],
            };
        }
        if (!unpack.IsChecked) return Done(file, null);

        string folder = FileNames.MakeUnique(Path.Combine(Path.GetDirectoryName(file)!, Path.GetFileNameWithoutExtension(file)));
        Core.Archives.ArchiveExtractor.Extract(file, folder, operation);
        return Done(folder, FolderTree.Paths(folder, "*.elf").FirstOrDefault());

        ToolResult Done(string path, string? payload) => new(T("The payload was built and downloaded."))
        {
            OutputPath = path,
            Actions = payload is null ? [] : AppHost.Tools.Find("payload.sender") is not null && work.ValueAs<Work>() == Work.Titles
                ? [new ResultAction(T("Send to the PS5"), () => AppHost.Navigator.OpenTool("payload.sender", [payload]))]
                : work.ValueAs<Work>() == Work.Decrypter ? [new ResultAction(T("Send to the PS5"), () => AppHost.Navigator.OpenTool("ps5.self", [payload]))] : [],
        };
    }

    private async Task<ToolResult?> RestoreAsync(Operation operation)
    {
        operation.Begin(T("Connecting to the PS5"));
        await using var console = await ConsoleFtp.ConnectAsync(address.Address, operation.Token);
        operation.Begin(T("Looking for icons"));
        var icons = await AppIcons.FindAsync(console, operation);
        if (icons.Count == 0) throw new UserException(T("There are no original icons in /user/appmeta on the console."));
        string question = T(icons.Count, $"The icon0.png file of {icons.Count} app in /user/appmeta will be replaced by its original picture.", $"The icon0.png files of {icons.Count} apps in /user/appmeta will be replaced by their original pictures.");
        if (!await AppHost.Dialogs.ConfirmAsync(T("Restore the icons?"), question, T("Restore"))) return new ToolResult(T("Nothing was changed.")) { IsWarning = true };
        var (restored, failed) = await AppIcons.RestoreAsync(console, icons, operation);
        string text = restored == 0 && failed == 0 ? T("All icons are already the originals.") : T(restored, $"{restored} icon was restored. Restart the PS5 to see it.", $"{restored} icons were restored. Restart the PS5 to see them.");
        return new ToolResult(Sentences(text, failed > 0 ? T(failed, $"{failed} icon could not be restored. See the log.", $"{failed} icons could not be restored. See the log.") : null)) { IsWarning = failed > 0 };
    }
}
