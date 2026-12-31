using System.Globalization;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Core.Ps5;

/// <summary>
/// The name of an official update package: "content ID-version_part.pkg", where the part is a number, "sc" for the last part of a set, or something else.
/// When an update has only two files, the first one is "content ID-version.pkg".
/// </summary>
/// <param name="Set">Common part of the names of all pieces.</param>
/// <param name="Part">"0", "1", "sc", or "" when the file is no piece.</param>
public sealed partial record UpdatePackage(string FileName, string TitleId, string Set, string Part)
{
    private const string MergedEnd = "-merged.pkg";

    /// <summary>The last part, which is the start of a merge.</summary>
    public bool IsSource => Part.Equals("sc", StringComparison.OrdinalIgnoreCase);

    public bool IsMerged => FileName.EndsWith(MergedEnd, StringComparison.OrdinalIgnoreCase);

    public string MergedName => Set + MergedEnd;

    /// <summary>True for a piece of a set. A file without a number is one when it is only the start of a package.</summary>
    /// <param name="path">The file with this name.</param>
    public bool IsPiece(string path) => Part.Length > 0 || (!IsMerged && PackageMerger.IsFirstOfTwo(path));

    /// <summary>Splits a file name. Null when it does not contain a title ID between "-" and "_".</summary>
    public static UpdatePackage? Parse(string fileName)
    {
        var match = Name().Match(fileName);
        if (!match.Success) return null;
        if (fileName.EndsWith(MergedEnd, StringComparison.OrdinalIgnoreCase)) return new UpdatePackage(fileName, match.Groups["id"].Value, fileName[..^MergedEnd.Length], "");
        var part = Piece().Match(fileName);
        return new UpdatePackage(fileName, match.Groups["id"].Value, part.Success ? part.Groups["set"].Value : fileName[..^4], part.Success ? part.Groups["part"].Value : "");
    }

    /// <summary>All update packages below a folder.</summary>
    public static IReadOnlyList<(UpdatePackage Package, FileInfo File)> Find(string folder, CancellationToken token)
    {
        var found = new List<(UpdatePackage, FileInfo)>();
        if (!Directory.Exists(folder)) return found;
        foreach (var file in FolderTree.Files(folder, "*.pkg"))
        {
            token.ThrowIfCancellationRequested();
            if (Parse(file.Name) is { } package) found.Add((package, file));
        }
        return [.. found.OrderBy(f => f.Item1.FileName, StringComparer.OrdinalIgnoreCase)];
    }

    /// <summary>
    /// Collects all pieces of a set in a folder with the name of the set, next to them, and gives the last part "_sc" the next number.
    /// This is what the merger expects.
    /// </summary>
    /// <param name="file">Any piece of the set.</param>
    /// <returns>The pieces in their order.</returns>
    public static IReadOnlyList<string> PrepareMerge(string file)
    {
        var package = Parse(Path.GetFileName(file)) is { } parsed && parsed.IsPiece(file) ? parsed : throw new UserException(T($"{Path.GetFileName(file)} is not part of a split update."));
        string source = Path.GetDirectoryName(Path.GetFullPath(file))!;
        // After an earlier try the pieces are in the folder of the set already.
        bool isPrepared = Path.GetFileName(source).Equals(package.Set, StringComparison.OrdinalIgnoreCase);
        string target = isPrepared ? source : Path.Combine(source, package.Set);

        var pieces = new SortedDictionary<int, string>();
        string? last = null, single = null;
        foreach (string folder in new[] { target, source }.Distinct())
        {
            if (!Directory.Exists(folder)) continue;
            foreach (string path in Directory.EnumerateFiles(folder, "*.pkg", FileNames.TopFiles))
            {
                if (Parse(Path.GetFileName(path)) is not { } piece || !piece.Set.Equals(package.Set, StringComparison.OrdinalIgnoreCase)) continue;
                if (piece.IsSource) last = path;
                else if (piece.Part.Length == 0) { if (piece.IsPiece(path)) single ??= path; }
                else if (int.TryParse(piece.Part, NumberStyles.None, CultureInfo.InvariantCulture, out int number))
                {
                    if (pieces.TryGetValue(number, out string? other) && ByteSize.OfFile(other) != ByteSize.OfFile(path))
                        throw new UserException(T($"{Path.GetFileName(path)} exists twice with different sizes: in {Path.GetDirectoryName(other)} and in {Path.GetDirectoryName(path)}. Delete the wrong one."));
                    pieces.TryAdd(number, path);
                }
            }
        }
        if (pieces.Count == 0 && single is not null) pieces.Add(0, single);
        for (int i = 0; i < pieces.Count; i++)
            if (!pieces.ContainsKey(i)) throw new UserException(T($"{package.Set}_{i}.pkg is missing. Download all pieces of the update first."));
        if (pieces.Count == 0) throw new UserException(T($"{package.Set}_0.pkg is missing. Download all pieces of the update first."));
        // The last part was downloaded again after an earlier try, where it got its number already.
        if (last is not null && pieces.Count > 1)
        {
            string highest = pieces[pieces.Count - 1];
            if (Path.GetDirectoryName(highest) == target && ByteSize.OfFile(highest) == ByteSize.OfFile(last)) (last, isPrepared) = (null, true);
        }
        if (last is null && !isPrepared) throw new UserException(T($"{package.Set}_sc.pkg is missing. On the site it is the button SC."));

        Folders.Create(target);
        var result = new List<string>();
        foreach (var (number, path) in pieces) result.Add(Move(path, Path.Combine(target, $"{package.Set}_{number}.pkg")));
        if (last is not null) result.Add(Move(last, Path.Combine(target, $"{package.Set}_{pieces.Count}.pkg")));
        return result;

        static string Move(string from, string to)
        {
            if (!Path.GetFullPath(from).Equals(Path.GetFullPath(to), OperatingSystem.IsLinux() ? StringComparison.Ordinal : StringComparison.OrdinalIgnoreCase)) File.Move(from, to);
            return to;
        }
    }

    [GeneratedRegex(@"^[^-]+-(?<id>[A-Z]{4}\d{5})_.+\.pkg$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex Name();

    [GeneratedRegex(@"^(?<set>.+)_(?<part>\d{1,4}|sc)\.pkg$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex Piece();
}
