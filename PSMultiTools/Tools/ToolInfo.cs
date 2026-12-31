using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Tools;

/// <summary>Headings on the tools page. The order here is the order on the page.</summary>
public enum ToolGroup
{
    Packages,
    DiscImages,
    Editors,
    Files,
    Sound,
    Drives,
    Connection,
    System,
}

/// <summary>Describes a tool: where it is listed, how it is found and how its page is created.</summary>
public sealed class ToolInfo
{
    /// <summary>Unique name such as "ps3.iso". Used for links between pages and for the list of recent tools.</summary>
    public required string Id { get; init; }

    public required string Title { get => T(field); init; }

    /// <summary>One sentence that says what the tool does.</summary>
    public required string Description { get => T(field); init; }

    /// <summary>Icon resource, for example "Icon.Disc3".</summary>
    public required string Icon { get; init; }

    public required ToolGroup Group { get; init; }

    /// <summary>Consoles that list the tool. Empty for a tool that belongs to the program itself.</summary>
    public required ConsoleId[] Consoles { get; init; }

    /// <summary>Creates the view model of the page.</summary>
    public required Func<ToolViewModel> Create { get; init; }

    /// <summary>More words for the search.</summary>
    public string Keywords { get; init; } = "";

    /// <summary>Files the tool can open. They are offered when such a file is dropped on the window.</summary>
    public FileKind[] Accepts { get; init; } = [];

    /// <summary>True when the tool talks to a console. These tools are listed on the Console tab.</summary>
    public bool NeedsConsole => Group == ToolGroup.Connection;

    public string ConsolesText => Consoles.Length == 0 ? "PS Multi Tools" : ListOf(Consoles.Select(c => ConsoleInfo.Of(c).Name));

    /// <summary>Resource names of the icon colors.</summary>
    public string TintKey => Group switch
    {
        ToolGroup.Packages => "Tint.Blue",
        ToolGroup.Editors => "Tint.Violet",
        ToolGroup.Connection => "Tint.Teal",
        ToolGroup.DiscImages or ToolGroup.Drives => "Tint.Amber",
        ToolGroup.Sound => "Tint.Rose",
        _ => "Tint.Blue",
    };

    internal ToolViewModel CreatePage()
    {
        var page = Create();
        page.Info = this;
        return page;
    }

    public static string NameOf(ToolGroup group) => group switch
    {
        ToolGroup.Packages => T("Packages"),
        ToolGroup.DiscImages => T("Disc images"),
        ToolGroup.Editors => T("Editors"),
        ToolGroup.Files => T("Files"),
        ToolGroup.Sound => T("Sound and pictures"),
        ToolGroup.Drives => T("Drives and memory cards"),
        ToolGroup.Connection => T("Console connection"),
        _ => T("System files"),
    };
}
