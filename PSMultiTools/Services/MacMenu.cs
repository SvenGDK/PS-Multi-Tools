using Avalonia.Controls;
using Avalonia.Input;
using PSMultiTools.Core.App;

namespace PSMultiTools.Services;

/// <summary>
/// The menu with the name of the program at the top of the screen of macOS. It has to exist before the first window, because Avalonia then adds
/// the usual entries, such as the one for quitting. Avalonia only knows their English names.
/// </summary>
internal sealed class MacMenu
{
    private readonly Dictionary<NativeMenuItem, Func<string>> names = [];

    /// <param name="openPage">Opens "About" or "Settings".</param>
    public MacMenu(Action<string> openPage)
    {
        var about = new NativeMenuItem();
        var settings = new NativeMenuItem { Gesture = new KeyGesture(Key.OemComma, KeyModifiers.Meta) };
        about.Click += (_, _) => openPage("About");
        settings.Click += (_, _) => openPage("Settings");
        (names[about], names[settings]) = (() => T($"About {AppInfo.Name}"), () => T("Settings…"));
        Menu = [about, new NativeMenuItemSeparator(), settings];
        Translate();
    }

    public NativeMenu Menu { get; }

    /// <summary>Writes all entries in the language of the program.</summary>
    public void Translate()
    {
        foreach (var item in Menu.Items.OfType<NativeMenuItem>().Where(i => i is not NativeMenuItemSeparator))
        {
            if (!names.ContainsKey(item) && NameOf(item.Header) is { } name) names[item] = name;
            if (names.TryGetValue(item, out var translated)) item.Header = translated();
        }
    }

    private static Func<string>? NameOf(string? english) => english switch
    {
        "Services" => () => T("Services", "menu of macOS"),
        "Hide Others" => () => T("Hide others", "menu of macOS"),
        "Show All" => () => T("Show all", "menu of macOS"),
        not null when english.StartsWith("Hide", StringComparison.Ordinal) => () => T($"Hide {AppInfo.Name}"),
        not null when english.StartsWith("Quit", StringComparison.Ordinal) => () => T($"Quit {AppInfo.Name}"),
        _ => null,
    };
}
