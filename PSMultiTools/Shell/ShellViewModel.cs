using System.Collections.ObjectModel;
using System.ComponentModel;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Dialogs;
using PSMultiTools.Pages;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Shell;

/// <summary>One entry of the side bar.</summary>
public sealed partial class NavigationItem(string key, string label, string? icon, Bitmap? picture, Func<PageViewModel> open) : ObservableObject
{
    public string Key => key;
    public string Label => label;
    public string? Icon => icon;
    public Bitmap? Picture => picture;
    public bool HasPicture => picture is not null;
    public bool HasIcon => icon is not null;

    /// <summary>Number shown behind the label, 0 hides it.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasBadge))]
    public partial int Badge { get; set; }

    public bool HasBadge => Badge > 0;

    [ObservableProperty]
    public partial bool IsSelected { get; set; }

    [RelayCommand]
    private void Open() => AppHost.Navigator.Open(open(), asMainPage: true);
}

/// <summary>The main window: side bar, current page, dialogs, toasts and search.</summary>
public sealed partial class ShellViewModel : ObservableObject
{
    private readonly Dictionary<ConsoleId, ConsolePageViewModel> consolePages = [];
    private readonly HomePageViewModel home;
    private readonly ActivityPageViewModel activity = new();
    private readonly SettingsPageViewModel settings = new();
    private readonly AboutPageViewModel about = new();

    public ShellViewModel()
    {
        home = new HomePageViewModel(this);
        MainItems = [new("Home", T("Home"), "Icon.House", null, () => home), new("Activity", T("Activity"), "Icon.ArrowUpDown", null, () => activity)];
        ConsoleItems = [.. ConsoleInfo.All.Select(c => new NavigationItem(c.Id.ToString(), c.Name, null, c.Picture, () => Console(c.Id)))];
        BottomItems = [new("Settings", T("Settings"), "Icon.Settings", null, () => settings), new("About", T("About"), "Icon.Info", null, () => about)];
        Search = new SearchViewModel(this);
        AppHost.Navigator.Listen(this, static (shell, name) => { if (name == nameof(Shell.Navigator.Current)) shell.ShowSelection(); });
        AppHost.Navigator.ConsolePages = Console;
        AppHost.Activity.Listen(this, static (shell, _) => shell.MainItems[1].Badge = AppHost.Activity.RunningCount);
        MainItems[1].Badge = AppHost.Activity.RunningCount;
        AppHost.Navigator.Open(home, asMainPage: true);
    }

    public Navigator Navigator => AppHost.Navigator;
    public DialogService Dialogs => AppHost.Dialogs;
    public ToastService Toasts => AppHost.Toasts;
    public SearchViewModel Search { get; }

    /// <summary>Texts of the window itself. It stays open when the language changes, everything else is created again.</summary>
    public string ConsolesTitle { get; } = T("Consoles");
    public string DropHint { get; } = T("Drop to open");
    public string SearchHint { get; } = T("Search tools, downloads and consoles");
    public string NothingFound { get; } = T("Nothing found.");

    public ObservableCollection<NavigationItem> MainItems { get; }
    public ObservableCollection<NavigationItem> ConsoleItems { get; }
    public ObservableCollection<NavigationItem> BottomItems { get; }

    /// <summary>The page of a console. It is created once and keeps its loaded library.</summary>
    public ConsolePageViewModel Console(ConsoleId id)
    {
        if (!consolePages.TryGetValue(id, out var page)) consolePages[id] = page = new ConsolePageViewModel(ConsoleInfo.Of(id));
        return page;
    }

    public AboutPageViewModel About => about;

    [RelayCommand]
    private void OpenSearch() => Search.Open();

    private void ShowSelection()
    {
        string? key = Navigator.Current?.NavigationKey;
        foreach (var item in MainItems.Concat(ConsoleItems).Concat(BottomItems)) item.IsSelected = item.Key == key;
    }
}
