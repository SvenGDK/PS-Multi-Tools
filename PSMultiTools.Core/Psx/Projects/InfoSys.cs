using System.Text;

namespace PSMultiTools.Core.Psx.Projects;

/// <summary>res\info.sys: the information page of a game or program in the menu of the PSX.</summary>
public sealed class InfoSys
{
    private const string Template = """
        title =
        title_id =
        title_sub_id = 0
        release_date =
        developer_id =
        publisher_id =
        note =
        content_web =
        image_topviewflag = 0
        image_type = 0
        image_count = 1
        image_viewsec = 600
        copyright_viewflag = 0
        copyright_imgcount = 1
        genre =
        parental_lock = 1
        effective_date = 0
        expire_date = 0
        area =
        violence_flag = 0
        content_type = 255
        content_subtype = 0
        """;

    private readonly TextLines text;

    public InfoSys() : this(TextLines.Parse(Template, " = "))
    {
        // Earlier versions wrote a space after the "=" also for empty values.
        foreach (string key in (string[])["title", "title_id", "release_date", "developer_id", "publisher_id", "note", "content_web", "genre", "area"]) text[key] = "";
    }

    private InfoSys(TextLines text) => this.text = text;

    public string Title { get => Get("title"); set => text["title"] = value; }
    public string TitleId { get => Get("title_id"); set => text["title_id"] = value; }

    /// <summary>The menu shows the id or subtitle below the title.</summary>
    public bool ShowSubtitle { get => Flag("title_sub_id"); set => text["title_sub_id"] = value ? "1" : "0"; }
    public string ReleaseDate { get => Get("release_date"); set => text["release_date"] = value; }
    public string Developer { get => Get("developer_id"); set => text["developer_id"] = value; }
    public string Publisher { get => Get("publisher_id"); set => text["publisher_id"] = value; }
    public string Note { get => Get("note"); set => text["note"] = value; }
    public string Website { get => Get("content_web"); set => text["content_web"] = value; }
    public bool ShowCopyright { get => Flag("copyright_viewflag"); set => text["copyright_viewflag"] = value ? "1" : "0"; }
    public string Genre { get => Get("genre"); set => text["genre"] = value; }

    /// <summary>"E" for Europe, "U" for America, "J" for Japan.</summary>
    public string Area { get => Get("area"); set => text["area"] = value; }

    public static InfoSys Parse(ReadOnlySpan<byte> data) => new(TextLines.Parse(Encoding.UTF8.GetString(data), " = "));

    public byte[] ToBytes() => text.ToBytes();

    private string Get(string key) => text[key] ?? "";

    private bool Flag(string key) => text[key] is { Length: > 0 } value && value != "0";
}
