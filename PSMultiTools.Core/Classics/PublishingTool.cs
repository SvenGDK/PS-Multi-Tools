using System.Globalization;
using System.Xml;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Classics;

/// <summary>
/// Builds a package with an own copy of the program orbis-pub-cmd. PS Multi Tools writes the project (GP4) for it. On Linux and macOS the program runs through Wine.
/// </summary>
public static class PublishingTool
{
    /// <summary>The place where earlier versions kept the program.</summary>
    public static string DefaultPath => AppPaths.Tool("PS4", "mod-pub", "orbis-pub-cmd-3.38.exe");

    /// <param name="tool">Path of the program.</param>
    /// <param name="path">The package. An existing file is replaced.</param>
    /// <param name="contentId">The same as in param.sfo.</param>
    /// <param name="files">All files with sce_sys/param.sfo.</param>
    /// <param name="compress">Allows compressed files in the package.</param>
    public static async Task WriteAsync(string tool, string path, string contentId, IReadOnlyList<PackageFile> files, bool compress, Operation operation)
    {
        path = Path.GetFullPath(path);
        // Next to the package, because the content of joined discs can be large.
        string work = Path.Combine(Path.GetDirectoryName(path)!, $".{Path.GetFileNameWithoutExtension(path)}.{Guid.NewGuid():N}"), result = Path.Combine(work, "package");
        try
        {
            Folders.Create(result);
            string project = Path.Combine(work, "project.gp4");
            var sources = SaveCreatedFiles(files, Path.Combine(work, "files"), operation.Part(0, 0.4));
            OutputFile.WriteAllText(project, CreateProject(contentId, sources, compress, DateTime.UtcNow));

            operation.Begin(T($"{Path.GetFileName(tool)} is creating the package"));
            var errors = new List<string>();
            var run = await ExternalTool.At(tool).RunAsync(
                ["img_create", "--oformat", "pkg", "--skip_digest", "--no_progress_bar", "--tmp_path", ToWindowsPath(work), ToWindowsPath(project), ToWindowsPath(result)], operation,
                new ToolRunOptions { UseWine = true, OnLine = line => { if (line.StartsWith("[Error]", StringComparison.Ordinal)) errors.Add(line["[Error]".Length..].Trim()); } }).ConfigureAwait(false);
            // The program ends "with warnings" for every package of this kind. Only errors and a missing file count.
            string? package = FolderTree.Paths(result, "*.pkg").FirstOrDefault();
            if (!run.Succeeded || errors.Count > 0 || package is null) throw new UserException(Sentences(T($"{Path.GetFileName(tool)} could not create the package."), errors.FirstOrDefault() ?? run.LastLine));
            File.Move(package, path, overwrite: true);
        }
        finally
        {
            try { Directory.Delete(work, recursive: true); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{work} could not be deleted", ex); }
        }
    }

    /// <summary>The project file with the rules of the original project generator.</summary>
    /// <param name="files">Path in the package, path on this computer, and whether the file may be compressed.</param>
    internal static string CreateProject(string contentId, IEnumerable<(string Path, string Source, bool CanBeCompressed)> files, bool compress, DateTime time)
    {
        // The module "about" and the keystone are added by the program itself.
        var list = files.Where(f => !f.Path.StartsWith("sce_sys/about/", StringComparison.Ordinal) && f.Path != "sce_sys/keystone")
            .OrderBy(f => f.Path.StartsWith("sce_sys/", StringComparison.Ordinal) ? 0 : f.Path.StartsWith("sce_module/", StringComparison.Ordinal) ? 1 : f.Path == "eboot.bin" ? 2 : 3).ToList();
        var text = new StringWriter(CultureInfo.InvariantCulture);
        text.Write("<?xml version=\"1.0\" encoding=\"utf-8\" standalone=\"yes\"?>\n");
        using (var xml = XmlWriter.Create(text, new XmlWriterSettings { OmitXmlDeclaration = true, Indent = true, NewLineChars = "\n" }))
        {
            Open("psproject", ("fmt", "gp4"), ("version", "1000"));
            Open("volume");
            xml.WriteElementString("volume_type", "pkg_ps4_app");
            xml.WriteElementString("volume_id", "PS4VOLUME");
            xml.WriteElementString("volume_ts", time.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture));
            Open("package", ("content_id", contentId), ("passcode", Ps4PackageWriter.Passcode), ("storage_type", "digital50"), ("app_type", "full"));
            xml.WriteEndElement();
            Open("chunk_info", ("chunk_count", "1"), ("scenario_count", "1"));
            Open("chunks");
            Open("chunk", ("id", "0"), ("label", "Chunk #0"));
            xml.WriteEndElement();
            xml.WriteEndElement();
            Open("scenarios", ("default_id", "0"));
            Open("scenario", ("id", "0"), ("type", "sp"), ("initial_chunk_count", "1"), ("label", "Scenario #0"));
            xml.WriteString("0");
            xml.WriteEndElement();
            xml.WriteEndElement();
            xml.WriteEndElement();
            xml.WriteEndElement();
            Open("files");
            foreach (var (path, source, canBeCompressed) in list)
            {
                Open("file", ("targ_path", path), ("orig_path", ToWindowsPath(source)));
                if (canBeCompressed) xml.WriteAttributeString("pfs_compression", compress ? "enable" : "disable");
                xml.WriteEndElement();
            }
            xml.WriteEndElement();
            Open("rootdir");
            WriteFolders(xml, [.. list.Select(f => f.Path)], "");
            xml.WriteEndElement();
            xml.WriteEndElement();

            void Open(string name, params ReadOnlySpan<(string Name, string Value)> attributes)
            {
                xml.WriteStartElement(name);
                foreach (var (key, value) in attributes) xml.WriteAttributeString(key, value);
            }
        }
        return text.ToString();
    }

    private static void WriteFolders(XmlWriter xml, IReadOnlyList<string> paths, string prefix)
    {
        foreach (string name in paths.Where(p => p.StartsWith(prefix, StringComparison.Ordinal)).Select(p => p[prefix.Length..].Split('/')).Where(p => p.Length > 1).Select(p => p[0]).Distinct())
        {
            xml.WriteStartElement("dir");
            xml.WriteAttributeString("targ_name", name);
            WriteFolders(xml, paths, prefix + name + "/");
            xml.WriteEndElement();
        }
    }

    /// <summary>The program needs real files, so everything that is created in memory or joined is saved first.</summary>
    private static List<(string, string, bool)> SaveCreatedFiles(IReadOnlyList<PackageFile> files, string folder, Operation operation)
    {
        long total = Math.Max(1, files.Where(f => f.SourceFile is null).Sum(f => f.Size)), done = 0;
        var result = new List<(string, string, bool)>();
        foreach (var file in files)
        {
            operation.ThrowIfCancelled();
            string source = file.SourceFile ?? FileNames.CombineInside(folder, file.Path);
            if (file.SourceFile is null)
            {
                using var output = new OutputFile(source, file.Size);
                using var content = file.Open();
                content.CopyBytesTo(output.Stream, file.Size, operation, done, total, T($"Writing {Path.GetFileName(file.Path)}"));
                output.Commit();
                done += file.Size;
            }
            result.Add((file.Path, source, file.CanBeCompressed()));
        }
        return result;
    }

    /// <summary>Wine shows the file system of the computer as drive Z.</summary>
    private static string ToWindowsPath(string path) => OperatingSystem.IsWindows() ? Path.GetFullPath(path) : "Z:" + Path.GetFullPath(path).Replace('/', '\\');
}
