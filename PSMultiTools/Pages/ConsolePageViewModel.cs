using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Catalog;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Library;
using PSMultiTools.Shell;
using PSMultiTools.Tools;

namespace PSMultiTools.Pages;

/// <summary>A tab of a console page. The content is created when the tab is opened for the first time.</summary>
public sealed class ConsoleTab(string id, string title, Func<object> create)
{
    private object? content;

    public string Id => id;
    public string Title => title;
    public object Content => content ??= create();
    public bool IsCreated => content is not null;
}

/// <summary>Tools of one group.</summary>
public sealed record ToolGroupList(string Name, IReadOnlyList<ToolInfo> Tools);

/// <summary>Content of the Tools tab.</summary>
public sealed partial class ToolListViewModel(ConsoleId console, bool connected) : ObservableObject
{
    public IReadOnlyList<ToolGroupList> Groups { get; } =
        [.. AppHost.Tools.For(console).Where(t => t.NeedsConsole == connected).GroupBy(t => t.Group).OrderBy(g => g.Key).Select(g => new ToolGroupList(ToolInfo.NameOf(g.Key), [.. g.OrderBy(t => t.Title, StringComparer.CurrentCultureIgnoreCase)]))];

    [RelayCommand]
    private static void Open(ToolInfo tool) => AppHost.Navigator.OpenTool(tool.Id);
}

/// <summary>Content of the Console tab: address, extra panel and tools that need the console.</summary>
public sealed class ConnectionViewModel(ConsoleAddressViewModel? address, object? panel, ToolListViewModel tools)
{
    public ConsoleAddressViewModel? Address => address;
    public bool HasAddress => address is not null;
    public object? Panel => panel;
    public bool HasPanel => panel is not null;
    public ToolListViewModel Tools => tools;
}

/// <summary>Page of one console.</summary>
public sealed partial class ConsolePageViewModel : PageViewModel
{
    public ConsolePageViewModel(ConsoleInfo console)
    {
        Console = console;
        var tabs = new List<ConsoleTab>();
        if (ConsoleFeatures.FirstTab(console.Id) is { } first) tabs.Add(new ConsoleTab("First", T(first.Title), first.Create));
        tabs.Add(new ConsoleTab("Tools", T("Tools"), () => new ToolListViewModel(console.Id, connected: false)));
        tabs.Add(new ConsoleTab("Downloads", T("Downloads"), () => new CatalogViewModel(console.Id)));
        var panel = ConsoleFeatures.Panel(console.Id);
        if (panel is not null || AppHost.Tools.For(console.Id).Any(t => t.NeedsConsole))
            tabs.Add(new ConsoleTab("Console", T("Console"), () => new ConnectionViewModel(CreateAddress(console), panel?.Invoke(), new ToolListViewModel(console.Id, connected: true))));
        if (GuideEntry.All.Any(g => g.Console == console.Id)) tabs.Add(new ConsoleTab("Guides", T("Guides"), () => new GuidesViewModel(console.Id)));
        Tabs = tabs;
        SelectedTab = tabs[0];
    }

    public ConsoleInfo Console { get; }

    public override string Title => Console.Name;

    public override string? NavigationKey => Console.Id.ToString();

    public override bool FillsWindow => true;

    public IReadOnlyList<ConsoleTab> Tabs { get; }

    [ObservableProperty]
    public partial ConsoleTab SelectedTab { get; set; }

    /// <summary>Opens a tab by its id.</summary>
    public void ShowTab(string id) => SelectedTab = Tabs.FirstOrDefault(t => t.Id == id) ?? SelectedTab;

    /// <summary>Opens the Downloads tab with one entry selected.</summary>
    public void ShowDownload(DownloadEntry entry)
    {
        ShowTab("Downloads");
        ((CatalogViewModel)SelectedTab.Content).Show(entry);
    }

    public override void OnShown() => (SelectedTab.Content as LibraryViewModel)?.OnShown();

    public override void OnHidden() => (SelectedTab.Content as LibraryViewModel)?.OnHidden();

    private static ConsoleAddressViewModel? CreateAddress(ConsoleInfo console) => console.Id switch
    {
        ConsoleId.PS3 => new(console, AppHost.Settings.Ps3, hasPayload: false),
        ConsoleId.PS4 => new(console, AppHost.Settings.Ps4, hasPayload: true),
        ConsoleId.PS5 => new(console, AppHost.Settings.Ps5, hasPayload: true),
        _ => null,
    };
}
