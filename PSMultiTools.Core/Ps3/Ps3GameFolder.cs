using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Ps3;

/// <summary>A disc game as folder: the folder that contains PS3_GAME.</summary>
public static class Ps3GameFolder
{
    /// <summary>Folder with the packages, the title and the picture of a disc that only installs a game.</summary>
    internal const string PackageFolder = "PS3_GAME/PKGDIR";

    /// <summary>The game folder for a chosen folder: the folder itself, or its parent when PS3_GAME was chosen. Null when it is no disc game.</summary>
    public static string? Find(string folder)
    {
        folder = Path.TrimEndingDirectorySeparator(Path.GetFullPath(folder));
        if (File.Exists(Path.Combine(folder, "PS3_GAME", "PARAM.SFO"))) return folder;
        return Path.GetFileName(folder).Equals("PS3_GAME", StringComparison.OrdinalIgnoreCase) && File.Exists(Path.Combine(folder, "PARAM.SFO"))
            ? Path.GetDirectoryName(folder) : null;
    }

    /// <summary>Like <see cref="Find"/>, with a clear error when the folder is no disc game.</summary>
    public static string Require(string folder)
        => Find(folder) ?? throw new UserException(T($"{folder} is not a disc game. Choose the folder that contains PS3_GAME with the file PARAM.SFO."));

    public static SfoFile ReadSfo(string gameFolder) => SfoFile.Load(Path.Combine(gameFolder, "PS3_GAME", "PARAM.SFO"));

    /// <summary>Title of the game, "" when there is none.</summary>
    public static string ReadTitle(string gameFolder)
    {
        string packages = Path.Combine(gameFolder, PackageFolder, "PARAM.SFO");
        return TitleOf(ReadSfo(gameFolder), () => File.Exists(packages) ? SfoFile.Load(packages) : null);
    }

    /// <summary>The title on one line. Discs that only install packages are called "Install Disc" and name the game in the parameters of the packages.</summary>
    public static string TitleOf(SfoFile? sfo, Func<SfoFile?>? packages = null)
    {
        string title = OneLine(sfo);
        return title.Equals("Install Disc", StringComparison.OrdinalIgnoreCase) && OneLine(packages?.Invoke()) is { Length: > 0 } better ? better : title;

        static string OneLine(SfoFile? file) => file is null ? "" : string.Join(' ', file.Text("TITLE").Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
    }

    /// <summary>
    /// File name for a disc image: "Game title-BLES-01234". Only letters that every file system and the console can show, at most 32 for the title.
    /// </summary>
    public static string IsoName(string title, string titleId)
    {
        var text = new StringBuilder();
        foreach (char c in title.Normalize(NormalizationForm.FormD))
        {
            if (text.Length == 32) break;
            if (CharUnicodeInfo.GetUnicodeCategory(c) == UnicodeCategory.NonSpacingMark) continue;
            char plain = c switch { ':' or '?' or '"' or '<' or '>' or '|' or '*' => '_', '/' or '\\' => '-', > ' ' and <= '~' => c, _ => ' ' };
            if (plain != ' ' || (text.Length > 0 && text[^1] != ' ')) text.Append(plain);
        }
        string name = text.ToString().Trim();
        return $"{(name.Length > 0 ? name : "PS3")}-{DashedId(titleId)}";
    }

    /// <summary>"BLES01234" as it is on the disc: "BLES-01234".</summary>
    public static string DashedId(string titleId) => titleId.Length > 4 && titleId[4] != '-' ? $"{titleId[..4]}-{titleId[4..]}" : titleId;
}
