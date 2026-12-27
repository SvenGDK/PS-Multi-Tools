using System.Globalization;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Payloads;

/// <summary>A payload whose settings are written into its C source before it is built.</summary>
/// <param name="SourcePath">Source file in the repository.</param>
/// <param name="Workflow">File name of the workflow in .github/workflows.</param>
/// <param name="DownloadName">Name of the finished ZIP file.</param>
public abstract record PayloadSource(string Name, string SourcePath, string Workflow, string DownloadName)
{
    /// <summary>Returns the source with the chosen settings. Settings of an earlier build are replaced.</summary>
    public abstract string Apply(string source);

    protected static string Replace(string source, Regex pattern, string value, string what)
        => pattern.IsMatch(source) ? pattern.Replace(source, m => m.Groups[1].Value + value + m.Groups[3].Value) : throw Missing(what);

    /// <summary>Puts one of several known lines in place of the one in the source.</summary>
    protected static string Choose(string source, string wanted, string what, params ReadOnlySpan<string> known)
    {
        foreach (string line in known) if (source.Contains(line, StringComparison.Ordinal)) return source.Replace(line, wanted, StringComparison.Ordinal);
        throw Missing(what);
    }

    private static UserException Missing(string what) => new(T($"The source in the repository does not have the setting \"{what}\". It is not the version that this page knows."));
}

/// <summary>PS5 SELF decrypter: dumps decrypted programs of the running game or of the system.</summary>
/// <param name="Host">Computer that receives the messages, null to leave it as it is.</param>
/// <param name="ToUsb">True for a USB drive, false for the internal storage.</param>
/// <param name="WithSystem">Also the kernel files and the libraries of the system.</param>
public sealed partial record SelfDecrypterSource(string? Host, int? Port, bool ToUsb, bool WithSystem)
    : PayloadSource(T("PS5 SELF decrypter"), "PS5-SELF-Decrypter/source/main.c", "ps5_self_decrypter.yml", "ps5-self-decrypter-payload.zip")
{
    private const string Anchor = "SOCK_LOG(sock, \"[+] got auth manager: %lu\\n\", authmgr_handle);";
    private const string Internal = "dump(sock, authmgr_handle, &offsets, \"/data/dump\");";
    private const string Usb = "dump(sock, authmgr_handle, &offsets, \"/mnt/usb0/PS5\");";

    private static readonly string[] SystemFolders =
    [
        "dump_queue_add_dir(sock, \"/\", 0);", "dump_queue_add_dir(sock, \"/system_ex/common_ex/lib\", 0);", "dump_queue_add_dir(sock, \"/system/common/lib\", 0);",
        "dump_queue_add_dir(sock, \"/system/priv/lib\", 0);", "dump_queue_add_dir(sock, \"/system/vsh\", 1);", "dump_queue_add_dir(sock, \"/system/sys\", 0);",
    ];

    public override string Apply(string source)
    {
        if (Host is not null) source = Replace(source, HostLine(), $"\"{Host}\"", "PC_IP");
        if (Port is { } port) source = Replace(source, PortLine(), port.ToString(CultureInfo.InvariantCulture), "PC_PORT");
        source = Choose(source, ToUsb ? Usb : Internal, T("dump folder"), Internal, Usb);

        string lineEnd = source.Contains("\r\n", StringComparison.Ordinal) ? "\r\n" : "\n";
        var lines = source.Split(lineEnd).Where(l => !SystemFolders.Contains(l.Trim())).ToList();
        if (WithSystem)
        {
            int at = lines.FindIndex(l => l.Contains(Anchor, StringComparison.Ordinal));
            if (at < 0) throw new UserException(T("The source in the repository has no place for the system folders. It is not the version that this page knows."));
            lines.InsertRange(at + 1, SystemFolders.Select(f => "    " + f));
        }
        return string.Join(lineEnd, lines);
    }

    [GeneratedRegex("""^([ \t]*#define[ \t]+PC_IP[ \t]+)("[^"]*")()""", RegexOptions.Multiline | RegexOptions.CultureInvariant)]
    private static partial Regex HostLine();

    [GeneratedRegex(@"^([ \t]*#define[ \t]+PC_PORT[ \t]+)(\d+)()", RegexOptions.Multiline | RegexOptions.CultureInvariant)]
    private static partial Regex PortLine();
}

/// <summary>Where the title stands on the icon.</summary>
public enum TitlePlace
{
    Bottom,
    Top,
    Left,
    Right,
}

/// <summary>App titles: draws the name of each app on its icon.</summary>
public sealed partial record AppTitleSource(int FontSize, TitlePlace Place) : PayloadSource(T("App titles"), "app_title/main.c", "app_title.yml", "app_title_payload.zip")
{
    private const string BottomLine = "int x = (w - total_w)/2, y = ascent + 10;";
    private const string TopLine = "int x = (w - total_w)/2, y = 10;";
    private const string CenterCall = "draw_text(img,w,h,e->d_name);";
    private const string LeftCall = "draw_text_left(img,w,h,e->d_name);";
    private const string RightCall = "draw_text_right(img,w,h,e->d_name);";

    public override string Apply(string source)
    {
        source = Replace(source, FontLine(), FontSize.ToString(CultureInfo.InvariantCulture), T("font size"));
        source = Choose(source, Place == TitlePlace.Top ? TopLine : BottomLine, T("text position"), BottomLine, TopLine);
        return Choose(source, Place switch { TitlePlace.Left => LeftCall, TitlePlace.Right => RightCall, _ => CenterCall }, T("text alignment"), CenterCall, LeftCall, RightCall);
    }

    [GeneratedRegex(@"(float\s+scale\s*=\s*stbtt_ScaleForPixelHeight\(&fi,\s*)(\d+)(\s*\);)", RegexOptions.CultureInvariant)]
    private static partial Regex FontLine();
}
