using System.Text;

namespace PSMultiTools.Core.Psx.Projects;

/// <summary>icon.sys: title, subtitle and the question before the deletion, as the menu of the console shows them.</summary>
public sealed class IconSys
{
    /// <summary>The partition header has room for 512 bytes. hdl_dump leaves a larger file out without an error.</summary>
    public const int MaxSize = 512;

    private const string Template = """
        PS2X
        title0=
        title1=
        bgcola=0
        bgcol0=0,0,0
        bgcol1=0,0,0
        bgcol2=0,0,0
        bgcol3=0,0,0
        lightdir0=1.0,-1.0,1.0
        lightdir1=-1.0,1.0,-1.0
        lightdir2=0.0,0.0,0.0
        lightcolamb=64,64,64
        lightcol0=64,64,64
        lightcol1=16,16,16
        lightcol2=0,0,0
        uninstallmes0=
        uninstallmes1=
        uninstallmes2=
        """;

    private readonly TextLines text;

    public IconSys() : this(TextLines.Parse(Template, "=")) { }

    private IconSys(TextLines text) => this.text = text;

    public string Title { get => text["title0"] ?? ""; set => text["title0"] = value; }

    public string Subtitle { get => text["title1"] ?? ""; set => text["title1"] = value; }

    public string UninstallMessage { get => text["uninstallmes0"] ?? ""; set => text["uninstallmes0"] = value; }

    /// <summary>Bytes that are left for the three texts.</summary>
    public int Remaining => MaxSize - ToBytes().Length;

    /// <summary>Reads any text. Files that are no icon.sys of the hard drive give empty values.</summary>
    public static IconSys Parse(ReadOnlySpan<byte> data) => data.StartsWith("PS2X"u8) ? new IconSys(TextLines.Parse(Encoding.UTF8.GetString(data).TrimEnd('\0'), "=")) : new IconSys();

    public byte[] ToBytes() => text.ToBytes();
}
