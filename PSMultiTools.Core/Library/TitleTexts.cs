using System.Globalization;

namespace PSMultiTools.Core.Library;

/// <summary>Turns ids and version numbers of PS4, PSP and PS Vita into readable texts.</summary>
public static class TitleTexts
{
    /// <summary>"01.09" becomes "1.09", "03.6000" and "02.600" become "3.60" and "2.60".</summary>
    public static string Version(string version)
    {
        string[] parts = version.Trim().Split('.');
        if (parts.Length != 2 || !int.TryParse(parts[0], NumberStyles.None, CultureInfo.InvariantCulture, out int major) || !parts[1].All(char.IsAsciiDigit)) return version.Trim();
        string minor = parts[1].Length > 2 && parts[1].AsSpan(2).TrimEnd('0').Length == 0 ? parts[1][..2] : parts[1];
        return $"{major}.{minor}";
    }

    /// <summary>System version of the PS4, stored as decimal digits: 0x05050000 becomes "5.05". "" for 0.</summary>
    public static string Ps4Firmware(long? value) => value is > 0 and var number ? string.Create(CultureInfo.InvariantCulture, $"{(number >> 24) & 0xFF:X}.{(number >> 16) & 0xFF:X2}") : "";

    /// <summary>Region by the first letter of a content ID such as EP0001-CUSA00001_00-....</summary>
    public static string ContentIdRegion(string contentId) => contentId switch
    {
        ['I', 'V', ..] => Mark("Homebrew"),
        ['U', 'P', ..] => "USA",
        ['E', 'P', ..] => Mark("Europe"),
        ['J', 'P', ..] => Mark("Japan"),
        ['H' or 'A', 'P', ..] => Mark("Asia"),
        ['K', 'P', ..] => Mark("Korea"),
        ['I', 'P', ..] => Mark("International"),
        _ => "",
    };

    /// <summary>Region of a PSP or PS1 id by its third letter: ULES, NPUG, SLPM.</summary>
    public static string PspRegion(string discId) => discId.Length < 4 || !discId.AsSpan(0, 4).ContainsOnlyLetters() ? "" : char.ToUpperInvariant(discId[2]) switch
    {
        'E' => Mark("Europe"),
        'U' => "USA",
        'J' or 'P' => Mark("Japan"),
        'A' or 'H' => Mark("Asia"),
        'K' => Mark("Korea"),
        _ => "",
    };

    /// <summary>Region of a PS Vita title ID.</summary>
    public static string VitaRegion(string titleId) => titleId.Length < 4 ? "" : titleId[..4].ToUpperInvariant() switch
    {
        "PCSA" or "PCSE" => "USA",
        "PCSB" or "PCSF" => Mark("Europe"),
        "PCSC" or "PCSG" => Mark("Japan"),
        "PCSD" or "PCSH" => Mark("Asia"),
        "PCSI" => Mark("International"),
        _ => "",
    };

    /// <summary>CATEGORY of a PS4 application or package.</summary>
    public static string Ps4Category(string category) => category switch
    {
        "ac" => T("Add-on"),
        "bd" => T("Blu-ray disc"),
        "gc" => T("Game content"),
        "gd" => T("Game"),
        "gda" => T("System app"),
        "gdc" => T("Large app"),
        "gdd" => T("Background app"),
        "gde" => T("Mini app or video service"),
        "gdk" => T("Video service, web app"),
        "gdl" => T("PS Cloud beta app"),
        "gdO" => T("PS2 classic"),
        "gp" => T("Update"),
        "gpc" => T("Update of a large app"),
        "gpd" => T("Update of a background app"),
        "gpe" => T("Update of a mini app"),
        "gpk" => T("Update of a web app"),
        "gpl" => T("Update of a PS Cloud beta app"),
        "la" => T("LiveArea"),
        "sd" => T("Save data"),
        "" => "",
        _ => T($"Unknown ({category})"),
    };

    /// <summary>CATEGORY of a PSP game.</summary>
    public static string PspCategory(string category) => category switch
    {
        "UG" => T("Disc game"),
        "PG" => T("Game update"),
        "EG" => T("Game from the PlayStation Store"),
        "MG" => T("Add-on"),
        "MA" => T("App"),
        "ME" => T("PS1 classic"),
        "MS" => T("Save data"),
        "UV" => T("UMD video"),
        "UA" => T("UMD audio"),
        "1P" => T("PS1 classic"),
        "" => "",
        _ => T($"Unknown ({category})"),
    };

    /// <summary>CATEGORY of a PS Vita application.</summary>
    public static string VitaCategory(string category) => category switch
    {
        "ac" => T("Add-on"),
        "gc" => T("Game content"),
        "gd" => T("Game"),
        "gda" or "gdb" => T("System app"),
        "gdc" => T("Large app"),
        "gdd" => T("Background app"),
        "gp" => T("Update"),
        "gpc" => T("Update of a large app"),
        "gpd" => T("Update of a background app"),
        "sd" => T("Save data"),
        "" => "",
        _ => T($"Unknown ({category})"),
    };

    /// <summary>A title in one line.</summary>
    public static string OneLine(string title) => string.Join(' ', title.Split(['\r', '\n', '\t'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries));

    extension(ReadOnlySpan<char> text)
    {
        private bool ContainsOnlyLetters()
        {
            foreach (char c in text) if (!char.IsAsciiLetter(c)) return false;
            return true;
        }
    }
}
