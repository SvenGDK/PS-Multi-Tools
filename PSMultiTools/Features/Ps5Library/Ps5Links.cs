using PSMultiTools.Core.Common;
using PSMultiTools.Core.Library;

namespace PSMultiTools.Features.Ps5Library;

/// <summary>A tool of the program that can work with a backup.</summary>
/// <param name="Files">What the tool gets: files, a folder, or the title ID.</param>
internal sealed record Ps5Link(string ToolId, string Label, string Icon, params IReadOnlyList<string> Files);

/// <summary>Which tools fit to which backup. The tools belong to other parts of the program and are called by their id.</summary>
internal static class Ps5Links
{
    private const int MaxLibraries = 20;

    /// <summary>The page with all details of a package.</summary>
    public static Ps5Link Details(Ps5Item item) => new(item.Sfo is null ? "ps5.pkg.viewer" : "pkg.info", T("Show package"), "Icon.PackageSearch", item.Path);

    public static Ps5Link? Updates(Ps5Item item)
        => item.Sfo is null && item.Id.StartsWith("PPSA", StringComparison.OrdinalIgnoreCase) ? new("ps5.patches", T("Check for updates"), "Icon.RefreshCw", item.Id) : null;

    public static IEnumerable<Ps5Link> ForFolder(Ps5Item item)
    {
        if (item.Sfo is not null) yield return new("sfo.editor", T("Edit param.sfo"), "Icon.FileCog", Path.Combine(item.Path, "sce_sys", "param.sfo"));
        if (item.Param is null) yield break;
        yield return new("ps5.assets", T("Browse pictures, videos and music"), "Icon.Images", item.Path);
        yield return new("ps5.pkg.builder", T("Build package"), "Icon.PackagePlus", item.Path);
        yield return new("ps5.app-check", T("Check whether it starts"), "Icon.Rocket", item.Path);
        if (item.HasDecrypted) yield return new("ps5.backporter", T("Backport", "button"), "Icon.RotateCcw", item.Path);
        if (item.NeedsSigning || item.HasDecrypted) yield return new("ps5.fself", T("Fake sign programs"), "Icon.Signature", item.HasDecrypted ? Path.Combine(item.Path, "decrypted") : item.Path);
    }

    public static IEnumerable<Ps5Link> ForPackage(Ps5Item item)
    {
        yield return new("ps5.pkg-sender", T("Send to console"), "Icon.Send", item.Path);
        if (item.Sfo is null) yield return new("ps5.pkg.extractor", T("Extract package"), "Icon.PackageOpen", item.Path);
        if (item.Sfo is null && item.Parts.Count <= 1) yield return new("ps5.pkg.check", T("Check package"), "Icon.PackageCheck", item.Path);
        if (item.Parts.Count > 1) yield return new("pkg.merger", T("Merge parts"), "Icon.Merge", item.Path);
    }

    /// <summary>The decrypted programs of a backup, each as a link to the library patcher.</summary>
    public static IReadOnlyList<Ps5Link> Libraries(Ps5Item item)
    {
        string folder = Path.Combine(item.Path, "decrypted");
        if (!item.HasDecrypted || !Directory.Exists(folder)) return [];
        return [.. FolderTree.Paths(folder)
            .Where(f => FileNames.HasExtension(f, ".prx", ".sprx") || Path.GetFileName(f).Equals("eboot.bin", StringComparison.OrdinalIgnoreCase))
            .Take(MaxLibraries).Order(StringComparer.OrdinalIgnoreCase).Select(f => new Ps5Link("ps5.bps", Path.GetRelativePath(folder, f), "Icon.FileCog", f))];
    }
}
