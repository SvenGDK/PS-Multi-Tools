using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Tools;

namespace PSMultiTools.Shell;

/// <summary>A hit of the search.</summary>
public sealed record SearchHit(string Title, string Detail, string Icon, string Kind, Action Open)
{
    public override string ToString() => ListOf([Title, Detail, Kind]);
}

/// <summary>Search over all tools, downloads and consoles, opened with Ctrl+K, on macOS with Cmd+K.</summary>
public sealed partial class SearchViewModel(ShellViewModel shell) : ObservableObject
{
    private const int MaxHits = 40;

    [ObservableProperty]
    public partial bool IsOpen { get; private set; }

    [ObservableProperty]
    public partial string Text { get; set; } = "";

    [ObservableProperty]
    public partial SearchHit? Selected { get; set; }

    public ObservableCollection<SearchHit> Hits { get; } = [];

    public bool HasNoHits => Text.Trim().Length > 0 && Hits.Count == 0;

    public void Open()
    {
        Text = "";
        Fill();
        IsOpen = true;
    }

    [RelayCommand]
    public void Close() => IsOpen = false;

    [RelayCommand]
    private void Choose(SearchHit? hit)
    {
        if ((hit ?? Selected) is not { } chosen) return;
        IsOpen = false;
        chosen.Open();
    }

    public void MoveSelection(int offset)
    {
        if (Hits.Count == 0) return;
        int index = Selected is null ? 0 : Hits.IndexOf(Selected) + offset;
        Selected = Hits[Math.Clamp(index, 0, Hits.Count - 1)];
    }

    partial void OnTextChanged(string value) => Fill();

    private void Fill()
    {
        Hits.Clear();
        string text = Text.Trim();
        foreach (var hit in (text.Length == 0 ? Suggestions() : SearchWords.Find(text, Find)).Take(MaxHits)) Hits.Add(hit);
        Selected = Hits.FirstOrDefault();
        OnPropertyChanged(nameof(HasNoHits));
    }

    private IEnumerable<SearchHit> Suggestions()
        => AppHost.Settings.RecentTools.Select(AppHost.Tools.Find).OfType<ToolInfo>().Select(ToHit).Concat(ConsoleInfo.All.Select(ToHit));

    private IEnumerable<SearchHit> Find(SearchWords words)
    {
        var consoles = ConsoleInfo.All.Where(c => words.FitIn($"{c.Name} {c.FullName}")).Select(ToHit);
        var tools = AppHost.Tools.Search(words).Select(ToHit);
        var downloads = DownloadCatalog.Current.Search(words).Select(d => new SearchHit(T(d.Title), ListOf([ConsoleInfo.Of(d.Console).Name, T(d.Category)]), "Icon.Download", T("Download", "a file that can be downloaded"), () =>
        {
            var page = shell.Console(d.Console);
            AppHost.Navigator.Open(page, asMainPage: true);
            page.ShowDownload(d);
        }));
        return consoles.Concat(tools).Concat(downloads);
    }

    private static SearchHit ToHit(ToolInfo tool) => new(tool.Title, tool.ConsolesText, tool.Icon, T("Tool"), () => AppHost.Navigator.OpenTool(tool.Id));

    private SearchHit ToHit(ConsoleInfo console) => new(console.FullName, console.Description, "Icon.Gamepad2", T("Console"), () => AppHost.Navigator.Open(shell.Console(console.Id), asMainPage: true));
}
