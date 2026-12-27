using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps3;

/// <summary>Writes the owner data into TAR archives that the updater of the PS3 expects.</summary>
public sealed class Ps3FixTarTool : FormTool
{
    private readonly FileListField archives = new(T("TAR archives"), new FileType(T("TAR archives"), "*.tar")) { IsRequired = true, DialogKey = "ps3.tar",
        Help = T("The archives themselves are changed. The files inside stay the same.") };
    private readonly CheckField keepCopy = new(T("Keep a copy with the extension .bak"), true);

    public Ps3FixTarTool()
    {
        RunLabel = T("Fix headers");
        AddSection(null, archives, keepCopy);
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        Result = null;
        archives.Files.Clear();
        archives.Add(files);
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        string[] files = [.. archives.Files];
        int entries = 0;
        for (int i = 0; i < files.Length; i++)
        {
            var part = operation.Part((double)i / files.Length, (double)(i + 1) / files.Length);
            part.Begin(T($"Fixing {Path.GetFileName(files[i])}"));
            if (keepCopy.IsChecked)
            {
                string copy = FileNames.MakeUnique(files[i] + ".bak");
                using var source = File.OpenRead(files[i]);
                using var output = new OutputFile(copy, source.Length);
                source.CopyBytesTo(output.Stream, source.Length, part, status: T($"Copying {Path.GetFileName(files[i])}"));
                output.Commit();
                operation.Log(T($"Copy: {copy}"));
            }
            operation.Log(files[i]);
            var changed = TarFixer.Fix(files[i], part);
            foreach (string name in changed) operation.Log($"  {name}");
            entries += changed.Count;
        }
        return Task.FromResult<ToolResult?>(new ToolResult(T(entries, $"The header of {entries} entry was fixed.", $"The headers of {entries} entries were fixed.")) { OutputPath = files[0] });
    }
}
