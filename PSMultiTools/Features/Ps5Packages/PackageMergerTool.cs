using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Packages;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Joins the parts of split PS4 and PS5 packages.</summary>
public sealed class PackageMergerTool : FormTool
{
    private readonly FolderField source = new(T("Folder with the parts"))
    {
        IsRequired = true, MustExist = true, DialogKey = "pkg.parts",
        Help = T("Games and updates from the store come as name_0.pkg, name_1.pkg and name_sc.pkg. No file has to be renamed."),
    };
    private readonly FolderField target = new(T("Save to")) { DialogKey = "pkg.merged", Help = T("Empty: the same folder.") };
    private readonly List<(PackageSet Set, CheckField Check)> found = [];
    private readonly NoteField nothing = new(T("There are no split packages in this folder."), NoteKind.Warning);
    private FormSection? packages;

    public PackageMergerTool()
    {
        RunLabel = T("Merge");
        AddSection(null, source, target);
        source.Changed += _ => Scan(null);
    }

    protected override string JobTitle => T("Merging packages");

    /// <summary>Takes a folder or any part of a package.</summary>
    public override void UseFiles(IReadOnlyList<string> files)
    {
        string first = files[0];
        if (source.TryDrop(first)) return;
        if (!File.Exists(first)) return;
        string folder = Path.GetDirectoryName(Path.GetFullPath(first))!;
        if (source.Value != folder) source.Path = folder;
        Scan(first);
    }

    protected override async Task<string?> ValidateAsync()
    {
        Scan(null, keepChoice: true);
        var chosen = found.Where(f => f.Check.IsChecked).ToList();
        if (chosen.Count == 0) return found.Count == 0 ? nothing.Text : T("Select at least one package.");
        if (chosen.FirstOrDefault(f => f.Set.Problem is not null) is { Set: { } broken }) return T($"{broken.Name} cannot be merged. {broken.Problem}");
        foreach (var (set, _) in chosen)
        {
            string path = Path.Combine(Target, set.OutputName);
            if (File.Exists(path) && !await AppHost.Dialogs.ConfirmAsync(T("Replace the merged package?"), T($"{set.OutputName} is already in {Target}."), T("Replace"))) return "";
        }
        return null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        var chosen = found.Where(f => f.Check.IsChecked).Select(f => f.Set).ToList();
        long total = chosen.Sum(s => s.Size), done = 0;
        string last = "";
        foreach (var set in chosen)
        {
            operation.Log(set.Name);
            last = PackageMerger.Merge(set, Target, operation.Part((double)done / total, (double)(done + set.Size) / total));
            done += set.Size;
        }
        string text = chosen.Count == 1 ? T(chosen[0].Parts.Count, $"{chosen[0].Parts.Count} part was merged into {chosen[0].OutputName}.", $"{chosen[0].Parts.Count} parts were merged into {chosen[0].OutputName}.") : T(chosen.Count, $"{chosen.Count} package was merged.", $"{chosen.Count} packages were merged.");
        var actions = new List<ResultAction>();
        if (AppHost.Tools.Find("pkg.info") is not null) actions.Add(new ResultAction(T("Show package"), () => AppHost.Navigator.OpenTool("pkg.info", [last])));
        if (FileInspector.Identify(last) == FileKind.Ps5Package) actions.Add(new ResultAction(T("Check package"), () => AppHost.Navigator.OpenTool("ps5.pkg.check", [last])));
        actions.Add(new ResultAction(T("Send to console"), () => AppHost.Navigator.OpenTool("ps5.pkg-sender", [last])));
        return Task.FromResult<ToolResult?>(new ToolResult(text) { OutputPath = last, Actions = actions });
    }

    private string Target => target.IsEmpty ? source.Value : target.Value;

    /// <summary>Lists the packages of the folder as check boxes.</summary>
    private void Scan(string? only, bool keepChoice = false)
    {
        var before = found.ToDictionary(f => f.Set.Name, f => f.Check.IsChecked);
        found.Clear();
        if (packages is not null) Sections.Remove(packages);
        packages = null;
        if (!Directory.Exists(source.Value)) return;
        IReadOnlyList<PackageSet> sets;
        try { sets = PackageMerger.Find(source.Value).Sets; }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { ShowError(ex); return; }
        foreach (var set in sets)
        {
            bool isChosen = keepChoice && before.TryGetValue(set.Name, out bool was) ? was
                : set.Problem is null && (only is null || set.Parts.Contains(Path.GetFullPath(only), StringComparer.OrdinalIgnoreCase));
            string label = $"{set.Name} ({ListOf([T(set.Parts.Count, $"{set.Parts.Count} part", $"{set.Parts.Count} parts"), ByteSize.Format(set.Size)])})";
            found.Add((set, new CheckField(label, isChosen) { Help = set.Problem }));
        }
        packages = AddSection(T("Packages in this folder"), found.Count == 0 ? [nothing] : [.. found.Select(f => (Field)f.Check)]);
    }
}
