using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Tells whether the app or game in a folder can start.</summary>
public sealed class AppCheckTool : FormTool
{
    private readonly FolderField folder = new(T("Folder of the app or game")) { IsRequired = true, MustExist = true, DialogKey = "ps5.app", Help = T("The files are only read.") };
    private readonly AppInfoField app = new();

    public AppCheckTool()
    {
        RunLabel = T("Check");
        AddSection(null, folder, app);
        folder.Changed += path => { Result = null; _ = app.ShowFolderAsync(path, withSize: false); };
    }

    protected override string JobTitle => T("Checking the app");

    public override void UseFiles(IReadOnlyList<string> files) => folder.TryDrop(files[0]);

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        string path = folder.Value;
        var result = Ps5LaunchCheck.Run(path, operation);
        var actions = new List<ResultAction>();
        if (result.CanBePacked) actions.Add(new ResultAction(T("Build package"), () => AppHost.Navigator.OpenTool("ps5.pkg.builder", [path])));
        if (result.HasUnsigned) actions.Add(new ResultAction(T("Fake sign programs"), () => AppHost.Navigator.OpenTool("ps5.fself", [path])));
        return Task.FromResult<ToolResult?>(ToolResult.Of(result.Report) with { Actions = actions });
    }
}
