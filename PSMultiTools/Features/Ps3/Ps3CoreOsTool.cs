using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps3;

/// <summary>What the page does with a CoreOS package or image.</summary>
internal enum CoreOsJob
{
    Decrypt,
    Unpack,
    Pack,
    Encrypt,
    List,
    HexDump,
}

/// <summary>Works on the CoreOS of the firmware: decrypts, unpacks, packs and encrypts it and shows its content.</summary>
public sealed class Ps3CoreOsTool : FormTool
{
    private static readonly FileType Packages = new(Mark("CoreOS packages"), "*.pkg"), Images = new(Mark("CoreOS images"), "*.bin");

    private readonly ChoiceField job = new(T("What to do"),
    [
        new Choice(T("Decrypt"), CoreOsJob.Decrypt, T("Turns CORE_OS_PACKAGE.pkg into an image that can be unpacked.")),
        new Choice(T("Unpack"), CoreOsJob.Unpack, T("Writes the files of an image into a folder.")),
        new Choice(T("Pack"), CoreOsJob.Pack, T("Builds an image from the files of a folder.")),
        new Choice(T("Encrypt"), CoreOsJob.Encrypt, T("Turns an image into a package for the firmware.")),
        new Choice(T("Show files"), CoreOsJob.List, T("Lists the files of an image with position and size.")),
        new Choice(T("Hex dump"), CoreOsJob.HexDump, T("Writes the bytes of a file as text.")),
    ]) { AsButtons = true, Help = T("Turns CORE_OS_PACKAGE.pkg into an image that can be unpacked.") };

    private readonly FileField decryptSource = new(T("CoreOS package"), Packages) { IsRequired = true, DialogKey = "ps3.coreos",
        Help = T("CORE_OS_PACKAGE.pkg from the update_files folder of an unpacked firmware file.") };
    private readonly SaveField decryptTarget = new(T("Save image to"), Images) { IsRequired = true, DialogKey = "ps3.coreos" };
    private readonly FileField unpackSource = new(T("CoreOS image")) { IsRequired = true, DialogKey = "ps3.coreos", Help = T("The decrypted image.") };
    private readonly FolderField unpackTarget = new(T("Save files to")) { IsRequired = true, DialogKey = "ps3.coreos.files" };
    private readonly FolderField packSource = new(T("Folder with the files")) { IsRequired = true, MustExist = true, DialogKey = "ps3.coreos.files" };
    private readonly FileField packOriginal = new(T("Original image")) { DialogKey = "ps3.coreos",
        Help = T("Optional. The new image gets the same order, positions and size as the original.") };
    private readonly SaveField packTarget = new(T("Save image to"), Images) { IsRequired = true, DialogKey = "ps3.coreos" };
    private readonly FileField encryptSource = new(T("CoreOS image")) { IsRequired = true, DialogKey = "ps3.coreos" };
    private readonly SaveField encryptTarget = new(T("Save package to"), Packages) { IsRequired = true, DialogKey = "ps3.coreos" };
    private readonly FileField listSource = new(T("CoreOS image")) { IsRequired = true, DialogKey = "ps3.coreos" };
    private readonly FileField hexSource = new(T("File")) { IsRequired = true, DialogKey = "ps3.coreos" };
    private readonly SaveField hexTarget = new(T("Save to"), new FileType(T("Hex dumps"), "*.hex")) { IsRequired = true, DialogKey = "ps3.coreos" };
    private readonly Dictionary<CoreOsJob, FormSection> forms;

    public Ps3CoreOsTool()
    {
        AddSection(null, job);
        forms = new()
        {
            [CoreOsJob.Decrypt] = AddSection(T("Decrypt a package"), decryptSource, decryptTarget),
            [CoreOsJob.Unpack] = AddSection(T("Unpack an image"), unpackSource, unpackTarget),
            [CoreOsJob.Pack] = AddSection(T("Pack an image"), packSource, packOriginal, packTarget),
            [CoreOsJob.Encrypt] = AddSection(T("Encrypt an image"), encryptSource, encryptTarget,
                new NoteField(T("The new package has no valid signature, so only custom firmware accepts it. A damaged CoreOS can make a console unusable."), NoteKind.Warning)),
            [CoreOsJob.List] = AddSection(T("Show the files of an image"), listSource),
            [CoreOsJob.HexDump] = AddSection(T("Write a hex dump"), hexSource, hexTarget),
        };
        job.Changed += _ =>
        {
            if (!IsBusy) { Result = null; ClearLogCommand.Execute(null); }
            ShowJob();
        };
        decryptSource.Changed += path => Suggest(decryptTarget, path, ".bin");
        unpackSource.Changed += path =>
        {
            if (File.Exists(path) && unpackTarget.IsEmpty) unpackTarget.Path = Path.Combine(Path.GetDirectoryName(path)!, Path.GetFileNameWithoutExtension(path));
        };
        encryptSource.Changed += path => Suggest(encryptTarget, path, "_new.pkg");
        hexSource.Changed += path => Suggest(hexTarget, path, ".hex");
        ShowJob();
    }

    internal CoreOsJob Job { get => job.ValueAs<CoreOsJob>(); set => job.Select(value); }

    protected override string JobTitle => Titled("CoreOS", Job switch
    {
        CoreOsJob.List => T("Show files", "name of a running job"),
        CoreOsJob.HexDump => T("Write hex dump", "name of a running job"),
        CoreOsJob.Decrypt => T("Decrypt", "name of a running job"),
        CoreOsJob.Unpack => T("Unpack", "name of a running job"),
        CoreOsJob.Pack => T("Pack", "name of a running job"),
        _ => T("Encrypt", "name of a running job"),
    });

    public override void UseFiles(IReadOnlyList<string> files)
    {
        Result = null;
        if (Directory.Exists(files[0])) Job = CoreOsJob.Pack;
        else if (FileNames.HasExtension(files[0], ".pkg")) Job = CoreOsJob.Decrypt;
        else if (Job is CoreOsJob.Decrypt or CoreOsJob.Pack) Job = CoreOsJob.Unpack;
        PathField field = Job switch { CoreOsJob.Decrypt => decryptSource, CoreOsJob.Unpack => unpackSource, CoreOsJob.Pack => packSource, CoreOsJob.Encrypt => encryptSource,
            CoreOsJob.List => listSource, _ => hexSource };
        field.TryDrop(files[0]);
    }

    protected override async Task<string?> ValidateAsync()
    {
        if (Job == CoreOsJob.Unpack) return await Questions.CanFillAsync(unpackTarget.Value, T("Unpack")) ? null : "";
        var target = Job switch { CoreOsJob.Decrypt => decryptTarget, CoreOsJob.Pack => packTarget, CoreOsJob.Encrypt => encryptTarget, CoreOsJob.HexDump => hexTarget, _ => null };
        return target is null || await Questions.CanSaveAsync(target) ? null : "";
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        switch (Job)
        {
            case CoreOsJob.Decrypt:
                string image = decryptTarget.Value;
                var decrypted = await CoreOsPackage.DecryptAsync(decryptSource.Value, image, operation);
                return new ToolResult(T(decrypted.Entries.Count, $"The package was decrypted. The image has {decrypted.Entries.Count} file.", $"The package was decrypted. The image has {decrypted.Entries.Count} files.")) { OutputPath = image,
                    Actions = [new ResultAction(T("Unpack it"), () => Continue(CoreOsJob.Unpack, unpackSource, image))] };

            case CoreOsJob.Unpack:
                string folder = unpackTarget.Value, original = unpackSource.Value;
                var unpacked = CoreOsImage.Unpack(original, folder, operation);
                return new ToolResult(T(unpacked.Entries.Count, $"{unpacked.Entries.Count} file was unpacked.", $"{unpacked.Entries.Count} files were unpacked."))
                {
                    OutputPath = folder,
                    Actions = [new ResultAction(T("Pack them again"), () => { packOriginal.Path = original; Continue(CoreOsJob.Pack, packSource, folder); })],
                };

            case CoreOsJob.Pack:
                string packed = packTarget.Value;
                var result = CoreOsImage.Pack(packSource.Value, packed, packOriginal.IsEmpty ? null : packOriginal.Value, operation);
                return new ToolResult(T(result.Entries.Count, $"The image was built with {result.Entries.Count} file.", $"The image was built with {result.Entries.Count} files.")) { OutputPath = packed,
                    Actions = [new ResultAction(T("Encrypt it"), () => Continue(CoreOsJob.Encrypt, encryptSource, packed))] };

            case CoreOsJob.Encrypt:
                await CoreOsPackage.EncryptAsync(encryptSource.Value, encryptTarget.Value, operation);
                return new ToolResult(T("The image was encrypted and the package was checked.")) { OutputPath = encryptTarget.Value };

            case CoreOsJob.List:
                var listed = CoreOsImage.Load(listSource.Value);
                operation.Log(T($"Version {listed.Version}, image size {Counts.Bytes(listed.ImageSize)}, file size {Counts.Bytes(listed.FileSize)}"));
                operation.Log(T("Offset         Size  Name"));
                foreach (var entry in listed.Entries) operation.Log(CoreOsImage.Describe(entry));
                return new ToolResult(T(listed.Entries.Count, $"The image has {listed.Entries.Count} file. The list is in the log.", $"The image has {listed.Entries.Count} files. The list is in the log."));

            default:
                long size = HexDump.Write(hexSource.Value, hexTarget.Value, operation);
                return new ToolResult(T($"The hex dump of {ByteSize.Format(size)} was written.")) { OutputPath = hexTarget.Value };
        }
    }

    private void ShowJob()
    {
        foreach (var (key, form) in forms) form.IsVisible = key == Job;
        RunLabel = Job switch
        {
            CoreOsJob.List => T("Show files"),
            CoreOsJob.HexDump => T("Write hex dump"),
            CoreOsJob.Decrypt => T("Decrypt"),
            CoreOsJob.Unpack => T("Unpack"),
            CoreOsJob.Pack => T("Pack"),
            _ => T("Encrypt"),
        };
    }

    private void Continue(CoreOsJob next, PathField field, string path)
    {
        Job = next;
        field.Path = path;
    }

    private static void Suggest(SaveField target, string source, string ending)
    {
        if (File.Exists(source) && target.IsEmpty) target.Path = Path.Combine(Path.GetDirectoryName(source)!, Path.GetFileNameWithoutExtension(source) + ending);
    }
}
