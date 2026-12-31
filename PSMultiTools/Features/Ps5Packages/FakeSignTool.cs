using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Dialogs;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Fake signs all decrypted programs in the folder of an app and can bring the originals back.</summary>
public sealed class FakeSignTool : FormTool
{
    private const string Backup = ".esbak";
    private readonly FolderField folder = new(T("Folder of the app or game")) { IsRequired = true, MustExist = true, DialogKey = "ps5.app" };
    private readonly AppInfoField app = new();
    private readonly InfoField programs = new(T("Programs and libraries")) { IsVisible = false };
    private readonly ChoiceField work = new(T("What to do"), [new(T("Fake sign"), true), new(T("Restore the originals"), false)]) { AsButtons = true };
    private readonly CheckField backup = new(T("Keep the originals as .esbak"), true)
    {
        Help = T("They are needed to change the programs again. Packages made with PS Multi Tools leave them out."),
    };
    private bool replaceBackups;

    public FakeSignTool()
    {
        RunLabel = T("Fake sign");
        AddSection(null, folder, app, programs);
        AddSection(T("Options"), work, backup);
        folder.Changed += path => { _ = app.ShowFolderAsync(path); _ = CountAsync(path); };
        work.Changed += _ =>
        {
            backup.IsVisible = IsSigning;
            RunLabel = IsSigning ? T("Fake sign") : T("Restore");
        };
    }

    protected override string JobTitle => IsSigning ? T("Signing programs") : T("Restoring programs");

    public override void UseFiles(IReadOnlyList<string> files) => folder.TryDrop(Directory.Exists(files[0]) ? files[0] : Path.GetDirectoryName(files[0]) ?? "");

    protected override async Task<string?> ValidateAsync()
    {
        replaceBackups = false;
        if (!IsSigning) return null;
        if (!FakeSigner.Program.Exists) FakeSigner.Program.Require();
        var files = await Task.Run(() => Decrypted(folder.Value));
        if (files.Count == 0) return T("There are no decrypted programs in this folder. Signed ones do not have to be signed again.");
        if (!backup.IsChecked)
            return await AppHost.Dialogs.ConfirmAsync(T("Sign without backups?"),
                T(files.Count, $"{files.Count} decrypted program will be replaced. Without a backup it cannot be changed again.", $"{files.Count} decrypted programs will be replaced. Without a backup they cannot be changed again."), T("Sign"), dangerous: true) ? null : "";
        int old = files.Count(f => File.Exists(f + Backup));
        if (old == 0) return null;
        string? choice = await AppHost.Dialogs.ChooseAsync(T("There are older backups"), T(old, $"{old} decrypted program has a backup from an earlier run (.esbak).", $"{old} decrypted programs have a backup from an earlier run (.esbak)."),
            new DialogChoice("cancel", T("Cancel")), new DialogChoice("keep", T("Keep the older ones")), new DialogChoice("replace", T("Replace them"), IsPrimary: true));
        replaceBackups = choice == "replace";
        return choice is "keep" or "replace" ? null : "";
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        var result = IsSigning ? await SignAsync(operation) : Restore(operation);
        Avalonia.Threading.Dispatcher.UIThread.Post(() => _ = CountAsync(folder.Value));
        return result;
    }

    private bool IsSigning => work.ValueAs<bool>();

    private async Task<ToolResult?> SignAsync(Operation operation)
    {
        var files = Decrypted(folder.Value);
        int done = 0, failed = 0;
        foreach (string file in files)
        {
            string name = Path.GetRelativePath(folder.Value, file);
            operation.Report(done + failed, files.Count, T($"Signing {name}"));
            string part = file + ".estemp";
            try
            {
                await FakeSigner.SignAsync(file, part, operation);
                if (backup.IsChecked && (replaceBackups || !File.Exists(file + Backup))) File.Move(file, file + Backup, overwrite: true);
                File.Move(part, file, overwrite: true);
                operation.Log(T($"Signed {name}"));
                done++;
            }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException)
            {
                operation.Log(Titled(name, UserException.Describe(ex)));
                failed++;
            }
            finally { File.Delete(part); }
        }
        return new ToolResult(failed == 0 ? T(done, $"{done} program was signed.", $"{done} programs were signed.") : Sentences(T(done, $"{done} program was signed.", $"{done} programs were signed."), T(failed, $"{failed} program could not be signed and is unchanged. See the log.", $"{failed} programs could not be signed and are unchanged. See the log.")))
        {
            OutputPath = folder.Value, IsWarning = failed > 0 && done > 0, IsError = done == 0,
        };
    }

    private ToolResult Restore(Operation operation)
    {
        var files = Originals(folder.Value);
        if (files.Count == 0) throw new UserException(T("There are no backups (.esbak) in this folder."));
        foreach (string file in files)
        {
            operation.ThrowIfCancelled();
            string original = file[..^Backup.Length];
            File.Move(file, original, overwrite: true);
            operation.Log(T($"Restored {Path.GetRelativePath(folder.Value, original)}"));
        }
        return new ToolResult(T(files.Count, $"{files.Count} program was restored.", $"{files.Count} programs were restored.")) { OutputPath = folder.Value };
    }

    /// <summary>The originals of earlier runs. A file that only has the ending as its name is none.</summary>
    private static List<string> Originals(string path) => [.. FolderTree.Paths(path, "*" + Backup).Where(f => Path.GetFileName(f).Length > Backup.Length)];

    private static List<string> Decrypted(string path) => [.. Ps5Executables.Find(path).Where(f => Ps5Executables.Identify(f) == Ps5ExecutableKind.Decrypted)];

    private async Task CountAsync(string path)
    {
        programs.IsVisible = false;
        if (!Directory.Exists(path)) return;
        try
        {
            var (kinds, backups) = await Task.Run(() => (Ps5Executables.Find(path).Select(Ps5Executables.Identify).ToList(),
                Originals(path).Count));
            if (folder.Value != path) return;
            int decrypted = kinds.Count(k => k == Ps5ExecutableKind.Decrypted), signed = kinds.Count(k => k == Ps5ExecutableKind.Signed);
            programs.Text = ListOf([T(decrypted, $"{decrypted} decrypted", $"{decrypted} decrypted"), T(signed, $"{signed} signed", $"{signed} signed"), backups > 0 ? T(backups, $"{backups} backup", $"{backups} backups") : ""]);
            programs.IsVisible = true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { folder.Error = UserException.Describe(ex); }
    }
}
