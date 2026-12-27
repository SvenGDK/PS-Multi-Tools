using System.Globalization;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Packages;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Sets a lower SDK version in decrypted programs. For 6.xx and 7.xx it also patches system libraries into "fakelib".</summary>
public sealed class BackportTool : FormTool
{
    private const string FakeLibraries = "fakelib";
    private const string Backup = ".bak";
    private readonly FolderField folder = new(T("Folder with decrypted programs"))
    {
        IsRequired = true, MustExist = true, DialogKey = "ps5.app", Help = T("The folder of a game or any folder with decrypted ELF, PRX and SPRX files."),
    };
    private readonly AppInfoField app = new();
    private readonly ChoiceField target = new(T("Firmware of the console"),
        [.. Ps5Sdk.All.Select(s => new Choice($"{s.Firmware}.xx", s, string.Create(CultureInfo.InvariantCulture, $"PS5 SDK {s.Ps5:X8}, PS4 SDK {s.Ps4:X8}")))], selected: 6);
    private readonly CheckField backup = new(T("Create backups (.bak)"), true);
    private readonly CheckField patch = new(T("Patch system libraries and save them fake-signed in fakelib"));

    public BackportTool()
    {
        RunLabel = T("Change SDK version");
        AddSection(null, folder, app);
        AddSection(T("Options"), target, backup, patch);
        target.Help = target.Selected?.Help;
        folder.Changed += path => _ = app.ShowFolderAsync(path);
        target.Changed += _ => ShowPatch();
        ShowPatch();
    }

    protected override string JobTitle => T("Changing the SDK version");

    public override void UseFiles(IReadOnlyList<string> files) => folder.TryDrop(Directory.Exists(files[0]) ? files[0] : Path.GetDirectoryName(files[0]) ?? "");

    protected override Task<string?> ValidateAsync()
    {
        if (!HasPatches || !patch.IsChecked) return Task.FromResult<string?>(null);
        FakeSigner.Program.Require();
        return Task.FromResult(Directory.Exists(PatchFolder) ? null : T($"The patches for {Sdk.Firmware}.xx are missing. Put the BPS files into {PatchFolder}."));
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        var files = Ps5Executables.Find(folder.Value, FakeLibraries);
        if (files.Count == 0) throw new UserException(T("There are no programs or libraries in this folder."));

        // The patches are made for unchanged libraries, so they come first.
        int patched = HasPatches && patch.IsChecked ? await PatchLibrariesAsync(files, operation.Part(0, 0.5)) : 0;
        int changed = 0, same = 0, signed = 0, failed = 0;
        var step = HasPatches && patch.IsChecked ? operation.Part(0.5, 1) : operation;
        foreach (var (index, file) in files.Index())
        {
            string name = Path.GetRelativePath(folder.Value, file);
            step.Report(index, files.Count, T($"Checking {name}"));
            try
            {
                switch (Ps5Executables.Identify(file))
                {
                    case Ps5ExecutableKind.Signed:
                        operation.Log(T($"{name} is signed and was left out."));
                        signed++;
                        break;
                    case Ps5ExecutableKind.Decrypted:
                        if (backup.IsChecked && !File.Exists(file + Backup)) CreateBackup(file);
                        var result = Ps5SdkPatch.Apply(file, Sdk, out var before);
                        operation.Log(result switch
                        {
                            Ps5SdkChange.Changed => string.Create(CultureInfo.InvariantCulture,
                                $"{name}: PS5 SDK 0x{before.Ps5:X8} to 0x{Sdk.Ps5:X8}, PS4 SDK 0x{before.Ps4:X8} to 0x{Sdk.Ps4:X8}"),
                            Ps5SdkChange.Same => T($"{name} already has this SDK version."),
                            _ => T($"{name} does not store an SDK version."),
                        });
                        if (result == Ps5SdkChange.Changed) changed++;
                        else same++;
                        break;
                }
            }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException)
            {
                operation.Log(Titled(name, UserException.Describe(ex)));
                failed++;
            }
        }
        string firmware = $"{Sdk.Firmware}.xx";
        string text = Sentences(T(changed, $"{changed} program was changed for {firmware}.", $"{changed} programs were changed for {firmware}."),
            patched > 0 ? T(patched, $"{patched} library was saved in {FakeLibraries}.", $"{patched} libraries were saved in {FakeLibraries}.") : null,
            failed > 0 ? T(failed, $"{failed} program could not be changed. See the log.", $"{failed} programs could not be changed. See the log.") : null);
        if (failed == 0 && changed + same == 0 && signed > 0) text = T("All programs are signed. Decrypt them on the console first.");
        var actions = changed > 0 ? new[] { new ResultAction(T("Fake sign programs"), () => AppHost.Navigator.OpenTool("ps5.fself", [folder.Value])) } : [];
        return new ToolResult(text) { OutputPath = folder.Value, IsWarning = failed > 0 || changed + same == 0, Actions = actions };
    }

    private Ps5Sdk Sdk => target.ValueAs<Ps5Sdk>();

    private bool HasPatches => Sdk.Firmware is 6 or 7;

    private string PatchFolder => AppPaths.Tool("PS5", "patches", $"{Sdk.Firmware}xx");

    private static void CreateBackup(string file)
    {
        using var source = File.OpenRead(file);
        using var copy = new OutputFile(file + Backup, source.Length);
        source.CopyTo(copy.Stream);
        copy.Commit();
    }

    private void ShowPatch()
    {
        patch.IsEnabled = HasPatches;
        patch.Help = HasPatches ? T($"Uses the BPS patches in Tools/PS5/patches/{Sdk.Firmware}xx. Libraries without a patch are not copied.")
            : T("There are patches for 6.xx and 7.xx only.");
    }

    /// <summary>Patches every library that has a BPS file, signs it and saves it in the folder "fakelib".</summary>
    private async Task<int> PatchLibrariesAsync(IReadOnlyList<string> files, Operation operation)
    {
        var patches = Directory.EnumerateFiles(PatchFolder, "*.bps", FileNames.TopFiles).ToDictionary(p => Path.GetFileNameWithoutExtension(p), StringComparer.OrdinalIgnoreCase);
        var libraries = files.Where(f => patches.ContainsKey(Path.GetFileNameWithoutExtension(f))).ToList();
        if (libraries.Count == 0) operation.Log(T($"The folder has none of the libraries that need a patch: {ListOf(patches.Keys.Order())}"));
        string output = Path.Combine(folder.Value, FakeLibraries);
        int count = 0;
        foreach (var (index, library) in libraries.Index())
        {
            string name = Path.GetFileName(library);
            operation.Report(index, libraries.Count, T($"Patching {name}"));
            try
            {
                var file = BpsPatch.Parse(File.ReadAllBytes(patches[Path.GetFileNameWithoutExtension(library)]));
                // After an earlier run the unchanged library is in the backup.
                byte[]? original = new[] { library, library + Backup }.Where(File.Exists).Select(File.ReadAllBytes)
                    .FirstOrDefault(d => d.Length == file.SourceSize && Checksums.Crc32(d) == file.SourceCrc);
                if (original is null) { operation.Log(T($"{name} is not the version the patch is made for (CRC-32 {file.SourceCrc:X8}). It was left out.")); continue; }
                string plain = Path.Combine(AppPaths.CacheFolder("Backport"), $"{Guid.NewGuid():N}-{name}");
                try
                {
                    File.WriteAllBytes(plain, file.Apply(original, Operation.None));
                    Folders.Create(output);
                    await FakeSigner.SignAsync(plain, Path.Combine(output, name), operation);
                }
                finally { File.Delete(plain); }
                operation.Log(T($"{FakeLibraries}/{name} was patched and signed."));
                count++;
            }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { operation.Log(Titled(name, UserException.Describe(ex))); }
        }
        return count;
    }
}
