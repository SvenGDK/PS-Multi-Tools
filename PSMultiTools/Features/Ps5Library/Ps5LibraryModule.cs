using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Pages;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Library;

/// <summary>The PS5 library and the editors for param.json and manifest.json.</summary>
internal static class Ps5LibraryModule
{
    public static void Register()
    {
        SharedFeatures.Register();
        ConsoleFeatures.AddLibrary(ConsoleId.PS5, () => new Ps5LibraryViewModel());
        ViewLocator.Register<JsonEditorTool, JsonEditorView>();
        ViewLocator.Register<FieldDialog, FieldDialogView>();
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.param", Title = Mark("param.json editor"), Description = Mark("Creates and edits the param.json of PS5 apps: titles, versions, age limits and all other values."),
            Icon = "Icon.FileBraces", Group = ToolGroup.Editors, Consoles = [ConsoleId.PS5], Accepts = [FileKind.ParamJson, FileKind.Ps5Folder],
            Keywords = "title language firmware content id json metadata", Create = () => new JsonEditorTool(JsonFileType.Param),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.manifest", Title = Mark("manifest.json editor"), Description = Mark("Creates and edits the manifest.json of PS5 system apps."),
            Icon = "Icon.FileCode", Group = ToolGroup.Editors, Consoles = [ConsoleId.PS5], Accepts = [FileKind.ManifestJson],
            Keywords = "react native rnps json", Create = () => new JsonEditorTool(JsonFileType.Manifest),
        });
    }
}
