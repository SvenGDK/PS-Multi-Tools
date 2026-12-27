using PSMultiTools.Core.App;
using PSMultiTools.Core.Psx.Projects;

namespace PSMultiTools.Core.Psx;

/// <summary>Titles from file names and addresses of covers. Titles by id are in <see cref="Library.Ps1Ps2Titles"/>.</summary>
public static class GameTitles
{
    /// <summary>Title from a file name: "Game (USA) (Disc 1).iso" becomes "Game".</summary>
    public static string FromFileName(string path)
    {
        string name = Path.GetFileNameWithoutExtension(path);
        int cut = name.IndexOfAny(['(', '[']);
        string title = (cut > 0 ? name[..cut] : name).Replace('_', ' ').Trim();
        return title.Length > 0 && PsxProject.ToTitleId(title).Length == 0 ? title : name;
    }

    /// <summary>Address of the cover in the collection of the author.</summary>
    public static string CoverUrl(string titleId, bool isPs2) => $"{AppInfo.CoversUrl}{(isPs2 ? "PS2" : "PS1")}/{titleId}.jpg";
}
