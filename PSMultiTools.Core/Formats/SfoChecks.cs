using System.Text.RegularExpressions;

namespace PSMultiTools.Core.Formats;

/// <summary>Finds values a console will not accept. The file can be saved anyway.</summary>
public static partial class SfoChecks
{
    /// <summary>A hint about the value of a key, or null when it looks right.</summary>
    public static string? Check(SfoFile sfo, string key)
    {
        if (sfo.Find(key) is not { IsNumber: false } entry) return null;
        string text = entry.Text;
        if (text.Length == 0) return key is "TITLE" or "TITLE_ID" or "CATEGORY" or "DISC_ID" ? T("This value should not be empty.") : null;
        return key switch
        {
            "TITLE_ID" or "DISC_ID" => TitleId().IsMatch(text) || text is "MSTKUPDATE" ? null : T("Expected: four letters and five digits."),
            "CONTENT_ID" when !ContentId().IsMatch(text) => text.Length == 36 ? T("Expected a format such as EP0001-ABCD00001_00-0000000000000000.") : T($"A content ID has 36 characters, but this one has {text.Length}."),
            "CONTENT_ID" when sfo.Text("TITLE_ID") is { Length: 9 } id && text.Substring(7, 9) != id => T($"The title ID in it is {text.Substring(7, 9)}, but the parameter TITLE_ID is {id}."),
            "VERSION" or "APP_VER" or "TARGET_APP_VER" => LongVersion().IsMatch(text) ? null : T("Expected a format such as 01.00."),
            "DISC_VERSION" or "PSP_SYSTEM_VER" => ShortVersion().IsMatch(text) ? null : T("Expected a format such as 1.00."),
            "PS3_SYSTEM_VER" => Ps3Firmware().IsMatch(text) ? null : T("Expected a format such as 04.8000."),
            "PSP2_DISP_VER" => VitaFirmware().IsMatch(text) ? null : T("Expected a format such as 03.600."),
            "NP_COMMUNICATION_ID" => CommunicationId().IsMatch(text) ? null : T("Expected a format such as NPWR00001_00."),
            _ => null,
        };
    }

    [GeneratedRegex(@"^[A-Z]{4}\d{5}$")]
    private static partial Regex TitleId();

    [GeneratedRegex(@"^[A-Z]{2}[A-Z0-9]{4}-[A-Z0-9]{9}_\d{2}-[A-Z0-9_]{16}$")]
    private static partial Regex ContentId();

    [GeneratedRegex(@"^\d\d\.\d\d$")]
    private static partial Regex LongVersion();

    [GeneratedRegex(@"^\d\.\d\d$")]
    private static partial Regex ShortVersion();

    [GeneratedRegex(@"^\d\d\.\d{4}$")]
    private static partial Regex Ps3Firmware();

    [GeneratedRegex(@"^\d\d\.\d{3}$")]
    private static partial Regex VitaFirmware();

    [GeneratedRegex(@"^NPWR\d{5}_\d\d$")]
    private static partial Regex CommunicationId();
}
