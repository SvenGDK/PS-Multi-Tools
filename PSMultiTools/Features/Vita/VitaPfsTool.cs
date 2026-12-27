using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;
using PSMultiTools.Core.Net;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Vita;

/// <summary>Decrypts the PFS protected files of a PS Vita game folder with the external program psvpfsparser.</summary>
public sealed class VitaPfsTool : FormTool
{
    private const string Service = "cma.henkaku.xyz";

    private readonly FolderField source = new(T("Encrypted game or app folder")) { IsRequired = true, MustExist = true, DialogKey = "vita.pfs.in", Help = T("A folder with sce_pfs inside, for example a NoNpDrm dump or an unpacked package.") };
    private readonly FolderField target = new(T("Output folder")) { IsRequired = true, DialogKey = "vita.pfs.out" };
    private readonly TextField zrif = new(T("zRIF key")) { IsCode = true, IsMultiline = true, Placeholder = T("Paste the zRIF key of the game"), Help = T("Games and apps need their zRIF key, also dumps made with NoNpDrm. Only folders with a key file of their own (sealedkey) work without it.") };
    private readonly NoteField service = new(T($"psvpfsparser asks the key service {Service} for keys. The service is run by other people and can be offline."));
    private readonly NoteField onlyWindowsLinux = new(T("psvpfsparser only runs on Windows and Linux."), NoteKind.Warning) { IsVisible = OperatingSystem.IsMacOS() };

    public VitaPfsTool()
    {
        RunLabel = T("Decrypt");
        AddSection(null, source, target);
        AddSection(T("License"), zrif);
        AddSection(null, service, onlyWindowsLinux);
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (files.FirstOrDefault(Directory.Exists) is { } folder) source.TryDrop(folder);
    }

    protected override async Task<string?> ValidateAsync()
    {
        if (OperatingSystem.IsMacOS()) return T("psvpfsparser only runs on Windows and Linux.");
        if (!Parser.Exists) return T($"The program {Path.GetFileName(Parser.Path)} is missing. Put it into {Path.GetDirectoryName(Parser.Path)}.");
        if (BackupWalkFind() is null) return T("This folder has no sce_pfs folder with files.db. It is not a PFS-protected Vita backup.");
        if (zrif.Value.Length > 0 && zrif.Value.Any(char.IsWhiteSpace)) zrif.Text = new string([.. zrif.Value.Where(c => !char.IsWhiteSpace(c))]);
        if (!await IsServiceReachableAsync().ConfigureAwait(false))
            return T($"The key service {Service} cannot be reached. It is needed to decrypt the files and is run by other people. Try again later.");
        return null;
    }

    /// <summary>A short look whether the key service answers, so the user is told before the tool runs.</summary>
    private static async Task<bool> IsServiceReachableAsync()
    {
        try
        {
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(6));
            await Http.GetTextAsync($"http://{Service}/", timeout.Token).ConfigureAwait(false);
            return true;
        }
        catch (Exception ex) when (ex is HttpRequestException or OperationCanceledException or UserException) { return false; }
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        Folders.Create(target.Value);
        var arguments = new List<string> { "-i", source.Value, "-o", target.Value, "-f", Service };
        if (zrif.Value.Length > 0) { arguments.Add("-z"); arguments.Add(zrif.Value); }
        operation.Begin(T("Decrypting the files"));
        var run = await Parser.RunAsync(arguments, operation).ConfigureAwait(false);
        bool failed = run.Output.Contains("Failed to decrypt", StringComparison.OrdinalIgnoreCase) || run.Output.Contains("Failed to decode zRIF", StringComparison.OrdinalIgnoreCase);
        // The program also ends without an error when it has not found a key.
        if (run.Output.Contains("sealedkey does not exist", StringComparison.OrdinalIgnoreCase)) throw new UserException(T("This folder has no key of its own. Enter the zRIF key of the game."));
        if (!run.Succeeded || failed || !Directory.EnumerateFiles(target.Value, "*", SearchOption.AllDirectories).Any())
        {
            if (run.Output.Contains("F00D", StringComparison.OrdinalIgnoreCase)) throw new UserException(T($"The key service {Service} did not answer. Try again later."));
            throw new UserException(T($"psvpfsparser could not decrypt the folder. {run.LastLine}"));
        }
        return new ToolResult(T($"The files were decrypted into {Path.GetFileName(target.Value)}.")) { OutputPath = target.Value };
    }

    private static ExternalTool Parser => ExternalTool.Bundled("psvpfsparser");

    private string? BackupWalkFind() => Core.Library.BackupWalk.FileIn(source.Value, "sce_pfs", "files.db");
}
