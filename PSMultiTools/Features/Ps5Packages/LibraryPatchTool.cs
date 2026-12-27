using System.Buffers.Binary;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Patches decrypted libraries with BPS files, creates such files and has the libc patch for firmware 6.xx.</summary>
public sealed class LibraryPatchTool : FormTool
{
    private enum Work { Apply, Create, Libc }

    private static readonly FileType Libraries = new(Mark("Libraries and programs"), "*.prx", "*.sprx", "*.elf", "*.self", "*.bin");
    private static readonly FileType Patches = new(Mark("BPS patches"), "*.bps");
    private readonly ChoiceField work = new(T("What to do"), [new(T("Apply a patch"), Work.Apply), new(T("Create a patch"), Work.Create), new(T("libc patch for 6.xx"), Work.Libc)])
    {
        AsButtons = true,
    };
    private readonly FileField library = new(T("Decrypted library"), Libraries) { IsRequired = true, DialogKey = "ps5.library" };
    private readonly InfoField crc = new("CRC-32") { IsVisible = false };
    private readonly InfoField md5 = new("MD5") { IsVisible = false };
    private readonly InfoField sha1 = new("SHA-1") { IsVisible = false };
    private readonly FileField patch = new(T("BPS patch"), Patches) { IsRequired = true, DialogKey = "ps5.patch" };
    private readonly InfoField needed = new(T("Made for")) { IsVisible = false };
    private readonly FileField changed = new(T("Changed library"), Libraries) { IsRequired = true, DialogKey = "ps5.library", IsVisible = false };
    private readonly FolderField folder = new(T("Save the patched library to")) { DialogKey = "ps5.patched", Help = T("Empty: the library itself is replaced.") };
    private readonly CheckField backup = new(T("Keep the original as name_unpatched.bak"), true);
    private readonly SaveField patchTarget = new(T("Save the patch as"), Patches) { IsRequired = true, DialogKey = "ps5.patch", IsVisible = false };
    private CancellationTokenSource? hashing;

    public LibraryPatchTool()
    {
        RunLabel = T("Apply patch");
        AddSection(null, work);
        AddSection(T("Files"), library, crc, md5, sha1, patch, needed, changed);
        AddSection(T("Result"), folder, backup, patchTarget);
        work.Changed += _ => ShowWork();
        library.Changed += path => _ = ShowHashesAsync(path);
        patch.Changed += ShowPatch;
        library.Help = T("Signed libraries have to be decrypted on the console first.");
    }

    protected override string JobTitle => work.ValueAs<Work>() == Work.Create ? T("Creating the patch") : T("Patching the library");

    public override void UseFiles(IReadOnlyList<string> files)
    {
        foreach (string file in files)
        {
            if (Patches.Matches(file)) { work.Select(Work.Apply); patch.TryDrop(file); }
            else library.TryDrop(file);
        }
    }

    protected override async Task<string?> ValidateAsync()
    {
        if (IsSigned(library.Value)) return T($"{Path.GetFileName(library.Value)} is signed. Only decrypted libraries can be patched.");
        if (work.ValueAs<Work>() == Work.Create) return null;
        string target = Target;
        bool isSame = string.Equals(Path.GetFullPath(target), Path.GetFullPath(library.Value), StringComparison.OrdinalIgnoreCase);
        if (isSame && !backup.IsChecked)
            return await AppHost.Dialogs.ConfirmAsync(T("Replace the library?"), T($"{Path.GetFileName(target)} will be changed without a backup."), T("Replace"), dangerous: true) ? null : "";
        return !isSame && File.Exists(target) && !await AppHost.Dialogs.ConfirmAsync(T("Replace the file?"), T($"{Path.GetFileName(target)} is already in {folder.Value}."),
            T("Replace")) ? "" : null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        byte[] source = Read(library.Value);
        switch (work.ValueAs<Work>())
        {
            case Work.Create:
                byte[] created = BpsPatch.Create(source, Read(changed.Value));
                OutputFile.WriteAllBytes(patchTarget.Value, created);
                return Done(T($"The patch was saved ({ByteSize.Format(created.Length)})."), patchTarget.Value);
            case Work.Libc:
                byte[] result = LibcPatch.Apply(source, out int count);
                if (count == 0)
                    throw new UserException(LibcPatch.IsApplied(source) ? T("This library is already patched.")
                        : T("This library does not contain the function that the patch changes. Choose the libc.prx of the game."));
                operation.Log(T(count, $"{count} place changed.", $"{count} places changed."));
                Save(source, result, operation);
                return Done(T("libc was patched."), Target);
            default:
                var file = BpsPatch.Parse(Read(patch.Value));
                operation.Log(T($"Patch for CRC-32 {file.SourceCrc:X8}, result {file.TargetCrc:X8}"));
                Save(source, file.Apply(source, operation), operation);
                return Done(T($"{Path.GetFileName(Target)} was patched."), Target);
        }

        static Task<ToolResult?> Done(string text, string path) => Task.FromResult<ToolResult?>(new ToolResult(text) { OutputPath = path });
    }

    private string Target => folder.IsEmpty ? library.Value : Path.Combine(folder.Value, Path.GetFileName(library.Value));

    private void Save(byte[] source, byte[] result, Operation operation)
    {
        if (backup.IsChecked)
        {
            string copy = Path.Combine(Path.GetDirectoryName(Path.GetFullPath(Target))!, Path.GetFileName(library.Value) + "_unpatched.bak");
            if (File.Exists(copy)) operation.Log(T($"{Path.GetFileName(copy)} already exists and is kept."));
            else OutputFile.WriteAllBytes(copy, source);
        }
        OutputFile.WriteAllBytes(Target, result);
    }

    private static byte[] Read(string path) => ByteSize.OfFile(path) <= 1 << 30 ? File.ReadAllBytes(path)
        : throw new UserException(T($"{Path.GetFileName(path)} is larger than 1 GB."));

    /// <summary>Signed programs of PS4 and PS5 start with one of two numbers.</summary>
    private static bool IsSigned(string path)
    {
        using var file = File.OpenRead(path);
        return file.ReadUpTo(0, 4) is { Length: 4 } head && BinaryPrimitives.ReadUInt32BigEndian(head) is 0x4F153D1D or 0x5414F5EE;
    }

    private void ShowWork()
    {
        var chosen = work.ValueAs<Work>();
        patch.IsVisible = chosen == Work.Apply;
        needed.IsVisible = patch.IsVisible && needed.Text.Length > 0;
        changed.IsVisible = patchTarget.IsVisible = chosen == Work.Create;
        folder.IsVisible = backup.IsVisible = chosen != Work.Create;
        library.Label = chosen == Work.Create ? T("Original library") : T("Decrypted library");
        RunLabel = chosen == Work.Create ? T("Create patch") : T("Apply patch");
        Result = null;
    }

    private async Task ShowHashesAsync(string path)
    {
        hashing?.Cancel();
        crc.IsVisible = md5.IsVisible = sha1.IsVisible = false;
        if (!File.Exists(path)) return;
        var stop = hashing = new CancellationTokenSource();
        try
        {
            var sums = await Task.Run(() => FileChecksums.Of(path, new Operation(token: stop.Token)), stop.Token);
            (crc.Text, md5.Text, sha1.Text) = (sums.Crc32Text, sums.Md5, sums.Sha1);
            crc.IsVisible = md5.IsVisible = sha1.IsVisible = true;
        }
        catch (OperationCanceledException) { /* Another file was chosen. */ }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { library.Error = UserException.Describe(ex); }
    }

    private void ShowPatch(string path)
    {
        (needed.Text, needed.IsVisible) = ("", false);
        if (!File.Exists(path)) return;
        try
        {
            var file = BpsPatch.Parse(Read(path));
            (needed.Text, needed.IsVisible) = (T($"a file with {file.SourceSize:N0} bytes and CRC-32 {file.SourceCrc:X8}"), true);
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { patch.Error = UserException.Describe(ex); }
    }
}
