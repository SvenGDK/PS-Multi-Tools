using System.Globalization;
using System.Text;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>Compatibility modes and transfer mode of a game, in the notation of hdl_dump.</summary>
public static class HdlOptions
{
    public const int MaxFlag = 8;
    public const string DefaultDma = "*u4";

    /// <summary>MDMA 0 to 2 and UDMA 0 to 4.</summary>
    public static IReadOnlyList<string> DmaModes { get; } = ["*m0", "*m1", "*m2", "*u0", "*u1", "*u2", "*u3", "*u4"];

    /// <summary>1 and 3 become "+1+3". Without modes the text is empty.</summary>
    public static string FlagsText(int flags)
    {
        var text = new StringBuilder();
        for (int i = 0; i < MaxFlag; i++) if ((flags & (1 << i)) != 0) text.Append(CultureInfo.InvariantCulture, $"+{i + 1}");
        return text.ToString();
    }

    /// <summary>Argument for hdl_dump. It has no other way to remove all modes.</summary>
    public static string FlagsArgument(int flags) => string.Create(CultureInfo.InvariantCulture, $"0x{flags & 0xFF:x2}");

    /// <summary>Reads "+1+3", "1+3", "0x05" and "". Null when the text is wrong.</summary>
    public static int? ParseFlags(string text)
    {
        text = text.Trim();
        if (text.Length == 0 || text == "0") return 0;
        if (text.StartsWith("0x", StringComparison.OrdinalIgnoreCase)) return int.TryParse(text.AsSpan(2), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out int hex) && hex is >= 0 and < 256 ? hex : null;
        int flags = 0;
        foreach (string part in text.TrimStart('+').Split('+'))
        {
            if (part.Length != 1 || part[0] is < '1' or > '8') return null;
            flags |= 1 << (part[0] - '1');
        }
        return flags;
    }

    public static string DmaText(int value) => (value & 0xFF) switch
    {
        0x20 when value >> 8 <= 2 => $"*m{value >> 8}",
        0x40 when value >> 8 <= 4 => $"*u{value >> 8}",
        _ => "",
    };

    /// <summary>"UDMA 4" for "*u4".</summary>
    public static string DmaName(string mode) => mode.Length == 3 ? $"{(mode[1] == 'u' ? "UDMA" : "MDMA")} {mode[2]}" : T("Unknown");
}
