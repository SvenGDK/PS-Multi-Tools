using System.Globalization;
using System.Text.RegularExpressions;

namespace PSMultiTools.Core.Ps5;

/// <summary>Forms of the values in param.json. The checks return an error text, or null when the value is fine.</summary>
public static partial class JsonRules
{
    public static string? TitleId(string text) => TitleIdForm().IsMatch(text) ? null : T("Use four letters and five digits, for example PPSA12345.");

    public static string? ContentId(string text) => ContentIdForm().IsMatch(text) ? null : T("Use 36 characters in the form UP9000-PPSA12345_00-0123456789ABCDEF.");

    /// <summary>The part in front of the last dash, as add-ons use it.</summary>
    public static string? ServiceId(string text) => ServiceIdForm().IsMatch(text) ? null : T("Use 19 characters in the form UP9000-PPSA12345_00.");

    public static string? Version(string text) => VersionForm().IsMatch(text) ? null : T("Use the format 01.000.000.");

    public static string? MasterVersion(string text) => MasterVersionForm().IsMatch(text) ? null : T("Use the format 01.00.");

    public static string? Digits(string text) => text.Length > 0 && text.All(char.IsAsciiDigit) ? null : T("Only digits are allowed.");

    public static string? Firmware(string text) => FirmwareForm().IsMatch(text) ? null : T("Use 0x and 16 digits, for example 0x0451000000000000.");

    public static string? Age(string text) => TryParseNumber(text, out long age) && age is >= 0 and <= 99 ? null : T("Use an age from 0 to 99.");

    /// <summary>Whole numbers, also as 0x and hexadecimal digits.</summary>
    public static bool TryParseNumber(string text, out long number)
    {
        text = text.Trim();
        if (text.StartsWith("0x", StringComparison.OrdinalIgnoreCase)) return long.TryParse(text[2..], NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out number) && number >= 0;
        return long.TryParse(text, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out number);
    }

    /// <summary>
    /// "4.51", "04.51" and "0451000000000000" become "0x0451000000000000", "2.00.00.09" becomes "0x0200000900000000". Null when the text is no firmware version.
    /// </summary>
    public static string? ToFirmware(string text)
    {
        text = text.Trim();
        if (FirmwareForm().IsMatch(text)) return text;
        if (FirmwareForm().IsMatch("0x" + text)) return "0x" + text;
        string[] parts = text.Split('.');
        if (parts.Length is < 1 or > 4 || parts.Any(p => p.Length is 0 or > 2 || !p.All(char.IsAsciiDigit)) || parts.Skip(1).Any(p => p.Length != 2)) return null;
        return "0x" + string.Concat(parts.Select(p => p.PadLeft(2, '0'))).PadRight(16, '0');
    }

    [GeneratedRegex(@"^[A-Z]{4}\d{5}$", RegexOptions.CultureInvariant)]
    private static partial Regex TitleIdForm();

    [GeneratedRegex(@"^[A-Z]{2}\d{4}-[A-Z]{4}\d{5}_\d{2}-[A-Z0-9]{16}$", RegexOptions.CultureInvariant)]
    private static partial Regex ContentIdForm();

    [GeneratedRegex(@"^[A-Z]{2}\d{4}-[A-Z]{4}\d{5}_\d{2}$", RegexOptions.CultureInvariant)]
    private static partial Regex ServiceIdForm();

    [GeneratedRegex(@"^\d{2}\.\d{3}\.\d{3}$", RegexOptions.CultureInvariant)]
    private static partial Regex VersionForm();

    [GeneratedRegex(@"^\d{2}\.\d{2}$", RegexOptions.CultureInvariant)]
    private static partial Regex MasterVersionForm();

    [GeneratedRegex(@"^0x[0-9A-Fa-f]{16}$", RegexOptions.CultureInvariant)]
    private static partial Regex FirmwareForm();
}
