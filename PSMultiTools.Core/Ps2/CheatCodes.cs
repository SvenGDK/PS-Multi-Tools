using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace PSMultiTools.Core.Ps2;

/// <summary>Letters of the codes.</summary>
public enum CodeLetters
{
    Unchanged,
    Lower,
    Upper,
}

/// <summary>Converts cheats between PNACH files of PCSX2 and RAW codes for Open PS2 Loader and cheat devices.</summary>
public static partial class CheatCodes
{
    /// <summary>
    /// Turns a PNACH file into RAW codes, line by line. Titles and descriptions become comments.
    /// Lines that have no RAW form, such as patches for the I/O processor, stay as they are.
    /// </summary>
    public static string ToRaw(string pnach, bool skipTitle = false, bool skipBlankLines = false, CodeLetters letters = CodeLetters.Unchanged)
    {
        var result = new List<string>();
        foreach (string line in Lines(pnach))
        {
            string converted = ToRawLine(line, skipTitle, letters);
            if (!skipBlankLines || converted.Trim().Length > 0) result.Add(converted);
        }
        return string.Concat(result.Select(l => l + Environment.NewLine));
    }

    /// <summary>
    /// Turns RAW codes into a PNACH file. Comments stay comments, other texts between the codes are taken as names of the cheats that follow.
    /// </summary>
    /// <param name="raw">Lines with two numbers of eight digits.</param>
    /// <param name="title">Title of the game, written as "gametitle". Empty for none.</param>
    /// <param name="namesAsGroups">Writes a name as "[Name]", so PCSX2 2.x shows a switch for each cheat. Otherwise it becomes a comment.</param>
    /// <param name="skipBlankLines">Leaves out empty lines.</param>
    /// <param name="letters">Letters of the codes.</param>
    public static string ToPnach(string raw, string title = "", bool namesAsGroups = true, bool skipBlankLines = false, CodeLetters letters = CodeLetters.Upper)
    {
        var result = new List<string>();
        if (title.Trim().Length > 0) result.Add($"gametitle={title.Trim()}");
        foreach (string line in Lines(raw))
        {
            string text = line.Trim();
            if (text.Length == 0) { if (!skipBlankLines) result.Add(""); continue; }
            if (RawCode().Match(line) is { Success: true } code)
            {
                string patch = $"patch=1,EE,{Change(code.Groups[1].Value, letters)},extended,{Change(code.Groups[2].Value, letters)}";
                string note = code.Groups[3].Value.Trim();
                if (note.Length > 0) patch += note.StartsWith("//", StringComparison.Ordinal) ? $" {note}" : $" // {note}";
                // Codes that start with 9 or F switch a cheat device on. PCSX2 needs none and would report an error.
                result.Add(code.Groups[1].Value[0] is '9' or 'F' or 'f' ? $"// {patch}" : patch);
            }
            else if (text.StartsWith("//[", StringComparison.Ordinal) && text.EndsWith(']')) result.Add(namesAsGroups ? text[2..] : text);
            else if (text.StartsWith("//", StringComparison.Ordinal)) result.Add(text);
            else if (text[0] is '#' or ';') result.Add("//" + text[1..]);
            else if (GameName().Match(text) is { Success: true } name) { if (title.Trim().Length == 0) result.Insert(0, $"gametitle={name.Groups[1].Value.Trim()}"); }
            else if (KnownLine().IsMatch(text)) result.Add(text);
            else result.Add(namesAsGroups ? $"[{text.Trim('[', ']')}]" : $"// {text}");
        }
        // A group without a patch, such as the mastercode, would be a switch without function.
        for (int i = 0; i < result.Count; i++)
        {
            if (!result[i].StartsWith('[')) continue;
            var group = result.Skip(i + 1).TakeWhile(l => !l.StartsWith('['));
            if (!group.Any(l => l.StartsWith("patch=", StringComparison.OrdinalIgnoreCase))) result[i] = $"// {result[i][1..^1]}";
        }
        return string.Concat(result.Select(l => l + Environment.NewLine));
    }

    /// <summary>Number of codes in a text of either form.</summary>
    public static int Count(string text) => Lines(text).Count(l => Patch().IsMatch(l) || RawCode().IsMatch(l));

    /// <summary>True when a text contains PNACH patches, false when it contains RAW codes.</summary>
    public static bool IsPnach(string text) => Lines(text).Any(l => Patch().IsMatch(l));

    private static string ToRawLine(string line, bool skipTitle, CodeLetters letters)
    {
        if (Tag().Match(line) is { Success: true } tag)
        {
            string value = tag.Groups[2].Value;
            return tag.Groups[1].Value.ToLowerInvariant() switch { "gametitle" => skipTitle ? "" : $"//{value}", "author" => $"// author: {value}", _ => $"//{value}" };
        }
        if (PictureLine().IsMatch(line)) return "";
        if (line.StartsWith('[')) return "//" + line;
        return Patch().Replace(line, match =>
        {
            string address = match.Groups[1].Value, value = match.Groups[3].Value.PadLeft(8, '0');
            char kind = match.Groups[2].Value.ToLowerInvariant() switch { "word" => '2', "half" or "short" => '1', "byte" => '0', _ => address[0] };
            return $"{Change(kind + address[1..], letters)} {Change(value, letters)}";
        });
    }

    private static string Change(string code, CodeLetters letters)
        => letters switch { CodeLetters.Lower => code.ToLowerInvariant(), CodeLetters.Upper => code.ToUpperInvariant(), _ => code };

    private static IEnumerable<string> Lines(string text)
    {
        using var reader = new StringReader(text);
        while (reader.ReadLine() is { } line) yield return line;
    }

    /// <summary>File name that PCSX2 looks for: "SLUS-20062_1A2B3C4D.pnach".</summary>
    public static string PnachName(string id, uint crc) => $"{(id.Length > 0 ? id + "_" : "")}{crc.ToString("X8", CultureInfo.InvariantCulture)}.pnach";

    /// <summary>Text of a file in UTF-8 or in the old Windows code page.</summary>
    public static string Read(string path)
    {
        byte[] data = File.ReadAllBytes(path);
        if (System.Text.Unicode.Utf8.IsValid(data)) return new UTF8Encoding().GetString(data).TrimStart('\uFEFF');
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        return Encoding.GetEncoding(1252).GetString(data);
    }

    [GeneratedRegex(@"^\s*(gametitle|author|comment|description)\s*=\s*(.*?)\s*$", RegexOptions.IgnoreCase)]
    private static partial Regex Tag();

    [GeneratedRegex("gsaspectratio=|gsinterlacemode=", RegexOptions.IgnoreCase)]
    private static partial Regex PictureLine();

    [GeneratedRegex(@"patch\s*=\s*[0-9]\s*,\s*EE\s*,\s*([0-9A-F]{8})\s*,\s*(extended|extends|byte|half|short|word)\s*,\s*([0-9A-F]{1,8})\b", RegexOptions.IgnoreCase)]
    private static partial Regex Patch();

    [GeneratedRegex(@"^\s*([0-9A-F]{8})[ \t:]+([0-9A-F]{8})(?![0-9A-F])(.*)$", RegexOptions.IgnoreCase)]
    private static partial Regex RawCode();

    /// <summary>First line of a CHT file of Open PS2 Loader: "Name /ID SLUS_200.62".</summary>
    [GeneratedRegex(@"^""(.+?)(?:\s*/ID\s+\S+)?""$")]
    private static partial Regex GameName();

    [GeneratedRegex("^(patch|gametitle|author|comment|description|gsaspectratio|gsinterlacemode)=", RegexOptions.IgnoreCase)]
    private static partial Regex KnownLine();
}
