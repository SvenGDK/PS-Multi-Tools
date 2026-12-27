using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Checks a PS5 package before it goes to a console.</summary>
public sealed class PackageCheckTool : FormTool
{
    private readonly FileField source = new(T("PS5 package"), new FileType(T("Packages"), "*.pkg")) { IsRequired = true, DialogKey = "ps5.pkg" };
    private readonly AppInfoField app = new();
    private readonly CheckField content = new(T("Look for damage"), true) { Help = T("Reads the complete file and compares it with its checksums. Large packages take a few minutes.") };
    private readonly TextField contentId = new(T("Expected content ID"))
    {
        IsCode = true, MaxLength = 36, Placeholder = "UP0000-PPSA00000_00-0000000000000000", Validate = Ps5Shortcut.CheckContentId,
        Help = T("Can be empty. An update needs the content ID of the installed game."),
    };

    public PackageCheckTool()
    {
        RunLabel = T("Check");
        AddSection(null, source, app);
        AddSection(T("Options"), content, contentId);
        source.Changed += path => { Result = null; _ = app.ShowPackageAsync(path); };
    }

    protected override string JobTitle => T("Checking the package");

    public override void UseFiles(IReadOnlyList<string> files) => source.TryDrop(files[0]);

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        string path = source.Value;
        var report = Ps5PackageCheck.Run(path, contentId.Value, content.IsChecked, operation);
        var actions = new List<ResultAction> { new(T("Show package"), () => AppHost.Navigator.OpenTool("ps5.pkg.viewer", [path])) };
        if (PackageMerger.FindWith(path) is { Problem: null }) actions.Insert(0, new ResultAction(T("Merge parts"), () => AppHost.Navigator.OpenTool("pkg.merger", [path])));
        return Task.FromResult<ToolResult?>(ToolResult.Of(report) with { Actions = actions });
    }
}
