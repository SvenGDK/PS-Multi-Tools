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

/// <summary>Joins split packages of PS4 and PS5: "name_0.pkg", "name_1.pkg" ... and the last part "name_sc.pkg".</summary>
public static partial class PackageMerger
{
    /// <summary>Finds all split packages in a folder. Packages that are complete already and other files are listed as skipped.</summary>
    public static (IReadOnlyList<PackageSet> Sets, IReadOnlyList<string> Skipped) Find(string folder, string? onlyName = null)
    {
        var parts = new List<(string Name, int Number, string Path)>();
        var skipped = new List<string>();
        foreach (string path in Directory.EnumerateFiles(folder, "*.pkg", FileNames.TopFiles).Order(StringComparer.OrdinalIgnoreCase))
        {
            string file = Path.GetFileName(path);
            if (file.EndsWith("-merged.pkg", StringComparison.OrdinalIgnoreCase)) continue;
            var match = PartName().Match(file);
            string part = match.Groups["part"].Value;
            if (!match.Success || (!part.Equals("sc", StringComparison.OrdinalIgnoreCase) && !int.TryParse(part, out _))) { skipped.Add(file); continue; }
            parts.Add((match.Groups["name"].Value, int.TryParse(part, out int number) ? number : int.MaxValue, path));
        }

        var sets = parts.GroupBy(p => p.Name, StringComparer.OrdinalIgnoreCase)
            .Where(g => onlyName is null || g.Key.Equals(onlyName, StringComparison.OrdinalIgnoreCase))
            .Select(g => Check(g.First().Name, [.. g.OrderBy(p => p.Number).Select(p => (p.Number, p.Path))]))
            .ToList();
        return (sets, skipped);
    }

    /// <summary>The split package that a file belongs to. Null when the file is no part or the only one.</summary>
    public static PackageSet? FindWith(string part)
    {
        part = Path.GetFullPath(part);
        return Find(Path.GetDirectoryName(part)!).Sets.FirstOrDefault(s => s.Parts.Count > 1 && s.Parts.Contains(part, StringComparer.OrdinalIgnoreCase));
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
        long size = paths.Sum(p => ByteSize.OfFile(p));
        return new PackageSet(name, paths, size, FindProblem(parts, size));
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
        if (header.U32Be(0) == 0x7F434E54)
        {
            long expected = (long)header.U64Be(0x430);
            return expected > 0 && size < expected ? T($"The parts are smaller than the package: {ByteSize.Format(size)} of {ByteSize.Format(expected)}. A part is missing or incomplete.") : null;
        }
        if (header.U32Be(0) != 0x7F464948) return T("The first part is not the start of a PS4 or PS5 package.");
        long container = (long)header.U64Le(0x58);
        byte[] last = ReadAcross(parts, container, 0x30);
        if (last is not [0x7F, 0x43, 0x4E, 0x54, ..]) return T("The last part (_sc.pkg) does not match the others, or a part is missing or incomplete.");
        long end = container + (long)last.Bytes.U64Be(0x20) + (long)last.Bytes.U64Be(0x28);
        return size < end ? T($"The last part is incomplete: {ByteSize.Format(size - container)} of {ByteSize.Format(end - container)}.") : null;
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
