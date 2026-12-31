using System.Globalization;
using System.IO.Enumeration;
using System.Text;
using System.Xml;
using System.Xml.Linq;
using LibProsperoPkg.GP5;
using LibProsperoPkg.License;
using LibProsperoPkg.PKG;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>A file or folder in a package project.</summary>
/// <param name="Target">Path in the package with "/", "" for the root.</param>
/// <param name="Source">Full path on this computer.</param>
/// <param name="Chunk">Number of the chunk for playing before the download is finished.</param>
/// <param name="Filter">What is left out or taken from a folder, for example "without *.bak".</param>
public sealed record Ps5ProjectEntry(string Target, string Source, bool IsFolder, int Chunk, string Filter)
{
    internal XElement Element { get; init; } = null!;
}

/// <summary>One file of the finished package.</summary>
public sealed record Ps5ProjectFile(string Target, string Source, long Size);

/// <summary>
/// Project of a PS5 package (*.gp5). The XML is changed in place, so settings of the publishing tools that are not shown here stay in the file.
/// </summary>
public sealed class Ps5Project
{
    public const string DefaultPasscode = "00000000000000000000000000000000";
    public const string DefaultEntitlementKey = "00000000000000000000000000000000";

    /// <summary>Files that a package creator makes itself or that are only backups. They would be refused or are of no use in a package.</summary>
    private const string GeneratedFiles = "keystone;license.dat;license.info;*.dds;param.sfo;disc_info.dat;pfs-version.dat;ext_info.dat;"
        + "playgo-chunk.dat;playgo-ficm.dat;playgo-hash-table.dat;imagedigs.dat;" + BackupFiles;
    private const string DecryptedFolder = "decrypted";
    private const string BackupFiles = "*.esbak;*.psbak;*.prx.bak;*.sprx.bak;*.elf.bak;*.self.bak;eboot.bin.bak;*.gp5";
    private readonly XDocument document;

    private Ps5Project(XDocument document, string? path) => (this.document, Path) = (document, path);

    /// <summary>File of the project, null when it was never saved.</summary>
    public string? Path { get; private set; }

    /// <summary>The 32 characters that encrypt the network files and the license of the package. The publishing tools encrypt all files with them.</summary>
    public string Passcode
    {
        get => (string?)Volume.Element("package")?.Attribute("passcode") ?? DefaultPasscode;
        set
        {
            if (CheckPasscode(value) is { } problem) throw new UserException(problem);
            GetOrAdd(Volume, "package").SetAttributeValue("passcode", value);
        }
    }

    /// <summary>Additional content without a program of its own.</summary>
    public bool IsAddOn
    {
        get => ((string?)Volume.Element("volume_type"))?.Trim() == "prospero_ac";
        set
        {
            GetOrAdd(Volume, "volume_type").Value = value ? "prospero_ac" : "prospero_app";
            // The publishing tools refuse add-ons without a key and games with one. Add-ons have no chunks.
            GetOrAdd(Volume, "package").SetAttributeValue("entitlement_key", value ? EntitlementKey : null);
            if (value) Volume.Element("chunk_info")?.Remove();
            else if (Volume.Element("chunk_info") is null) Volume.Add(CreateChunkInfo());
        }
    }

    /// <summary>The 16 bytes of an add-on that the game can ask for, as 32 hexadecimal digits. Most games do not need them, then they are zeros.</summary>
    public string EntitlementKey
    {
        get => (string?)Volume.Element("package")?.Attribute("entitlement_key") is { Length: > 0 } key ? key : DefaultEntitlementKey;
        set
        {
            if (CheckEntitlementKey(value) is { } problem) throw new UserException(problem);
            GetOrAdd(Volume, "package").SetAttributeValue("entitlement_key", value.ToLowerInvariant());
        }
    }

    /// <summary>Encrypted programs of a dump that <see cref="FromFolder"/> replaced by their readable copies, as paths in the package.</summary>
    public IReadOnlyList<string> ReplacedPrograms { get; private set; } = [];

    /// <summary>All files and folders, with the ones inside of virtual folders. Folders that only hold other entries are left out.</summary>
    public IReadOnlyList<Ps5ProjectEntry> Entries => [.. ReadEntries().Where(e => !(e.Element.HasElements && IsHolder(e.Element)))];

    /// <summary>True when the project leaves out files of all folders.</summary>
    public bool HasGlobalFilter => document.Root!.Element("global_exclude") is { } filter && (filter.HasElements || filter.Value.Trim().Length > 0);

    private XElement Volume => GetOrAdd(document.Root!, "volume");

    /// <summary>Applications have a "rootdir", add-ons of older tools have "files".</summary>
    private XElement Content => document.Root!.Element("rootdir") ?? document.Root!.Element("files") ?? GetOrAdd(document.Root!, "rootdir");

    /// <summary>Null when a passcode can be used, else the reason.</summary>
    public static string? CheckPasscode(string passcode)
        => passcode.Length != 32 ? T($"The passcode needs 32 characters. It has {passcode.Length}.") : passcode.All(c => char.IsAsciiLetterOrDigit(c) || c is '-' or '_') ? null
            : T("The passcode can only contain digits, letters without accents, - and _.");

    /// <summary>Null when the key of an add-on can be used, else the reason.</summary>
    public static string? CheckEntitlementKey(string key)
    {
        try { ProsperoEntitlementKey.ParseHex(key); return null; }
        catch (Exception ex) when (ex is ArgumentException or FormatException) { return T("The key of an add-on needs 32 hexadecimal digits (0 to 9 and a to f)."); }
    }

    public static Ps5Project Create(string passcode = DefaultPasscode)
    {
        var project = new Ps5Project(new XDocument(new XDeclaration("1.0", "utf-8", null),
            new XElement("psproject", new XAttribute("fmt", "gp5"), new XAttribute("version", "1000"),
            new XElement("volume",
                new XElement("volume_type", "prospero_app"),
                new XElement("package"),
                CreateChunkInfo()),
            new XElement("global_exclude"),
            new XElement("rootdir", new XAttribute("virtual", "true")))), null);
        project.Passcode = passcode;
        return project;
    }

    /// <summary>
    /// A project with everything from the folder of an app or game. Files that the package creator makes itself are left out. Dumps have readable copies
    /// of their programs in the folder "decrypted". They only take the place of encrypted programs.
    /// </summary>
    public static Ps5Project FromFolder(string folder, string passcode = DefaultPasscode)
    {
        folder = System.IO.Path.GetFullPath(folder);
        if (!File.Exists(System.IO.Path.Combine(folder, "sce_sys", "param.json")))
            throw new UserException(T($"There is no sce_sys/param.json in {folder}. Choose the folder of an app or game."));
        var project = Create(passcode);
        string? copies = null;
        foreach (string path in Directory.EnumerateFileSystemEntries(folder, "*", FileNames.TopFiles).OrderBy(p => p, StringComparer.Ordinal))
        {
            string name = System.IO.Path.GetFileName(path);
            bool isFolder = Directory.Exists(path);
            if (!isFolder && BackupFiles.Split(';').Any(p => FileSystemName.MatchesSimpleExpression(p, name))) continue;
            if (isFolder && IsFromExtraction(path, name)) continue;
            if (isFolder && name.Equals(DecryptedFolder, StringComparison.OrdinalIgnoreCase) && FolderTree.Paths(path).All(Ps5Executables.CanStart)) { copies = path; continue; }
            var element = project.Add(path, name, 0).Element;
            if (!isFolder) continue;
            bool isSystem = name.Equals("sce_sys", StringComparison.OrdinalIgnoreCase);
            element.SetAttributeValue("file_exclude", isSystem ? GeneratedFiles : BackupFiles);
            if (isSystem) element.SetAttributeValue("dir_exclude", "about");
        }
        if (copies is null) return project;
        var replaced = new List<string>();
        foreach (string copy in FolderTree.Paths(copies).Order(StringComparer.Ordinal))
        {
            string target = System.IO.Path.GetRelativePath(copies, copy), original = System.IO.Path.Combine(folder, target);
            if (!File.Exists(original) || Ps5Executables.CanStart(original) || target.StartsWith("sce_sys", StringComparison.OrdinalIgnoreCase)) continue;
            replaced.Add(project.Add(copy, target, 0).Target);
        }
        project.ReplacedPrograms = replaced;
        return project;
    }

    /// <summary>Extracted packages have two folders that do not belong to the app: tables for the installer and entries that only a console can read.</summary>
    private static bool IsFromExtraction(string folder, string name) => name.Equals("sce_suppl", StringComparison.OrdinalIgnoreCase)
        || (name.Equals(Ps5Extractor.EncryptedFolder, StringComparison.OrdinalIgnoreCase)
            && FolderTree.Paths(folder).All(f => f.Contains(".pkg_", StringComparison.OrdinalIgnoreCase)));

    public static Ps5Project Load(string path) => Parse(File.ReadAllBytes(path), path);

    /// <param name="path">Place of the project file for relative sources, null for a new project.</param>
    public static Ps5Project Parse(byte[] data, string? path)
    {
        string name = path is null ? "project.gp5" : System.IO.Path.GetFileName(path);
        XDocument document;
        try
        {
            using var reader = XmlReader.Create(new MemoryStream(data), new XmlReaderSettings { DtdProcessing = DtdProcessing.Ignore, XmlResolver = null });
            document = XDocument.Load(reader);
        }
        catch (XmlException ex) { throw new UserException(Sentences(T($"{name} is damaged."), UserException.PlaceOf(ex)), ex); }
        if (document.Root?.Name.LocalName != "psproject") throw new UserException(T($"{name} is not a package project."));
        if ((string?)document.Root.Attribute("fmt") is { } format && format != "gp5") throw new UserException(T($"{name} is a project for another console ({format})."));
        return new Ps5Project(document, path is null ? null : System.IO.Path.GetFullPath(path));
    }

    /// <summary>Writes the project. Without a path it goes to the file it was loaded from.</summary>
    public void Save(string? path = null)
    {
        path = System.IO.Path.GetFullPath(path ?? Path ?? throw new InvalidOperationException("The project has no file."));
        // Relative sources depend on the place of the project file.
        if (Path is not null && System.IO.Path.GetDirectoryName(path) != System.IO.Path.GetDirectoryName(Path)) UseFullPaths(source => source);
        using var output = new OutputFile(path);
        output.Stream.Write(ToBytes());
        output.Commit();
        Path = path;
    }

    /// <summary>The project for the publishing tools, with every source path changed by a function (Windows paths for Wine).</summary>
    public byte[] ToBytes(Func<string, string> changeSource)
    {
        var copy = new Ps5Project(new XDocument(document), Path);
        copy.UseFullPaths(changeSource);
        return copy.ToBytes();
    }

    /// <summary>Adds a file or folder. An entry with the same place in the package is replaced.</summary>
    /// <param name="target">Path in the package, for example "sce_sys/param.json".</param>
    public Ps5ProjectEntry Add(string source, string target, int chunk)
    {
        source = System.IO.Path.GetFullPath(source);
        bool isFolder = Directory.Exists(source);
        if (!isFolder && !File.Exists(source)) throw new UserException(T($"{source} does not exist."));
        string[] parts = Split(target);
        if (parts.Length == 0 && !isFolder) throw new UserException(T("Enter the name of the file in the package."));
        if (chunk < 0) throw new UserException(T("The number of the chunk cannot be negative."));
        EnsureChunk(chunk);

        var parent = Content;
        if (parts.Length == 0)
        {
            // The content of the folder becomes the root of the package.
            ChangeFolder(parent, () =>
            {
                parent.SetAttributeValue("virtual", null);
                parent.SetAttributeValue("src_path", source);
                parent.SetAttributeValue("chunk", chunk > 0 ? chunk : null);
            });
            return ReadEntries().First(e => e.Element == parent);
        }
        foreach (string part in parts[..^1])
        {
            var next = Find(parent, part);
            if (next?.Name.LocalName == "file") throw new UserException(T($"{part} is already a file in the project."));
            if (next is null)
            {
                parent.Add(next = CreateHolder(parent, part));
                // Projects of version 16 have the folders of a file in its name: "data\level.txt".
                foreach (var inside in parent.Elements().Where(e => NameOf(e).StartsWith(part + "/", StringComparison.OrdinalIgnoreCase)).ToList())
                {
                    inside.Remove();
                    inside.SetAttributeValue("dst_path", NameOf(inside)[(part.Length + 1)..]);
                    next.Add(inside);
                }
            }
            parent = next;
        }
        var element = new XElement(isFolder ? "dir" : "file", new XAttribute("dst_path", parts[^1]), new XAttribute("src_path", source));
        if (chunk > 0) element.SetAttributeValue("chunk", chunk);
        if (Find(parent, parts[^1]) is { } existing && existing.Name == element.Name)
        {
            // Entries inside of a folder stay.
            ChangeFolder(existing, () => existing.ReplaceAttributes(element.Attributes()));
            element = existing;
        }
        else
        {
            Find(parent, parts[^1])?.Remove();
            parent.Add(element);
        }
        return ReadEntries().First(e => e.Element == element);
    }

    /// <summary>Takes an entry out of the project. The file itself stays.</summary>
    public void Remove(Ps5ProjectEntry entry)
    {
        var element = entry.Element;
        if (element == Content || element.HasElements)
        {
            // Other entries can be inside of this folder.
            ChangeFolder(element, () =>
            {
                foreach (string name in (string[])["src_path", "file_include", "file_exclude", "dir_include", "dir_exclude"]) element.SetAttributeValue(name, null);
                if (element == Content) element.SetAttributeValue("chunk", null);
                element.SetAttributeValue("virtual", "true");
            });
            return;
        }
        for (var parent = element.Parent; ; parent = parent.Parent)
        {
            element.Remove();
            if (parent is null || parent == Content || parent.HasElements || (parent.Attribute("src_path") is not null && !IsHolder(parent))) return;
            element = parent;
        }
    }

    /// <summary>All files that belong into the package, in the order of their path. The rules are the ones of the publishing tools.</summary>
    /// <param name="folders">All folders of the package, also the ones without files.</param>
    public IReadOnlyList<Ps5ProjectFile> ListFiles(out IReadOnlyList<string> folders)
    {
        var content = ReadContent();
        folders = content.Folders;
        return [.. content.Files.Select(f => new Ps5ProjectFile(f.Path, f.File!, f.Size))];
    }

    /// <summary>The files and folders for the builder of LibProsperoPkg.</summary>
    internal ProsperoSourceTree ReadContent()
    {
        try { return Gp5Project.ReadFrom(new MemoryStream(ToBytes(source => source))).ListFiles(); }
        catch (Exception ex) when (ex is FileNotFoundException or DirectoryNotFoundException or InvalidDataException) { throw new UserException(FromLibrary(ex.Message), ex); }
    }

    /// <summary>Numbers and names of the chunks.</summary>
    public IReadOnlyList<(int Id, string Label)> Chunks
        => [.. Volume.Element("chunk_info")?.Element("chunks")?.Elements("chunk").Select(c => (Number(c, "id"), (string?)c.Attribute("label") ?? "")) ?? []];

    /// <summary>All files in one chunk, and one scenario.</summary>
    private static XElement CreateChunkInfo() => new("chunk_info", new XAttribute("chunk_count", 1), new XAttribute("scenario_count", 1),
        new XElement("chunks", new XElement("chunk", new XAttribute("id", 0), new XAttribute("label", "Chunk #0"))),
        new XElement("scenarios", new XAttribute("default_id", 0),
            new XElement("scenario", new XAttribute("id", 0), new XAttribute("initial_chunk_count", 1), new XAttribute("label", "Scenario #0"), new XAttribute("type", "playmode"), "0")));

    private static string[] Split(string target)
    {
        string[] parts = [.. target.Replace('\\', '/').Split('/').Select(p => p.Trim()).Where(p => p.Length > 0)];
        foreach (string part in parts)
            if (part is "." or ".." || part.IndexOfAny([':', '*', '?', '"', '<', '>', '|']) >= 0 || part.Any(char.IsControl))
                throw new UserException(T($"\"{part}\" cannot be used as a name in a package."));
        return parts;
    }

    private static XElement? Find(XElement parent, string name)
        => parent.Elements().FirstOrDefault(e => string.Equals(NameOf(e), name, StringComparison.OrdinalIgnoreCase));

    private static string NameOf(XElement element) => ((string?)element.Attribute("dst_path") ?? "").Replace('\\', '/').Trim('/');

    /// <summary>
    /// A folder that only holds other entries. In a package such an entry takes the place of everything with its name in the folder around it. So this one
    /// takes its files from there, with the same settings. Otherwise they would be missing in the package.
    /// </summary>
    private XElement CreateHolder(XElement parent, string name)
    {
        if (FindOnDisk(parent, name) is not { } found) return new XElement("dir", new XAttribute("dst_path", name), new XAttribute("virtual", "true"));
        // A path that is relative to the project stays relative.
        string around = (string)parent.Attribute("src_path")!;
        return new XElement("dir", new XAttribute("dst_path", found), new XAttribute("src_path", around.TrimEnd('\\', '/') + (around.Contains('\\') ? '\\' : '/') + found),
            parent.Attributes().Where(a => a.Name.LocalName is not ("dst_path" or "src_path" or "virtual")));
    }

    /// <summary>The real name of a folder that <paramref name="parent"/> takes from the disk. Null when it has no such folder, or leaves it out.</summary>
    private string? FindOnDisk(XElement parent, string name)
    {
        if ((string?)parent.Attribute("src_path") is not { Length: > 0 } source || (bool.TryParse((string?)parent.Attribute("recurse"), out bool isDeep) && !isDeep)) return null;
        var left = Patterns(parent, "dir_exclude").Concat((document.Root!.Element("global_exclude")?.Elements("dir_exclude") ?? []).SelectMany(e => Patterns(e, "value")));
        if (left.Any(p => FileSystemName.MatchesSimpleExpression(p, name) || (!name.Contains('.') && FileSystemName.MatchesSimpleExpression(p, name + ".")))) return null;
        var folder = new DirectoryInfo(Resolve(source));
        return folder.Exists ? folder.EnumerateDirectories().FirstOrDefault(d => d.Name.Equals(name, StringComparison.OrdinalIgnoreCase) && !FolderTree.LeadsBack(d))?.Name : null;
    }

    /// <summary>True for a folder that <see cref="CreateHolder"/> has made. Folders in projects of the publishing tools can look the same.</summary>
    private bool IsHolder(XElement folder)
    {
        return folder.Name == "dir" && folder.Parent is { } parent && Settings(folder).ToHashSet().SetEquals(Settings(CreateHolder(parent, NameOf(folder))));

        IEnumerable<(string, string)> Settings(XElement element)
            => element.Attributes().Where(a => a.Name != "dst_path").Select(a => (a.Name.LocalName, a.Name == "src_path" ? Resolve(a.Value) : a.Value));
    }

    /// <summary>Changes a folder. The folders in it that only hold other entries follow, because their files come from the same place.</summary>
    private void ChangeFolder(XElement folder, Action change)
    {
        var holders = folder.Elements().Where(IsHolder).ToList();
        change();
        foreach (var holder in holders) ChangeFolder(holder, () => holder.ReplaceAttributes(CreateHolder(folder, NameOf(holder)).Attributes()));
    }

    private static XElement GetOrAdd(XElement parent, string name)
    {
        if (parent.Element(name) is { } element) return element;
        element = new XElement(name);
        parent.Add(element);
        return element;
    }

    private static int Number(XElement element, string name)
        => int.TryParse((string?)element.Attribute(name), NumberStyles.None, CultureInfo.InvariantCulture, out int number) ? number : 0;

    private static string[] Patterns(XElement element, string name)
        => ((string?)element.Attribute(name) ?? "").Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

    /// <summary>The chunk needs a line in the project and has to belong to the scenario, else the publishing tools refuse the project.</summary>
    private void EnsureChunk(int number)
    {
        if (number == 0) return;
        if (number > 999) throw new UserException(T("The highest chunk number is 999."));
        var info = GetOrAdd(Volume, "chunk_info");
        var chunks = GetOrAdd(info, "chunks");
        var known = chunks.Elements("chunk").Select(c => Number(c, "id")).ToHashSet();
        for (int i = 0; i <= number; i++) if (known.Add(i)) chunks.Add(new XElement("chunk", new XAttribute("id", i), new XAttribute("label", $"Chunk #{i}")));
        info.SetAttributeValue("chunk_count", known.Count);
        var scenarios = GetOrAdd(info, "scenarios");
        if (!scenarios.HasElements)
        {
            scenarios.SetAttributeValue("default_id", 0);
            scenarios.Add(new XElement("scenario", new XAttribute("id", 0), new XAttribute("initial_chunk_count", 1), new XAttribute("label", "Scenario #0"),
                new XAttribute("type", "playmode")));
        }
        info.SetAttributeValue("scenario_count", scenarios.Elements("scenario").Count());
        foreach (var scenario in scenarios.Elements("scenario")) scenario.Value = string.Join(' ', known.Order());
    }

    private List<Ps5ProjectEntry> ReadEntries()
    {
        var entries = new List<Ps5ProjectEntry>();
        Read(Content, "", 0, entries);
        return entries;
    }

    private void Read(XElement parent, string prefix, int chunk, List<Ps5ProjectEntry> entries)
    {
        if (parent == Content && (string?)parent.Attribute("src_path") is { Length: > 0 } root)
            entries.Add(new Ps5ProjectEntry("", Resolve(root), true, Number(parent, "chunk"), FilterText(parent)) { Element = parent });
        foreach (var element in parent.Elements())
        {
            string kind = element.Name.LocalName, name = NameOf(element);
            if (kind is not ("file" or "dir") || name.Length == 0) continue;
            string target = prefix + name;
            int number = element.Attribute("chunk") is null ? chunk : Number(element, "chunk");
            if ((string?)element.Attribute("src_path") is { Length: > 0 } source)
                entries.Add(new Ps5ProjectEntry(target, Resolve(source), kind == "dir", number, kind == "dir" ? FilterText(element) : "") { Element = element });
            if (kind == "dir") Read(element, target + "/", number, entries);
        }
    }

    private static string FilterText(XElement element)
    {
        string Join(string first, string second) => string.Join(", ", Patterns(element, first).Concat(Patterns(element, second)));
        string only = Join("file_include", "dir_include"), without = Join("file_exclude", "dir_exclude");
        return string.Join(", ", new[] { only.Length > 0 ? "only " + only : "", without.Length > 0 ? "without " + without : "" }.Where(t => t.Length > 0));
    }

    /// <summary>The publishing tools write paths relative to the project as "\..\folder".</summary>
    private string Resolve(string source)
    {
        if (!OperatingSystem.IsWindows() && source.StartsWith("Z:", StringComparison.OrdinalIgnoreCase)) source = source[2..];
        bool isWindowsPath = source.Length > 1 && source[1] == ':';
        if (isWindowsPath) return OperatingSystem.IsWindows() ? System.IO.Path.GetFullPath(source) : source;
        string local = source.Replace('\\', System.IO.Path.DirectorySeparatorChar).Replace('/', System.IO.Path.DirectorySeparatorChar);
        bool isFull = OperatingSystem.IsWindows() ? local.StartsWith(@"\\", StringComparison.Ordinal) : source.StartsWith('/');
        if (isFull) return System.IO.Path.GetFullPath(local);
        string folder = System.IO.Path.GetDirectoryName(Path) ?? AppContext.BaseDirectory;
        return System.IO.Path.GetFullPath(System.IO.Path.Combine(folder, local.TrimStart(System.IO.Path.DirectorySeparatorChar)));
    }

    private void UseFullPaths(Func<string, string> change)
    {
        foreach (var element in Content.DescendantsAndSelf())
            if ((string?)element.Attribute("src_path") is { Length: > 0 } source) element.SetAttributeValue("src_path", change(Resolve(source)));
    }

    private byte[] ToBytes()
    {
        var data = new MemoryStream();
        using (var writer = XmlWriter.Create(data, new XmlWriterSettings { Indent = true, Encoding = new UTF8Encoding(encoderShouldEmitUTF8Identifier: true) }))
            document.Save(writer);
        return data.ToArray();
    }
}
