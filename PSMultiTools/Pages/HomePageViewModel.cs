using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;
using PSMultiTools.Dialogs;
using PSMultiTools.Features.Mobile;
using PSMultiTools.Shell;
using PSMultiTools.Tools;

namespace PSMultiTools.Pages;

/// <summary>A console tile on the start page.</summary>
public sealed record ConsoleTile(ConsoleInfo Console, string Summary);

/// <summary>Start page: drop area, consoles and the tools used last.</summary>
public sealed partial class HomePageViewModel : PageViewModel
{
    private readonly ShellViewModel shell;

    public HomePageViewModel(ShellViewModel shell)
    {
        this.shell = shell;
        Consoles = [.. ConsoleInfo.All.Select(c => new ConsoleTile(c, Summarize(c.Id)))];
    }

    public override string Title => T("Home");

    public override string? NavigationKey => "Home";

    public IReadOnlyList<ConsoleTile> Consoles { get; }

    public ObservableCollection<ToolInfo> Recent { get; } = [];

    [ObservableProperty]
    public partial bool HasRecent { get; private set; }

    public override void OnShown()
    {
        Recent.Clear();
        foreach (var tool in AppHost.Settings.RecentTools.Select(AppHost.Tools.Find).OfType<ToolInfo>().Take(6)) Recent.Add(tool);
        HasRecent = Recent.Count > 0;
    }

    [RelayCommand]
    private void OpenConsole(ConsoleTile tile) => AppHost.Navigator.Open(shell.Console(tile.Console.Id), asMainPage: true);

    [RelayCommand]
    private static void OpenTool(ToolInfo tool) => AppHost.Navigator.OpenTool(tool.Id);

    [RelayCommand]
    private static void InstallApp() => AppHost.Navigator.OpenTool(MobileModule.ToolId);

    [RelayCommand]
    private void Search() => shell.Search.Open();

    [RelayCommand]
    private static async Task OpenFileAsync()
    {
        var files = await AppHost.Files.OpenFilesAsync(T("Open file"), "home");
        if (files.Count > 0) await OpenAsync(files);
    }

    [RelayCommand]
    private static async Task OpenFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Open folder"), "home") is { } folder) await OpenAsync([folder]);
    }

    /// <summary>Recognizes files and opens the matching tool. With several matches the user chooses.</summary>
    public static async Task OpenAsync(IReadOnlyList<string> paths)
    {
        // A CUE sheet tells what its BIN files are.
        paths = await Task.Run(() => CueSheet.WithoutOwnFiles(paths));
        var kind = await Task.Run(() => FileInspector.Identify(paths[0]));
        var tools = AppHost.Tools.Accepting(kind).ToList();
        string name = Path.GetFileName(paths[0].TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar));
        if (tools.Count == 0)
        {
            await AppHost.Dialogs.MessageAsync(T("No matching tool"), kind == FileKind.Unknown ? T($"This program does not know the file type of {name}.") : T($"{name} is recognized as: {FileInspector.Describe(kind)}. There is no tool for it."));
            return;
        }
        string id = tools[0].Id;
        if (tools.Count > 1)
        {
            if (await AppHost.Dialogs.ShowAsync(new ToolChoiceDialog { Title = name, Kind = FileInspector.Describe(kind), Tools = tools, Width = 540 }) is not { } chosen) return;
            id = chosen.Id;
        }
        AppHost.Navigator.OpenTool(id, paths);
    }

    private static string Summarize(ConsoleId console)
    {
        int tools = AppHost.Tools.For(console).Count(), downloads = Core.Downloads.DownloadCatalog.Current.For(console).Count();
        return ListOf([T(tools, $"{tools} tool", $"{tools} tools"), T(downloads, $"{downloads} download", $"{downloads} downloads")]);
    }
}
