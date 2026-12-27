using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;
using PSMultiTools.Services;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>
/// A Windows program that is not part of PS Multi Tools and that the user can own, for example the publishing tools. Its path is remembered.
/// On other systems it runs through Wine.
/// </summary>
internal sealed class OwnedProgram
{
    private readonly string fileName;
    private readonly string key;

    /// <param name="fileName">For example "at9tool.exe". A copy in Tools/PS5 is found without a choice.</param>
    public OwnedProgram(string fileName, string help)
    {
        this.fileName = fileName;
        key = $"ps5pkg.{Path.GetFileNameWithoutExtension(fileName)}";
        Field = new FileField(fileName, new FileType(T("Programs"), "*.exe"))
        {
            IsRequired = true, DialogKey = "ps5pkg.programs", Path = Find(), Help = OperatingSystem.IsWindows() ? help : T($"{help} It runs through Wine."),
        };
        Field.Changed += path => { if (path.Length == 0 || File.Exists(path)) AppHost.SettingsStore.Update(s => s.Values[key] = path); };
    }

    public FileField Field { get; }

    public bool Exists => File.Exists(Field.Value);

    /// <summary>Path of a file as the program needs it. Wine shows the root of the system as drive Z.</summary>
    public static string PathFor(string path) => OperatingSystem.IsWindows() ? Path.GetFullPath(path) : "Z:" + Path.GetFullPath(path).Replace('/', '\\');

    public Task<ToolRun> RunAsync(IEnumerable<string> arguments, Operation operation, Action<string>? onLine = null)
        => ExternalTool.At(Field.Value).RunAsync(arguments, operation, new ToolRunOptions { UseWine = true, OnLine = onLine });

    private string Find()
    {
        if (AppHost.Settings.Values.GetValueOrDefault(key) is { Length: > 0 } chosen && File.Exists(chosen)) return chosen;
        string place = AppPaths.Tool("PS5", fileName);
        return File.Exists(place) ? place : "";
    }
}
