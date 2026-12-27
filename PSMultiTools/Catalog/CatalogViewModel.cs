using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Services;

namespace PSMultiTools.Catalog;

/// <summary>One line of the download list.</summary>
public sealed partial class CatalogItem(DownloadEntry entry) : ObservableObject
{
    public DownloadEntry Entry => entry;
    public string Title => T(entry.Title);
    public override string ToString() => Title;
    /// <summary>Category and author below the title.</summary>
    public string Origin => entry.Author.Length > 0 ? T($"{T(entry.Category)} by {entry.Author}") : T(entry.Category);
    public string Category => entry.Category;
    public string Source => entry.Source;
    public string? Note => T(entry.Note);
    public bool HasNote => entry.Note is not null;
    public string SizeText => entry.Size > 0 ? ByteSize.Format(entry.Size) : "";
    public string? System => entry.System;
    public bool HasSystem => entry.System is not null;
    public bool HasPage => entry.Page is not null;

    [ObservableProperty]
    public partial string Version { get; set; } = entry.Version;

    /// <summary>True while the address is looked up.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanDownload))]
    public partial bool IsPreparing { get; set; }

    public bool CanDownload => !IsPreparing;

    /// <summary>The search knows the English words, too.</summary>
    public bool Has(SearchWords words) => words.FitIn($"{Title} {entry.Title} {entry.Author} {Version} {T(Category)} {Category} {Note} {System}");

    [ObservableProperty]
    public partial bool IsHighlighted { get; set; }
}

/// <summary>A filter button with the number of its entries.</summary>
public sealed partial class FilterOption(string name, int count) : ObservableObject
{
    public string Name => name;
    public string Label => $"{T(name)} ({count})";

    [ObservableProperty]
    public partial bool IsSelected { get; set; }
}

/// <summary>The Downloads tab of a console.</summary>
public sealed partial class CatalogViewModel : ObservableObject
{
    [Text]
    private const string All = "All";
    private readonly List<CatalogItem> items;

    public CatalogViewModel(ConsoleId console)
    {
        items = [.. DownloadCatalog.Current.For(console).Select(e => new CatalogItem(e))];
        Filters = [new FilterOption(All, items.Count) { IsSelected = true }, .. items.GroupBy(i => i.Category).Select(g => new FilterOption(g.Key, g.Count()))];
        Refresh();
    }

    /// <summary>The own server address of the settings, or the one of this build.</summary>
    public static string? Mirror => AppHost.Settings.Values.GetValueOrDefault(DownloadCatalog.MirrorKey) is { Length: > 0 } own ? own : DownloadCatalog.MirrorAddress;

    public IReadOnlyList<FilterOption> Filters { get; }

    public ObservableCollection<CatalogItem> Visible { get; } = [];

    [ObservableProperty]
    public partial string Search { get; set; } = "";

    public bool IsEmpty => Visible.Count == 0;

    /// <summary>Raised when a line should be scrolled into view.</summary>
    public event Action<CatalogItem>? Focus;

    partial void OnSearchChanged(string value) => Refresh();

    /// <summary>Shows one entry, used by the search of the window.</summary>
    public void Show(DownloadEntry entry)
    {
        Search = "";
        SelectFilter(Filters[0]);
        foreach (var item in items) item.IsHighlighted = ReferenceEquals(item.Entry, entry);
        if (items.Find(i => i.IsHighlighted) is { } found) Focus?.Invoke(found);
    }

    [RelayCommand]
    private void SelectFilter(FilterOption filter)
    {
        foreach (var option in Filters) option.IsSelected = ReferenceEquals(option, filter);
        Refresh();
    }

    [RelayCommand]
    private static async Task DownloadAsync(CatalogItem item)
    {
        item.IsPreparing = true;
        ResolvedDownload resolved;
        try
        {
            string? mirror = Mirror;
            resolved = await Task.Run(() => DownloadResolver.ResolveAsync(item.Entry, mirror, CancellationToken.None));
            if (resolved.Version.Length > 0) item.Version = resolved.Version;
        }
        catch (Exception ex)
        {
            AppLog.Error($"{item.Title} could not be looked up", ex);
            AppHost.Toasts.Error(Titled(item.Title, UserException.Describe(ex)));
            return;
        }
        finally { item.IsPreparing = false; }
        string title = resolved.Version.Length > 0 && !item.Title.Contains(resolved.Version, StringComparison.Ordinal) ? $"{item.Title} {resolved.Version}" : item.Title;
        await AppHost.Downloads.StartAsync(new DownloadRequest(resolved.Url, title) { FileName = resolved.FileName ?? item.Entry.FileName, Sha256 = resolved.Sha256 });
    }

    [RelayCommand]
    private static void OpenPage(CatalogItem item)
    {
        if (item.Entry.Page is { } page) SystemOpen.Url(page);
    }

    private void Refresh()
    {
        string category = Filters.First(f => f.IsSelected).Name;
        List<CatalogItem> wanted = [.. items.Where(i => category == All || i.Category == category)];
        Visible.Clear();
        foreach (var item in Search.Trim().Length == 0 ? wanted : SearchWords.Find(Search, words => wanted.Where(i => i.Has(words)))) Visible.Add(item);
        OnPropertyChanged(nameof(IsEmpty));
    }
}

/// <summary>One line of the Guides tab.</summary>
public sealed record GuideItem(string Title, string Text, string? Url, string? Value);

/// <summary>Entries of the Guides tab below one heading.</summary>
public sealed record GuideSection(string Name, IReadOnlyList<GuideItem> Entries);

/// <summary>The Guides tab: exploit pages, host addresses and DNS values.</summary>
public sealed partial class GuidesViewModel : ObservableObject
{
    public GuidesViewModel(ConsoleId console)
    {
        string? mirror = CatalogViewModel.Mirror;
        Sections =
        [
            .. GuideEntry.All.Where(g => g.Console == console)
                .Select(g => (Section: T(g.Section), Item: new GuideItem(T(g.Title), T(g.Text), g.Url, DownloadCatalog.ExpandMirror(g.Value, mirror))))
                .Where(g => g.Item.Url is not null || g.Item.Value is not null)
                .GroupBy(g => g.Section).Select(g => new GuideSection(g.Key, [.. g.Select(e => e.Item)])),
        ];
    }

    public IReadOnlyList<GuideSection> Sections { get; }

    [RelayCommand]
    private static void Open(GuideItem entry)
    {
        if (entry.Url is { } url) SystemOpen.Url(url);
    }

    [RelayCommand]
    private static async Task CopyAsync(GuideItem entry)
    {
        if (entry.Value is { } value && await SystemClipboard.SetTextAsync(value)) AppHost.Toasts.Info(T($"{value} was copied."));
    }
}
