using LibProsperoPkg.DiscBackup;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>
/// The copy of a PS5 disc: the parts of a package, the list app.json and the checksums app.crc. Built on LibProsperoPkg.
/// </summary>
public sealed class Ps5DiscBackup
{
    private const string ListName = "app.json";
    /// <summary>The copy of a complete disc has the list in app/PPSA00000.</summary>
    private const int MostFolders = 3;
    private const int LargestList = 1 << 20;
    private readonly ProsperoDiscBackup backup;

    private Ps5DiscBackup(string path, ProsperoDiscBackup backup) => (Path, this.backup) = (path, backup);

    /// <summary>Path of app.json.</summary>
    public string Path { get; }

    /// <summary>The parts of the package in their order.</summary>
    public IReadOnlyList<string> Parts => backup.PiecePaths;

    /// <summary>Size of the complete package.</summary>
    public long Size => backup.OriginalFileSize;

    /// <summary>False when app.crc is missing. Then nothing tells whether the parts are right.</summary>
    public bool HasChecksums => backup.ChunkCrcPath is not null;

    /// <summary>The lists of all backups in a folder, for example in the copy of a disc.</summary>
    public static IReadOnlyList<string> Find(string folder)
    {
        var options = new EnumerationOptions { RecurseSubdirectories = true, MaxRecursionDepth = MostFolders, IgnoreInaccessible = true, MatchCasing = MatchCasing.CaseInsensitive, AttributesToSkip = FileAttributes.System };
        return [.. Directory.EnumerateFiles(folder, ListName, options).Where(IsList).Order(StringComparer.OrdinalIgnoreCase)];
    }

    /// <summary>True for a list with the parts of a package. Other programs have files with this name, too.</summary>
    public static bool IsList(string path)
    {
        try { return ByteSize.OfFile(path) <= LargestList && ProsperoDiscBackupManifest.Read(path).Pieces.Count > 0; }
        catch (Exception ex) when (ex is InvalidDataException or IOException or UnauthorizedAccessException) { return false; }
    }

    /// <param name="path">Path of app.json.</param>
    public static Ps5DiscBackup Open(string path)
    {
        try { return new Ps5DiscBackup(path, ProsperoDiscBackup.Open(path)); }
        // The library names the missing part and its disc.
        catch (FileNotFoundException ex) { throw new UserException(FromLibrary(ex.Message), ex); }
    }

    /// <summary>The content ID of the app, "" when it cannot be read.</summary>
    public string ReadContentId()
    {
        try { return backup.ReadContentInfo().ContentId; }
        catch (InvalidDataException) { return ""; }
    }

    /// <summary>Compares every part with the checksums.</summary>
    public CheckReport Check(Operation operation)
    {
        List<CheckLine> lines = [];
        if (HasChecksums)
        {
            var damaged = backup.FindDamagedChunks(Progress(operation, T("Comparing the checksums")), operation.Token).Select(backup.LocateChunk).ToLookup(c => c.Path, c => c.Offset);
            lines.AddRange(Parts.Select(p => Describe(p, [.. damaged[p]])));
        }
        else lines.Add(new CheckLine(CheckState.Unknown, "app.crc", T("The file with the checksums is missing.")));
        bool isDamaged = lines.Any(l => l.State == CheckState.Wrong);
        // In a damaged package the list cannot be compared.
        if (!isDamaged) lines.Insert(0, IsOwnList() ? new CheckLine(CheckState.Right, ListName, T("The list belongs to this package."))
            : new CheckLine(CheckState.Wrong, ListName, HasChecksums ? T("The list belongs to another package.") : T("The list belongs to another package, or a part is damaged.")));

        foreach (var line in lines) operation.Log(Titled(line.Name, line.Text));
        return isDamaged ? new CheckReport(CheckState.Wrong, T("The backup is damaged."), lines)
            : lines[0].State == CheckState.Wrong ? new CheckReport(CheckState.Wrong, T("app.json does not match the parts."), lines)
            : HasChecksums ? new CheckReport(CheckState.Right, T("The backup is complete and undamaged."), lines)
            : new CheckReport(CheckState.Warning, T("All parts are there. Without app.crc there is no way to tell whether they are undamaged."), lines);
    }

    private static CheckLine Describe(string part, List<long> places)
    {
        string name = System.IO.Path.GetFileName(part);
        if (places.Count == 0) return new CheckLine(CheckState.Right, name, T($"Undamaged ({ByteSize.Format(ByteSize.OfFile(part))})."));
        string place = ByteSize.Format(places[0]), text = (places.Count, places[0]) switch
        {
            (1, 0) => T("Damaged at the start."),
            (1, _) => T($"Damaged after {place}."),
            (_, 0) => T(places.Count, $"Damaged in {places.Count:N0} place. The first one is at the start.", $"Damaged in {places.Count:N0} places. The first one is at the start."),
            _ => T(places.Count, $"Damaged in {places.Count:N0} place, the first one after {place}.", $"Damaged in {places.Count:N0} places, the first one after {place}."),
        };
        return new CheckLine(CheckState.Wrong, name, Sentences(text, T("Copy this file from the disc again.")));
    }

    private bool IsOwnList()
    {
        try { return backup.VerifyPackageDigest(); }
        catch (InvalidDataException) { return false; }
    }

    /// <summary>Writes the complete package. With app.crc every part is checked on the way, and a damaged one stops the work.</summary>
    public void Join(string target, Operation operation)
    {
        target = System.IO.Path.GetFullPath(target);
        DiskSpace.Require(System.IO.Path.GetDirectoryName(target)!, Size);
        foreach (string part in Parts) operation.Log(ListOf([System.IO.Path.GetFileName(part), ByteSize.Format(ByteSize.OfFile(part))]));
        try { backup.ReassembleTo(target, Progress(operation, T("Joining the parts")), operation.Token); }
        catch (ArgumentException ex) { throw new UserException(T("The new package cannot have the name of a part. Choose another name."), ex); }
    }

    private DirectProgress<long> Progress(Operation operation, string text) => new(done => operation.Report(done, Size, text));
}
