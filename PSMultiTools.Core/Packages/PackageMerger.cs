using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>The parts of one split package, in the order they belong together.</summary>
/// <param name="Name">Common part of the file names, for example "UP0000-PPSA00000_00-NAME000000000000".</param>
/// <param name="Problem">Why the parts cannot be merged, or null.</param>
public sealed record PackageSet(string Name, IReadOnlyList<string> Parts, long Size, string? Problem)
{
    public string OutputName => Name + "-merged.pkg";
}

/// <summary>
/// Joins split packages of PS4 and PS5: "name_0.pkg", "name_1.pkg" ... and the last part "name_sc.pkg". When a package has only two files, the first one is
/// "name.pkg".
/// </summary>
public static partial class PackageMerger
{
    private const uint ContainerMagic = 0x7F434E54, ImageMagic = 0x7F464948;

    /// <summary>Finds all split packages in a folder. Packages that are complete already and other files are listed as skipped.</summary>
    public static (IReadOnlyList<PackageSet> Sets, IReadOnlyList<string> Skipped) Find(string folder, string? onlyName = null)
    {
        var parts = new List<(string Name, int Number, string Path)>();
        var others = new List<string>();
        var files = Directory.EnumerateFiles(folder, "*.pkg", FileNames.TopFiles).Order(StringComparer.OrdinalIgnoreCase).ToList();
        foreach (string path in files)
        {
            string file = Path.GetFileName(path);
            if (file.EndsWith("-merged.pkg", StringComparison.OrdinalIgnoreCase)) continue;
            var match = PartName().Match(file);
            string part = match.Groups["part"].Value;
            if (!match.Success || (!part.Equals("sc", StringComparison.OrdinalIgnoreCase) && !int.TryParse(part, out _))) { others.Add(path); continue; }
            parts.Add((match.Groups["name"].Value, int.TryParse(part, out int number) ? number : int.MaxValue, path));
        }
        foreach (string path in others.ToList())
        {
            if (PairOf(path, files) is not [_, var last]) continue;
            parts.Add((parts.Find(p => p.Path == last).Name, 0, path));
            others.Remove(path);
        }

        var sets = parts.GroupBy(p => p.Name, StringComparer.OrdinalIgnoreCase)
            .Where(g => onlyName is null || g.Key.Equals(onlyName, StringComparison.OrdinalIgnoreCase))
            .Select(g => Check(g.First().Name, [.. g.OrderBy(p => p.Number).Select(p => (p.Number, p.Path))]))
            .ToList();
        return (sets, [.. others.Select(p => Path.GetFileName(p))]);
    }

    /// <summary>The split package that a file belongs to. Null when the file is no part or the only one.</summary>
    public static PackageSet? FindWith(string part)
    {
        part = Path.GetFullPath(part);
        return Find(Path.GetDirectoryName(part)!).Sets.FirstOrDefault(s => s.Parts.Count > 1 && s.Parts.Contains(part, StringComparer.OrdinalIgnoreCase));
    }

    /// <summary>"name.pkg" and "name_sc.pkg" when they are the only two files of a package. Empty when <paramref name="path"/> is none of them.</summary>
    /// <param name="files">All files of the folder.</param>
    internal static IReadOnlyList<string> PairOf(string path, IEnumerable<string> files)
    {
        string stem = Path.ChangeExtension(path, null);
        if (stem.EndsWith("_sc", StringComparison.OrdinalIgnoreCase)) stem = stem[..^3];
        string? first = null, last = null;
        foreach (string file in files.Where(f => f.StartsWith(stem, StringComparison.OrdinalIgnoreCase)))
        {
            if (file.Length == stem.Length + 4 && FileNames.HasExtension(file, ".pkg")) first = file;
            else if (PartName().Match(file) is { Success: true } part && part.Groups["name"].Length == stem.Length)
            {
                // With numbered parts the file without a number is another package.
                if (!part.Groups["part"].Value.Equals("sc", StringComparison.OrdinalIgnoreCase)) return [];
                last = file;
            }
        }
        return first is not null && last is not null && IsFirstOfTwo(first) ? [first, last] : [];
    }

    /// <summary>True for a file such as "name.pkg" that only is the start of a package. Its header names a place behind its own end, where "name_sc.pkg" follows.</summary>
    internal static bool IsFirstOfTwo(string path)
    {
        if (PartName().IsMatch(Path.GetFileName(path))) return false;
        try
        {
            using var file = File.OpenRead(path);
            var header = file.ReadUpTo(0, 0x60).Bytes;
            return header.Length == 0x60 && header.U32Be(0) == ImageMagic && header.U64Le(0x58) >= (ulong)file.Length;
        }
        // A download that is still running.
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return false; }
    }

    /// <summary>Writes "name-merged.pkg" and returns its path. The parts are not changed.</summary>
    public static string Merge(PackageSet set, string targetFolder, Operation operation)
    {
        if (set.Problem is { } problem) throw new UserException(Titled(set.Name, problem));
        using var output = new OutputFile(Path.Combine(targetFolder, set.OutputName), set.Size);
        long done = 0;
        for (int i = 0; i < set.Parts.Count; i++)
        {
            string name = Path.GetFileName(set.Parts[i]);
            operation.Log(T($"Adding {name}"));
            using var part = new FileStream(set.Parts[i], FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
            part.CopyBytesTo(output.Stream, part.Length, operation, done, set.Size, T($"Merging part {i + 1} of {set.Parts.Count}"));
            done += part.Length;
        }
        if (output.Stream.Length != set.Size) throw new UserException(T("A part changed its size while it was being merged. Start again when all downloads are finished."));
        return output.Commit();
    }

    private static PackageSet Check(string name, List<(int Number, string Path)> parts)
    {
        var paths = parts.Select(p => p.Path).ToList();
        long size = 0;
        try
        {
            size = paths.Sum(p => ByteSize.OfFile(p));
            return new PackageSet(name, paths, size, FindProblem(parts, size));
        }
        // The other packages of the folder have nothing to do with it.
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return new PackageSet(name, paths, size, UserException.Describe(ex)); }
    }

    private static string? FindProblem(List<(int Number, string Path)> parts, long size)
    {
        if (parts[0].Number != 0) return T($"The first part {PartFile(parts[0].Path, 0)} is missing.");
        for (int i = 1; i < parts.Count && parts[i].Number != int.MaxValue; i++)
        {
            if (parts[i].Number == parts[i - 1].Number) return T($"Part {parts[i].Number} exists twice.");
            if (parts[i].Number != i) return T($"Part {PartFile(parts[0].Path, i)} is missing.");
        }
        if (parts.Count == 1) return T("Only one part was found, so there is nothing to merge.");

        // The header of the first part tells where the data has to end.
        using var file = File.OpenRead(parts[0].Path);
        var header = file.ReadUpTo(0, 0x440).Bytes;
        if (header.Length < 0x440) return T("The first part is too small.");
        if (header.U32Be(0) == ContainerMagic)
        {
            long expected = Known(header.U64Be(0x430));
            return size < expected ? T($"The parts are smaller than the package: {ByteSize.Format(size)} of {ByteSize.Format(expected)}. A part is missing or incomplete.") : null;
        }
        if (header.U32Be(0) != ImageMagic) return T("The first part is not the start of a PS4 or PS5 package.");
        long container = Known(header.U64Le(0x58));
        byte[] last = ReadAcross(parts, container, 0x30);
        if (last.Length == 0 || last.Bytes.U32Be(0) != ContainerMagic) return T("The last part (_sc.pkg) does not match the others, or a part is missing or incomplete.");
        // The start and the size of its content.
        long expectedEnd = Known((UInt128)last.Bytes.U64Be(0x20) + last.Bytes.U64Be(0x28));
        return size - container < expectedEnd ? T($"The last part is incomplete: {ByteSize.Format(size - container)} of {ByteSize.Format(expectedEnd)}.") : null;

        // A damaged number can be larger than every file. As a negative one it would look like a small one.
        static long Known(UInt128 number) => (long)UInt128.Min(number, (UInt128)long.MaxValue);
    }

    /// <summary>Reads bytes at a position of the merged file. Empty when they are not there.</summary>
    private static byte[] ReadAcross(List<(int Number, string Path)> parts, long position, int count)
    {
        foreach (var (_, path) in parts)
        {
            long length = ByteSize.OfFile(path);
            if (position < length)
            {
                using var file = File.OpenRead(path);
                return position + count <= length ? file.ReadAt(position, count) : [];
            }
            position -= length;
        }
        return [];
    }

    private static string PartFile(string anyPart, int number)
        => PartName().Replace(Path.GetFileName(anyPart), "${name}_" + number.ToString(System.Globalization.CultureInfo.InvariantCulture) + ".pkg");

    [GeneratedRegex(@"^(?<name>.+)_(?<part>\d{1,4}|sc)\.pkg$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex PartName();
}
