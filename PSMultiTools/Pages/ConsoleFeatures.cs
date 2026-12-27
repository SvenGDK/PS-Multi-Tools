using PSMultiTools.Core.Consoles;
using PSMultiTools.Library;

namespace PSMultiTools.Pages;

/// <summary>What a console page shows besides its tools. Filled by the feature modules at the start.</summary>
public static class ConsoleFeatures
{
    private static readonly Dictionary<ConsoleId, (string Title, Func<object> Create)> FirstTabs = [];
    private static readonly Dictionary<ConsoleId, Func<object>> Panels = [];

    /// <summary>The library of a console.</summary>
    public static void AddLibrary(ConsoleId console, Func<LibraryViewModel> create) => FirstTabs.Add(console, (Mark("Library"), create));

    /// <summary>A first tab that is not a library, for example the projects of the PSX.</summary>
    public static void AddFirstTab(ConsoleId console, string title, Func<object> create) => FirstTabs.Add(console, (title, create));

    /// <summary>More content on the Console tab, below the address and above the tools.</summary>
    public static void AddConsolePanel(ConsoleId console, Func<object> create) => Panels.Add(console, create);

    internal static (string Title, Func<object> Create)? FirstTab(ConsoleId console) => FirstTabs.TryGetValue(console, out var tab) ? tab : null;

    internal static Func<object>? Panel(ConsoleId console) => Panels.GetValueOrDefault(console);
}
