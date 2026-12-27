using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Pages;
using PSMultiTools.Tools;

namespace PSMultiTools.Shell;

/// <summary>Shows pages and remembers the way back. Tools keep their state while the program runs.</summary>
public sealed partial class Navigator : ObservableObject
{
    private const int MaxHistory = 30;
    private readonly List<PageViewModel> history = [];
    private readonly Dictionary<string, ToolViewModel> openTools = [];

    [ObservableProperty]
    public partial PageViewModel? Current { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanGoBack))]
    public partial string? BackTitle { get; private set; }

    public bool CanGoBack => BackTitle is not null;

    /// <summary>Provides the page of a console. Set by the main window.</summary>
    internal Func<ConsoleId, ConsolePageViewModel>? ConsolePages { get; set; }

    /// <summary>All tools that were opened since the start. They keep their state.</summary>
    public IReadOnlyCollection<ToolViewModel> OpenTools => openTools.Values;

    /// <summary>Opens a page. Main pages from the side bar start a new history.</summary>
    public void Open(PageViewModel page, bool asMainPage = false)
    {
        if (ReferenceEquals(page, Current)) return;
        if (asMainPage) history.Clear();
        else if (Current is not null)
        {
            history.Remove(page);
            history.Add(Current);
            if (history.Count > MaxHistory) history.RemoveAt(0);
        }
        Show(page);
    }

    [RelayCommand]
    public void Back()
    {
        if (history.Count == 0) return;
        var page = history[^1];
        history.RemoveAt(history.Count - 1);
        Show(page);
    }

    /// <summary>Opens a tool by its id. <paramref name="setup"/> fills in values, for example the file of a library entry.</summary>
    public void OpenTool(string id, Action<ToolViewModel>? setup = null)
    {
        var info = AppHost.Tools.Find(id) ?? throw new ArgumentException($"There is no tool with the id {id}.", nameof(id));
        if (!openTools.TryGetValue(id, out var tool)) openTools[id] = tool = info.CreatePage();
        if (Current is not ToolViewModel) tool.OpenedFrom = Current?.NavigationKey;
        if (tool.IsBusy && setup is not null) AppHost.Toasts.Info(T($"{info.Title} is still running. The new selection was not applied."));
        else setup?.Invoke(tool);
        AppHost.SettingsStore.Update(s =>
        {
            s.RecentTools.Remove(id);
            s.RecentTools.Insert(0, id);
            if (s.RecentTools.Count > 8) s.RecentTools.RemoveRange(8, s.RecentTools.Count - 8);
        });
        Open(tool);
    }

    /// <summary>Opens the page of a console and returns it, for example to add a folder to its library. Null in programs without a main window.</summary>
    public ConsolePageViewModel? OpenConsole(ConsoleId console)
    {
        if (ConsolePages?.Invoke(console) is not { } page) return null;
        Open(page);
        return page;
    }

    /// <summary>Opens a tool with files that were dropped or chosen.</summary>
    public void OpenTool(string id, IReadOnlyList<string> files) => OpenTool(id, tool => tool.UseFiles(files));

    /// <summary>Forgets all pages, so they are created again in another language. Tools with a running job stay.</summary>
    internal void Forget()
    {
        Current?.OnHidden();
        history.Clear();
        foreach (string id in openTools.Where(t => !t.Value.IsBusy).Select(t => t.Key).ToList()) openTools.Remove(id);
        (Current, BackTitle) = (null, null);
    }

    private void Show(PageViewModel page)
    {
        Current?.OnHidden();
        Current = page;
        BackTitle = history.Count > 0 ? history[^1].Title : null;
        page.OnShown();
    }
}
