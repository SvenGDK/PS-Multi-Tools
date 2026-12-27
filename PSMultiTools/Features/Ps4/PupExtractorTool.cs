using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Tools;
using PSMultiTools.Services;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps4;

/// <summary>Splits a decrypted PUP update of the PS4 or PS5 into its parts, or a downloaded PS4 update into its two files.</summary>
public sealed class PupExtractorTool : FormTool
{
    private readonly FileField pup = new(T("PUP update file"), new FileType(T("PUP files"), "*.pup", "*.dec"), FileType.Any) { IsRequired = true, DialogKey = "pup" };
    private readonly FolderField target = new(T("Output folder")) { DialogKey = "pup.out", Help = T("Empty: a folder next to the file with its name.") };
    private readonly CheckField tables = new(T("Also write the block tables")) { Help = T("The tables contain the checksums of the blocks. Only needed to study firmware.") };
    private readonly InfoField info = new(T("File"));

    public PupExtractorTool()
    {
        RunLabel = T("Unpack");
        AddSection(null, pup, target);
        AddSection(T("Options"), tables);
        fileSection = AddSection(T("File"), info);
        fileSection.IsVisible = false;
        pup.Changed += _ => ReadInfo();
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (files.Count > 0 && pup.TryDrop(files[0])) ReadInfo();
    }

    protected override async Task<string?> ValidateAsync()
    {
        chosenFolder = target.IsEmpty ? FileNames.MakeUnique(Path.Combine(Path.GetDirectoryName(Path.GetFullPath(pup.Value))!, CleanName())) : target.Value;
        if (Directory.Exists(chosenFolder) && Directory.EnumerateFileSystemEntries(chosenFolder).Any()
            && !await AppHost.Dialogs.ConfirmAsync(T("Folder is not empty"), T($"{chosenFolder} already contains files. Files with the same name are replaced."), T("Unpack here"))) return "";
        return null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        using var file = PupFile.Open(pup.Value);
        var result = file.Extract(chosenFolder, tables.IsChecked, operation);
        string message = Sentences(T(result.Written, $"{result.Written} part was written.", $"{result.Written} parts were written."), result.Failed.Count == 0 ? null
            : T(result.Failed.Count, $"{result.Failed.Count} part could not be read: {ListOf(result.Failed)}.", $"{result.Failed.Count} parts could not be read: {ListOf(result.Failed)}."));
        return Task.FromResult<ToolResult?>(new ToolResult(message) { OutputPath = chosenFolder, IsWarning = result.Failed.Count > 0 });
    }

    private string chosenFolder = "";

    private string CleanName()
    {
        string name = Path.GetFileName(pup.Value);
        foreach (string end in (string[])[".pup.dec", ".PUP.dec", ".dec", ".pup", ".PUP"]) if (name.EndsWith(end, StringComparison.OrdinalIgnoreCase)) return name[..^end.Length];
        return Path.GetFileNameWithoutExtension(name);
    }

    private readonly FormSection fileSection;

    private void ReadInfo()
    {
        info.Text = "";
        fileSection.IsVisible = !pup.IsEmpty && File.Exists(pup.Value);
        if (pup.IsEmpty || !File.Exists(pup.Value)) return;
        try
        {
            using var file = PupFile.Open(pup.Value);
            info.Text = file.IsContainer ? T(file.Parts.Count, $"Downloaded {(file.IsPs5 ? "PS5" : "PS4")} update with {file.Parts.Count} encrypted file", $"Downloaded {(file.IsPs5 ? "PS5" : "PS4")} update with {file.Parts.Count} encrypted files") : T(file.Parts.Count, $"Decrypted {(file.IsPs5 ? "PS5" : "PS4")} update with {file.Parts.Count} part", $"Decrypted {(file.IsPs5 ? "PS5" : "PS4")} update with {file.Parts.Count} parts");
        }
        catch (Exception ex) when (ex is UserException or IOException) { info.Text = UserException.Describe(ex); }
    }
}
