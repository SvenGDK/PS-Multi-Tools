using Avalonia;
using Avalonia.Platform;
using Avalonia.Styling;
using PSMultiTools.Core.App;

namespace PSMultiTools.Theme;

/// <summary>A theme the user can choose in the settings.</summary>
public sealed record ThemeChoice(string Id, string Name, string Description, ThemeVariant Variant)
{
    public string Name { get => T(field); init; } = Name;

    public string Description { get => T(field); init; } = Description;
}

/// <summary>The four looks of the program. The dark ones inherit everything they do not define from the dark Fluent theme.</summary>
public static class AppThemes
{
    public static ThemeVariant Midnight { get; } = new("Midnight", ThemeVariant.Dark);
    public static ThemeVariant Graphite { get; } = new("Graphite", ThemeVariant.Dark);
    public static ThemeVariant DeepBlue { get; } = new("DeepBlue", ThemeVariant.Dark);

    public static IReadOnlyList<ThemeChoice> All { get; } =
    [
        new("Midnight", Mark("Midnight"), Mark("Dark navy with blue tiles"), Midnight),
        new("Graphite", Mark("Graphite"), Mark("Neutral gray, tool icons colored by group"), Graphite),
        new("DeepBlue", Mark("Deep blue"), Mark("Blue gradient behind translucent cards"), DeepBlue),
        new("Light", Mark("Light"), Mark("Bright surfaces for daylight"), ThemeVariant.Light),
    ];

    public static ThemeChoice Find(string id) => All.FirstOrDefault(t => t.Id.Equals(id, StringComparison.OrdinalIgnoreCase)) ?? All[0];

    /// <summary>Applies the chosen theme. With "follow system" a bright system switches to the light theme.</summary>
    public static void Apply(Application app, AppSettings settings)
    {
        var chosen = Find(settings.Theme).Variant;
        if (settings.FollowSystemTheme && app.PlatformSettings?.GetColorValues().ThemeVariant is { } system)
        {
            if (system == PlatformThemeVariant.Light) chosen = ThemeVariant.Light;
            else if (chosen == ThemeVariant.Light) chosen = Midnight;
        }
        app.RequestedThemeVariant = chosen;
    }
}
