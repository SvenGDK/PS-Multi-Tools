using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps3;

/// <summary>What the page does with an image.</summary>
internal enum Ps3IsoJob
{
    Create,
    Extract,
    Patch,
    Split,
    Join,
    Decrypt,
}

/// <summary>Creates, extracts, patches, splits, joins and decrypts disc images. Every job has a form of its own.</summary>
public sealed class Ps3IsoTool : FormTool
{
    private static string NoGame => T("This is not a PS3 disc image.");
    private static string NoFolder => T("This folder is not a disc game. Choose the folder that contains PS3_GAME.");
    private static readonly FileType Images = new(Mark("PS3 disc images"), "*.iso", "*.iso.0"), WholeImages = new(Mark("PS3 disc images"), "*.iso"),
        FirstParts = new(Mark("First parts"), "*.iso.0", "*.66600");

    private readonly ChoiceField job = new(T("What to do"),
    [
        new Choice(T("Create"), Ps3IsoJob.Create, T("Builds a disc image from a game folder.")),
        new Choice(T("Extract"), Ps3IsoJob.Extract, T("Writes the files of a disc image into a folder.")),
        new Choice(T("Patch"), Ps3IsoJob.Patch, T("Lets a game start on older firmware.")),
        new Choice(T("Split"), Ps3IsoJob.Split, T("Cuts a disc image into parts of 4 GB for FAT32 drives.")),
        new Choice(T("Join"), Ps3IsoJob.Join, T("Puts the parts of a disc image or of a large game file together.")),
        new Choice(T("Decrypt"), Ps3IsoJob.Decrypt, T("Makes an encrypted disc image readable with the key of its disc.")),
    ]) { AsButtons = true, Help = T("Builds a disc image from a game folder.") };

    private readonly FolderField createFolder = new(T("Game folder")) { MustExist = true, IsRequired = true, DialogKey = "ps3.games",
        Help = T("The folder that contains PS3_GAME. The firmware in PS3_UPDATE is left out. Backups do not need it.") };
    private readonly SaveField createTarget = new(T("Save to"), WholeImages) { IsRequired = true, DialogKey = "ps3.iso" };
    private readonly CheckField createSplit = new(T("Split into parts of 4 GB for FAT32 drives"));
    private readonly GameCardField createCard = new();

    private readonly FileField extractIso = new(T("ISO file"), Images) { IsRequired = true, DialogKey = "ps3.iso" };
    private readonly FolderField extractTarget = new(T("Save to")) { IsRequired = true, DialogKey = "ps3.games" };
    private readonly CheckField extractSplit = new(T("Split files over 4 GB for FAT32 drives"))
    {
        Help = T("Large files become parts with the extensions .66600, .66601 and so on. Backup managers on the console read them."),
    };

    private readonly GameCardField extractCard = new();

    private readonly FileField patchIso = new(T("ISO file"), Images) { IsRequired = true, DialogKey = "ps3.iso" };
    private readonly ChoiceField patchVersion = new(T("Lowest firmware"), Ps3IsoTools.PatchVersions.Select(v => new Choice(v, v)))
    {
        Help = T("Higher requirements in PARAM.SFO and in the programs of the game are lowered to this version."),
    };

    private readonly GameCardField patchCard = new();

    private readonly FileField splitIso = new(T("ISO file"), WholeImages) { IsRequired = true, DialogKey = "ps3.iso" };
    private readonly FolderField splitTarget = new(T("Save to")) { DialogKey = "ps3.parts", Help = T("Empty: next to the ISO file. The ISO file itself is kept.") };
    private readonly GameCardField splitCard = new();

    private readonly FileField joinPart = new(T("First part"), FirstParts) { IsRequired = true, DialogKey = "ps3.parts",
        Help = T("The file that ends with .iso.0 or .66600. The other parts have to be in the same folder.") };
    private readonly SaveField joinTarget = new(T("Save to")) { IsRequired = true, DialogKey = "ps3.iso" };

    private readonly FileField decryptIso = new(T("Encrypted ISO"), WholeImages) { IsRequired = true, DialogKey = "ps3.iso" };
    private readonly DiscKeyField decryptKey;
    private readonly SaveField decryptTarget = new(T("Save to"), WholeImages) { IsRequired = true, DialogKey = "ps3.iso" };
    private readonly GameCardField decryptCard = new();

    private readonly Dictionary<Ps3IsoJob, FormSection> forms;
    private readonly HashSet<PathField> suggested = [];
    private string? keyOwner;

    public Ps3IsoTool()
    {
        decryptKey = new DiscKeyField(T("Disc key (32 hex characters or .dkey file)"), () => FindKeyAsync(isAutomatic: false));
        AddSection(null, job);
        forms = new()
        {
            [Ps3IsoJob.Create] = AddSection(T("Create an ISO file"), createFolder, createCard, createTarget, createSplit),
            [Ps3IsoJob.Extract] = AddSection(T("Extract an ISO file"), extractIso, extractCard, extractTarget, extractSplit),
            [Ps3IsoJob.Patch] = AddSection(T("Patch an ISO file"), patchIso, patchCard, patchVersion,
                new NoteField(T("The ISO file itself is changed. Copy it first if you may need the original."), NoteKind.Warning)),
            [Ps3IsoJob.Split] = AddSection(T("Split an ISO file"), splitIso, splitCard, splitTarget),
            [Ps3IsoJob.Join] = AddSection(T("Join parts"), joinPart, joinTarget),
            [Ps3IsoJob.Decrypt] = AddSection(T("Decrypt an ISO file"), decryptIso, decryptCard, decryptKey, decryptTarget),
        };
        job.Changed += _ => { ClearJob(); ShowJob(); };
        createFolder.Changed += path => _ = ReadAsync(createCard, path, NoFolder,
            game => Suggest(createTarget, NextTo(Ps3GameFolder.Find(path) ?? path, Ps3GameFolder.IsoName(game.Title, game.TitleId) + ".iso")));
        extractIso.Changed += path => _ = ReadAsync(extractCard, path, NoGame, _ => Suggest(extractTarget, NextTo(path, Path.GetFileNameWithoutExtension(SplitFiles.JoinedName(path)))));
        patchIso.Changed += path => _ = ReadAsync(patchCard, path, NoGame);
        splitIso.Changed += path => _ = ReadAsync(splitCard, path, NoGame);
        joinPart.Changed += path => { if (File.Exists(path)) Suggest(joinTarget, NextTo(path, SplitFiles.JoinedName(path))); };
        decryptIso.Changed += path => _ = PrepareDecryptionAsync(path);
        ShowJob();
    }

    internal Ps3IsoJob Job { get => job.ValueAs<Ps3IsoJob>(); set => job.Select(value); }

    protected override string JobTitle => Titled(Job switch
    {
        Ps3IsoJob.Create => T("Create ISO", "name of a running job"),
        Ps3IsoJob.Extract => T("Extract ISO", "name of a running job"),
        Ps3IsoJob.Patch => T("Patch ISO", "name of a running job"),
        Ps3IsoJob.Split => T("Split ISO", "name of a running job"),
        Ps3IsoJob.Join => T("Join parts", "name of a running job"),
        _ => T("Decrypt ISO", "name of a running job"),
    }, Path.GetFileName(Path.TrimEndingDirectorySeparator(Input.Value)));

    private PathField Input => Job switch { Ps3IsoJob.Create => createFolder, Ps3IsoJob.Extract => extractIso, Ps3IsoJob.Patch => patchIso, Ps3IsoJob.Split => splitIso,
        Ps3IsoJob.Join => joinPart, _ => decryptIso };

    private string SplitFolder => splitTarget.IsEmpty ? Path.GetDirectoryName(Path.GetFullPath(splitIso.Value))! : splitTarget.Value;

    public override void UseFiles(IReadOnlyList<string> files)
    {
        string path = files[0];
        if (Directory.Exists(path)) Job = Ps3IsoJob.Create;
        else if (SplitFiles.IsPart(path)) Job = Ps3IsoJob.Join;
        else if (Job is Ps3IsoJob.Create or Ps3IsoJob.Join) Job = Ps3IsoJob.Extract;
        Input.TryDrop(path);
    }

    /// <summary>Opens the page for one job, with the file or folder of a library entry.</summary>
    internal static void Open(Ps3IsoJob job, string path) => AppHost.Navigator.OpenTool("ps3.iso", tool =>
    {
        var page = (Ps3IsoTool)tool;
        page.ClearJob();
        page.Job = job;
        page.Input.TryDrop(path);
    });

    protected override async Task<string?> ValidateAsync()
    {
        if (Job == Ps3IsoJob.Create && Ps3GameFolder.Find(createFolder.Value) is null)
        {
            createFolder.Error = NoFolder;
            return "";
        }
        bool canStart = Job switch
        {
            Ps3IsoJob.Create => (!createSplit.IsChecked || await Questions.CanSplitAsync(createTarget.Value + ".0")) && await Questions.CanSaveAsync(createTarget),
            Ps3IsoJob.Extract => await Questions.CanFillAsync(extractTarget.Value, T("Extract")),
            Ps3IsoJob.Split => await Questions.CanSplitAsync(Path.Combine(SplitFolder, Path.GetFileName(splitIso.Value) + ".0")),
            Ps3IsoJob.Join => await Questions.CanSaveAsync(joinTarget),
            Ps3IsoJob.Decrypt => await Questions.CanSaveAsync(decryptTarget),
            _ => true,
        };
        return canStart ? null : "";
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        switch (Job)
        {
            case Ps3IsoJob.Create:
                var files = Ps3IsoBuilder.Create(createFolder.Value, createTarget.Value, createSplit.IsChecked, operation);
                return new ToolResult(files.Count == 1 ? T("The ISO file was created.") : T(files.Count, $"The ISO file was created in {files.Count} part.", $"The ISO file was created in {files.Count} parts.")) { OutputPath = files[0] };

            case Ps3IsoJob.Extract:
                using (var iso = Ps3Iso.Open(extractIso.Value))
                {
                    int count = Ps3IsoTools.Extract(iso, extractTarget.Value, extractSplit.IsChecked, operation);
                    bool encrypted = iso.IsEncrypted == true;
                    string text = T(count, $"{count} file was extracted.", $"{count} files were extracted.");
                    return new ToolResult(encrypted ? Sentences(text, T("The image is encrypted, so the game files cannot be used until the image is decrypted.")) : text)
                    {
                        OutputPath = extractTarget.Value, IsWarning = encrypted,
                        Actions = encrypted ? [new ResultAction(T("Decrypt the image"), () => Open(Ps3IsoJob.Decrypt, extractIso.Value))] : [],
                    };
                }

            case Ps3IsoJob.Patch:
                using (var iso = Ps3Iso.Open(patchIso.Value, writable: true))
                {
                    var patched = Ps3IsoTools.Patch(iso, patchVersion.ValueAs<string>(), operation);
                    foreach (string program in patched.Programs) operation.Log(T($"Changed {program}"));
                    string version = patchVersion.ValueAs<string>();
                    return new ToolResult(!patched.ParametersChanged && patched.Programs.Count == 0 ? T($"Nothing had to be changed. The game already starts on firmware {version}.")
                        : Sentences(T($"The game asks for firmware {version} now."), T(patched.Programs.Count, $"{patched.Programs.Count} program was changed.", $"{patched.Programs.Count} programs were changed."))) { OutputPath = patchIso.Value };
                }

            case Ps3IsoJob.Split:
                var parts = SplitFiles.SplitIso(splitIso.Value, SplitFolder, operation);
                return new ToolResult(T(parts.Count, $"The ISO file was split into {parts.Count} part.", $"The ISO file was split into {parts.Count} parts.")) { OutputPath = parts[0] };

            case Ps3IsoJob.Join:
                string joined = SplitFiles.Join(joinPart.Value, joinTarget.Value, operation);
                return new ToolResult(T("The parts were joined.")) { OutputPath = joined };

            default:
                string target = decryptTarget.Value;
                await Ps3IsoDecryption.DecryptAsync(decryptIso.Value, DiscKeys.FromInput(decryptKey.Value), target, operation);
                return new ToolResult(T("The ISO file was decrypted.")) { OutputPath = target,
                    Actions = [new ResultAction(T("Extract it"), () => Open(Ps3IsoJob.Extract, target)), new ResultAction(T("Patch it"), () => Open(Ps3IsoJob.Patch, target))] };
        }
    }

    /// <summary>Removes result and log of the last job, they do not belong to the next one.</summary>
    private void ClearJob()
    {
        if (IsBusy) return;
        Result = null;
        ClearLogCommand.Execute(null);
    }

    private void ShowJob()
    {
        foreach (var (key, form) in forms) form.IsVisible = key == Job;
        RunLabel = Job switch { Ps3IsoJob.Create => T("Create ISO"), Ps3IsoJob.Extract => T("Extract ISO"), Ps3IsoJob.Patch => T("Patch ISO"), Ps3IsoJob.Split => T("Split ISO"),
            Ps3IsoJob.Join => T("Join parts"), _ => T("Decrypt ISO") };
    }

    private async Task ReadAsync(GameCardField card, string path, string nothing, Action<Ps3GameSummary>? found = null)
    {
        Ps3GameSummary? summary = null;
        if (await card.ShowAsync(path, () => (summary = Ps3GameSummary.Read(path)) is { } game ? new GameCard(game.Title, game.Description, game.Cover) : null, nothing)
            && summary is not null)
            found?.Invoke(summary);
    }

    /// <summary>Fills an empty target or replaces an earlier suggestion, but never what the user has entered.</summary>
    private void Suggest(PathField field, string path)
    {
        if (!field.IsEmpty && !suggested.Contains(field)) return;
        field.Path = path;
        suggested.Add(field);
        field.Changed += Forget;

        void Forget(string value)
        {
            field.Changed -= Forget;
            if (value != path) suggested.Remove(field);
        }
    }

    private async Task PrepareDecryptionAsync(string path)
    {
        decryptKey.Help = null;
        if (File.Exists(path))
        {
            // A key belongs to one disc.
            if (keyOwner is not null && keyOwner != path) decryptKey.Text = "";
            keyOwner = path;
        }
        try
        {
            await ReadAsync(decryptCard, path, NoGame, _ => Suggest(decryptTarget, NextTo(path, Ps3IsoDecryption.SuggestName(path))));
            if (File.Exists(path) && decryptIso.Value == path) await FindKeyAsync(isAutomatic: true);
        }
        catch (Exception ex) { AppLog.Error("The key search failed", ex); }
    }

    /// <summary>Fills in the key of the chosen image.</summary>
    /// <param name="isAutomatic">True right after the image was chosen: a missing key is only mentioned.</param>
    private async Task FindKeyAsync(bool isAutomatic)
    {
        string iso = decryptIso.Value;
        if (decryptIso.Check() is { } problem) { decryptIso.Error = problem; return; }
        try
        {
            var (found, id) = await Task.Run(() =>
            {
                using var image = Ps3Iso.Open(iso);
                string titleId = image.ReadSfo()?.Text("TITLE_ID") ?? "";
                return (image.IsEncrypted == false ? null : DiscKeys.Find(iso, titleId, image.Data.Length, DiscKeys.TableFile), titleId);
            });
            if (decryptIso.Value != iso || (isAutomatic && decryptKey.Value.Length > 0)) return;
            if (found is not null)
            {
                decryptKey.Text = found.Key;
                decryptKey.Help = T($"Found in {found.Source}.");
            }
            else decryptKey.Help = T($"No key was found for {(id.Length > 0 ? id : Path.GetFileName(iso))}. Enter it, or choose the .dkey file that belongs to this disc.");
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { if (!isAutomatic) decryptKey.Help = UserException.Describe(ex); }
    }

    /// <summary>A file or folder in the same place as another one.</summary>
    private static string NextTo(string path, string name) => Path.Combine(Path.GetDirectoryName(Path.TrimEndingDirectorySeparator(path)) ?? path, name);
}
