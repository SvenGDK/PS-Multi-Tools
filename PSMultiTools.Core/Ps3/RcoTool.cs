using System.Reflection;
using System.Xml;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Ps3;

/// <summary>What is changed while a resource file is dumped.</summary>
/// <param name="ConvertSounds">Sounds become WAV files instead of VAG.</param>
/// <param name="DecodeScripts">Scripts (VSMX) become text files.</param>
/// <param name="SeparateTexts">Every text gets a file of its own instead of one XML file per language.</param>
public sealed record RcoDumpOptions(bool ConvertSounds = false, bool DecodeScripts = false, bool SeparateTexts = false);

/// <summary>Result of a dump: the structure, the folder with the resources and the number of resources that could not be saved.</summary>
public sealed record RcoDump(string Structure, string ResourceFolder, int Files, int Warnings);

/// <summary>
/// Resource files (RCO) of PS3 and PSP: menus, pictures, sounds and texts of the system. The external program rcomage reads and writes them.
/// </summary>
public static class RcoTool
{
    /// <summary>Names of the parts of a resource file. rcomage does not start without them, so they are part of this program.</summary>
    private static readonly string[] Definitions = ["tagmap.ini", "miscmap.ini", "objattribdef-ps3.ini", "objattribdef-psp.ini", "animattribdef-ps3.ini", "animattribdef-psp.ini"];

    /// <summary>Writes the structure as "name.xml" and all resources into a folder next to it.</summary>
    /// <param name="rco">The resource file.</param>
    /// <param name="structure">The new XML file. The resources go into a folder with its name.</param>
    /// <param name="options">Conversions.</param>
    /// <param name="operation">Log and cancellation.</param>
    public static async Task<RcoDump> DumpAsync(string rco, string structure, RcoDumpOptions options, Operation operation)
    {
        CheckSource(rco);
        string folder = Path.GetDirectoryName(Path.GetFullPath(structure))!, name = Path.GetFileNameWithoutExtension(structure);
        string resources = Path.Combine(folder, name);
        // rcomage does not replace files, so everything goes into a new folder first.
        string temporary = Path.Combine(folder, $".rco-{Guid.NewGuid():N}");
        Folders.Create(Path.Combine(temporary, name));
        try
        {
            var more = new List<string>();
            if (options.ConvertSounds) more.Add("--conv-vag");
            if (options.DecodeScripts) more.Add("--decode-vsmx");
            if (options.SeparateTexts) more.Add("--output-txt");
            // Relative names, because they end up in the XML file.
            var run = await RunAsync(["dump", rco, name + ".xml", "--resdir", name, "--no-decomp-warn", .. more], temporary, operation).ConfigureAwait(false);
            string file = Path.Combine(temporary, name + ".xml");
            if (!run.Succeeded || !File.Exists(file)) throw new UserException(T($"The resource file could not be read. {ErrorOf(run)}"));
            int warnings = run.Output.Split('\n').Concat(run.Errors.Split('\n')).Count(l => l.StartsWith("Warning: Unable", StringComparison.Ordinal));
            if (Directory.Exists(resources)) Directory.Delete(resources, recursive: true);
            Directory.Move(Path.Combine(temporary, name), resources);
            File.Move(file, structure, overwrite: true);
            return new RcoDump(structure, resources, Directory.EnumerateFiles(resources, "*", SearchOption.AllDirectories).Count(), warnings);
        }
        finally { Directory.Delete(temporary, recursive: true); }
    }

    /// <summary>Builds a resource file from a structure file and the resources it names.</summary>
    /// <param name="structure">XML file of <see cref="DumpAsync"/>.</param>
    /// <param name="rco">The new resource file.</param>
    /// <param name="compress">Compresses header and texts, as in the files of the PS3 firmware.</param>
    /// <param name="operation">Log and cancellation.</param>
    public static async Task CompileAsync(string structure, string rco, bool compress, Operation operation)
    {
        CheckResources(structure);
        string folder = Path.GetDirectoryName(Path.GetFullPath(rco))!, temporary = Path.Combine(folder, $".rco-{Guid.NewGuid():N}.part");
        Folders.Create(folder);
        try
        {
            var run = await RunAsync(["compile", Path.GetFileName(structure), temporary, .. compress ? (string[])["--pack-hdr", "zlib"] : []],
                Path.GetDirectoryName(Path.GetFullPath(structure))!, operation).ConfigureAwait(false);
            if (!run.Succeeded || new FileInfo(temporary) is not { Exists: true, Size: > 0 }) throw new UserException(T($"The resource file could not be built. {ErrorOf(run)}"));
            File.Move(temporary, rco, overwrite: true);
        }
        finally { File.Delete(temporary); }
    }

    private static void CheckSource(string rco)
    {
        using var file = File.OpenRead(rco);
        var head = file.ReadUpTo(0, 4).Bytes;
        if (head.Length < 4) throw new UserException(T($"{Path.GetFileName(rco)} is empty."));
        if (head.U32Be(0) == 0x52434F46) throw new UserException(T($"{Path.GetFileName(rco)} is a PS Vita, PS4 or PS5 resource file. Open it with the tool \"Resource files (RCO)\"."));
        // "PRF" on the PSP, the same letters backwards on the PS3.
        if (head.U32Be(0) is not (0x00505246 or 0x46525000)) throw new UserException(T($"{Path.GetFileName(rco)} is not a PS3 or PSP resource file."));
    }

    /// <summary>rcomage crashes or writes a broken file when a resource is missing, so all of them are checked first.</summary>
    private static void CheckResources(string structure)
    {
        string folder = Path.GetDirectoryName(Path.GetFullPath(structure))!;
        bool isStructure = false;
        try
        {
            using var reader = XmlReader.Create(structure, new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, CheckCharacters = false });
            while (reader.Read())
            {
                if (reader.NodeType != XmlNodeType.Element) continue;
                isStructure |= reader.Name == "RcoFile";
                if (reader.GetAttribute("src") is { Length: > 0 } source && !File.Exists(Path.Combine(folder, source)))
                    throw new UserException(T($"The resource {source} is missing. It has to be in the folder of {Path.GetFileName(structure)}."));
            }
        }
        catch (XmlException ex) { throw new UserException(Sentences(T($"{Path.GetFileName(structure)} is not a valid XML file."), UserException.PlaceOf(ex)), ex); }
        if (!isStructure) throw new UserException(T($"{Path.GetFileName(structure)} is not the structure of a resource file. Choose the XML file that was written while dumping."));
    }

    private static string ErrorOf(ToolRun run)
        => run.Output.Split('\n').Concat(run.Errors.Split('\n')).FirstOrDefault(l => l.StartsWith("Error:", StringComparison.Ordinal)) is { } line
            ? line["Error:".Length..].Trim() : run.LastLine;

    private static async Task<ToolRun> RunAsync(IReadOnlyList<string> arguments, string workingFolder, Operation operation)
    {
        var tool = ExternalTool.Bundled("rcomage");
        tool.Require();
        string folder = AppPaths.CacheFolder("rcomage");
        foreach (string name in Definitions) await WriteDefinitionAsync(Path.Combine(folder, name), name).ConfigureAwait(false);
        if (OperatingSystem.IsWindows())
        {
            // The program for Windows looks for the definitions only in its own folder.
            string copy = Path.Combine(folder, "rcomage.exe");
            if (new FileInfo(copy) is not { Exists: true } present || present.Size != ByteSize.OfFile(tool.Path)) File.Copy(tool.Path, copy, overwrite: true);
            tool = ExternalTool.At(copy);
        }
        var options = new ToolRunOptions { WorkingDirectory = workingFolder, Environment = new Dictionary<string, string> { ["RCOMAGE_DATADIR"] = folder } };
        return await tool.RunAsync(arguments, operation, options).ConfigureAwait(false);
    }

    private static async Task WriteDefinitionAsync(string path, string name)
    {
        await using var source = Assembly.GetExecutingAssembly().GetManifestResourceStream($"PSMultiTools.Core.Data.rcomage.{name}")
            ?? throw new InvalidOperationException($"{name} is not part of the program.");
        if (new FileInfo(path) is { Exists: true } present && present.Size == source.Length) return;
        using var output = new OutputFile(path);
        await source.CopyToAsync(output.Stream).ConfigureAwait(false);
        output.Commit();
    }
}
