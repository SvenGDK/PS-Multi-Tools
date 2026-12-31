using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Psp;

/// <summary>Compresses PSP disc images to CSO or ZSO and unpacks CSO, ZSO and DAX back to ISO.</summary>
public sealed class CsoConverterTool : FormTool
{
    private readonly ChoiceField mode = new(T("What to do"), [new Choice(T("Compress to CSO or ZSO"), true), new Choice(T("Unpack to ISO"), false)], 0) { AsButtons = true };
    private readonly FileField source = new(T("Disc image"), new FileType(T("Disc images"), "*.iso", "*.cso", "*.zso", "*.dax"), FileType.Any) { IsRequired = true, DialogKey = "psp.iso" };
    private readonly ChoiceField format = new(T("Format"), [new Choice(T("CSO (works everywhere)"), CompressedIsoFormat.Cso), new Choice(T("ZSO (unpacks faster)"), CompressedIsoFormat.Zso)], 0) { AsButtons = true };
    private readonly ChoiceField level = new(T("Compression level"), Enumerable.Range(1, 9).Select(n => new Choice(n == 1 ? T("1 (fast)") : n == 9 ? T("9 (small)") : n.ToString(System.Globalization.CultureInfo.InvariantCulture), n)), 6);
    private readonly ChoiceField blockSize = new(T("Block size"), [new Choice(T("2 KB (standard)"), 2048), new Choice(T("16 KB"), 16384), new Choice(T("32 KB"), 32768), new Choice(T("64 KB"), 65536)], 0)
    {
        Help = T("2 KB works with every emulator and the PSP. Larger blocks make the file smaller, but need a reader that supports them."),
    };
    private readonly FolderField target = new(T("Output folder")) { DialogKey = "psp.cso", Help = T("Empty: next to the input file.") };

    public CsoConverterTool()
    {
        RunLabel = T("Convert");
        AddSection(null, mode, source);
        var options = AddSection(T("Options"), format, level, blockSize);
        AddSection(null, target);
        mode.Changed += _ => UpdateMode();
        source.Changed += SelectMode;
        UpdateMode();
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (files.FirstOrDefault(File.Exists) is { } path) source.TryDrop(path);
    }

    protected override async Task<string?> ValidateAsync()
    {
        output = OutputPath();
        return File.Exists(output) ? await AppHost.Dialogs.ResolveTargetAsync(output) switch { null => "", var chosen => Replace(chosen) } : null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        if (IsCompress)
        {
            long size = CompressedIso.Compress(source.Value, output, level.ValueAs<int>(), blockSize.ValueAs<int>(), operation, format.ValueAs<CompressedIsoFormat>());
            long original = ByteSize.OfFile(source.Value);
            string text = original > 0 ? T($"{Path.GetFileName(output)} was saved ({ByteSize.Format(size)}, {100.0 * size / original:0}% of the original).") : T($"{Path.GetFileName(output)} was saved ({ByteSize.Format(size)}).");
            return Task.FromResult<ToolResult?>(new ToolResult(text) { OutputPath = output });
        }
        CompressedIso.Decompress(source.Value, output, operation);
        return Task.FromResult<ToolResult?>(new ToolResult(T($"{Path.GetFileName(output)} was saved ({ByteSize.Format(ByteSize.OfFile(output))}).")) { OutputPath = output });
    }

    private string output = "";

    private bool IsCompress => mode.ValueAs<bool>();

    private string? Replace(string chosen) { output = chosen; return null; }

    private string OutputPath()
    {
        string folder = target.IsEmpty ? Path.GetDirectoryName(Path.GetFullPath(source.Value))! : target.Value;
        string extension = IsCompress ? format.ValueAs<CompressedIsoFormat>() == CompressedIsoFormat.Zso ? ".zso" : ".cso" : ".iso";
        return Path.Combine(folder, Path.GetFileNameWithoutExtension(source.Value) + extension);
    }

    /// <summary>Compressed files get unpacked, all others compressed. The first bytes decide, because the name of a file can be wrong.</summary>
    private void SelectMode(string path)
    {
        if (!File.Exists(path)) return;
        try
        {
            using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            mode.Select(!CompressedIsoStream.IsCompressed(file.ReadUpTo(0, 4)));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { /* The conversion says what is wrong with the file. */ }
    }

    private void UpdateMode()
    {
        bool compress = IsCompress;
        RunLabel = compress ? T("Compress") : T("Unpack");
        format.IsVisible = level.IsVisible = blockSize.IsVisible = compress;
        Sections[1].IsVisible = compress;
    }
}
