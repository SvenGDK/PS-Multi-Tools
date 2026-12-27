using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps3;

/// <summary>Unpacks firmware files of the PS3.</summary>
public sealed class Ps3PupTool : FormTool
{
    private readonly FileField firmware = new(T("Firmware file"), new FileType(T("PS3 firmware"), "*.pup")) { IsRequired = true, DialogKey = "ps3.firmware", Placeholder = "PS3UPDAT.PUP" };
    private readonly InfoField content = new(T("Content")) { IsVisible = false };
    private readonly FolderField target = new(T("Save to")) { IsRequired = true, DialogKey = "ps3.firmware.files" };
    private readonly CheckField archives = new(T("Unpack the TAR archives inside too"), true)
    {
        Help = T("The packages of the firmware, such as CORE_OS_PACKAGE.pkg, are in update_files.tar."),
    };

    private string? suggestion;

    public Ps3PupTool()
    {
        RunLabel = T("Unpack");
        AddSection(null, firmware, content, target, archives);
        firmware.Changed += path => _ = ReadAsync(path);
    }

    protected override string JobTitle => T($"Unpack {Path.GetFileName(firmware.Value)}");

    public override void UseFiles(IReadOnlyList<string> files)
    {
        Result = null;
        firmware.TryDrop(files[0]);
    }

    protected override async Task<string?> ValidateAsync()
        => await Questions.CanFillAsync(target.Value, T("Unpack")) ? null : "";

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        using var file = PupFile.Open(firmware.Value);
        string folder = target.Value;
        file.Unpack(folder, archives.IsChecked, operation);
        return Task.FromResult<ToolResult?>(new ToolResult(T(file.Entries.Count, $"Firmware {file.Version} was unpacked: {file.Entries.Count} file.", $"Firmware {file.Version} was unpacked: {file.Entries.Count} files.")) { OutputPath = folder });
    }

    private async Task ReadAsync(string path)
    {
        content.IsVisible = false;
        if (!File.Exists(path)) return;
        try
        {
            string text = await Task.Run(() =>
            {
                using var file = PupFile.Open(path);
                return ListOf([T($"Firmware {file.Version}"), ByteSize.Format(ByteSize.OfFile(path)), Counts.Files(file.Entries.Count)]);
            });
            if (firmware.Value != path) return;
            content.Text = text;
            content.IsVisible = true;
            if (target.IsEmpty || target.Value == suggestion) target.Path = suggestion = Path.Combine(Path.GetDirectoryName(path)!, Path.GetFileNameWithoutExtension(path));
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { if (firmware.Value == path) firmware.Error = UserException.Describe(ex); }
    }
}
