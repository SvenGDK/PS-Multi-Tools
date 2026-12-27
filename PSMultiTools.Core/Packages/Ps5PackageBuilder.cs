using System.Text;
using LibProsperoPkg;
using LibProsperoPkg.License;
using LibProsperoPkg.PKG;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;

namespace PSMultiTools.Core.Packages;

/// <summary>Result of a build.</summary>
/// <param name="Notes">Things the user should know, for example pictures with a wrong size.</param>
public sealed record Ps5BuildResult(string Path, long Size, IReadOnlyList<string> Notes);

/// <summary>
/// Builds packages from a project with LibProsperoPkg, without the publishing tools. They are always fake-signed: all programs get their
/// signature on the way into the package, and the image has the form that kstuff needs. The files of the project are only read.
/// </summary>
public static class Ps5PackageBuilder
{
    private const string SystemFolder = "sce_sys/";
    private const string ParamName = "sce_sys/param.json";
    private const string KeystoneName = "sce_sys/keystone";
    private const int IconSize = 512;
    private const int BackgroundWidth = 3840;
    private const int BackgroundHeight = 2160;

    /// <param name="compress">Packs the files. Takes longer and gives a smaller package.</param>
    public static Ps5BuildResult Build(Ps5Project project, string target, bool compress, Operation operation)
    {
        target = Path.GetFullPath(target);
        operation.Begin(T("Reading the project"));
        var files = AddSystemFiles(project, project.ReadContent());
        CheckParam(files);
        var notes = CheckPictures(files);
        if (project.Entries.Any(e => e.Chunk > 0)) notes.Add(T("All files are in one chunk. Only the publishing tools can build packages with several chunks."));
        if (!compress) DiskSpace.Require(Path.GetDirectoryName(target)!, files.Files.Sum(f => f.Size));

        try
        {
            var options = new ProsperoBuildOptions
            {
                Mode = project.IsAddOn ? ProsperoPackageMode.AdditionalContentData : ProsperoPackageMode.Application, Files = files, OutputPath = target, Compress = compress,
                Passcode = project.Passcode, GenerateParamJsonIfMissing = false,
                EntitlementKey = project.IsAddOn ? ProsperoEntitlementKey.ParseHex(project.EntitlementKey) : null,
            };
            operation.Report(0, 1, T("Building the package"));
            var result = ProsperoPackageBuilder.Build(options, line => operation.Log(FromLibrary(line)), new Progress(operation), operation.Token);
            notes.AddRange(result.Warnings.Select(FromLibrary));
        }
        catch (Exception ex) when (ex is ArgumentException or InvalidDataException or InvalidOperationException) { throw new UserException(FromLibrary(ex.Message), ex); }
        return new Ps5BuildResult(target, ByteSize.OfFile(target), notes);
    }

    /// <summary>Checks the values that a package repeats, so that the user knows which one has to be changed.</summary>
    private static void CheckParam(ProsperoSourceTree files)
    {
        var source = files.Find(ParamName) ?? throw new UserException(T($"The project has no {ParamName}. Every package needs one."));
        var param = Ps5ParamInfo.Parse(Encoding.UTF8.GetString(source.Read()));
        if (Ps5Shortcut.CheckContentId(param.ContentId) is not null)
            throw Wrong(T("The content ID in param.json cannot be used."), param.ContentId, "IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX");
        if (Ps5Shortcut.CheckVersion(param.ContentVersion) is not null)
            throw Wrong(T("The content version in param.json cannot be used."), param.ContentVersion, "01.000.000");

        static UserException Wrong(string problem, string value, string example)
            => new(Sentences(problem, value.Length == 0 ? T("It is empty.") : T($"It is {value}."), T($"It has to look like {example}.")));
    }

    /// <summary>
    /// Games from a console have some pictures only as DDS, and a keystone that their saved games belong to. Projects leave these files out, because the
    /// publishing tools refuse them.
    /// </summary>
    private static ProsperoSourceTree AddSystemFiles(Ps5Project project, ProsperoSourceTree files)
    {
        var folders = project.Entries.Where(e => e.IsFolder && e.Target is "" or "sce_sys").Select(e => e.Target.Length == 0 ? Path.Combine(e.Source, "sce_sys") : e.Source);
        foreach (string path in folders.Where(Directory.Exists).SelectMany(f => Directory.EnumerateFiles(f, "*", FileNames.TopFiles)))
        {
            string name = SystemFolder + Path.GetFileName(path).ToLowerInvariant();
            bool isMissing = name.EndsWith(".dds", StringComparison.Ordinal) ? files.Find(Path.ChangeExtension(name, ".png")) is null : !project.IsAddOn && name == KeystoneName;
            if (isMissing && files.Find(name) is null) files = files.With(new ProsperoSourceFile(name, path));
        }
        return files;
    }

    /// <summary>The console shows pictures with another size at the wrong place or not at all.</summary>
    private static List<string> CheckPictures(ProsperoSourceTree files)
    {
        var notes = new List<string>();
        foreach (var file in files.Files.Where(f => f.Path.StartsWith(SystemFolder, StringComparison.OrdinalIgnoreCase) && f.Path.EndsWith(".png", StringComparison.OrdinalIgnoreCase)))
        {
            string name = file.Path[SystemFolder.Length..].ToLowerInvariant();
            bool isIcon = name.StartsWith("icon0", StringComparison.Ordinal);
            if (!isIcon && !(name.StartsWith("pic", StringComparison.Ordinal) && name.Length > 3 && name[3] is '0' or '1' or '2')) continue;
            int width, height;
            try { (width, height) = Pictures.SizeOf(file.Read()); }
            catch (UserException ex) { throw new UserException(T($"{file.Path} is not a picture that can be read. {ex.Message}"), ex); }
            var (rightWidth, rightHeight) = isIcon ? (IconSize, IconSize) : (BackgroundWidth, BackgroundHeight);
            if ((width, height) != (rightWidth, rightHeight)) notes.Add(T($"{name} has {width} x {height} pixels. The console expects {rightWidth} x {rightHeight}."));
        }
        return notes;
    }

    /// <summary>Shows the progress of the library.</summary>
    private sealed class Progress(Operation operation) : IProgress<double>
    {
        private const int Steps = 1000;

        public void Report(double value) => operation.Report((long)(value * Steps), Steps, value < 1 ? T("Packing the files") : T("Checking the package"));
    }
}
