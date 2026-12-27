namespace PSMultiTools.Core.Packages;

/// <summary>Region of a game from its ids.</summary>
public static class PackageRegions
{
    /// <summary>"America", "Europe", "Japan", "Asia", "Korea", "China", "International" or "" when the ids do not tell it.</summary>
    /// <param name="contentId">For example EP0001-NPEB00001_00-0000000000000000. Its first letter names the store.</param>
    /// <param name="titleId">For example BLES00001. The third letter of disc and store ids names the region.</param>
    public static string Of(string contentId, string titleId)
    {
        if (contentId.Length == 36 && contentId[1] == 'P' && NameOf(contentId[0]) is { Length: > 0 } store) return store;
        if (titleId.Length != 9) return "";
        return titleId[..3] switch
        {
            "PCS" => titleId[3] switch { 'A' or 'E' => Mark("America"), 'B' or 'F' => Mark("Europe"), 'C' or 'G' => Mark("Japan"), 'D' or 'H' => Mark("Asia"), 'I' => Mark("International"), _ => "" },
            _ when titleId[..2] is "BL" or "BC" or "NP" or "UL" or "UC" or "SL" or "SC" or "MR" => NameOf(titleId[2]),
            _ => "",
        };
    }

    private static string NameOf(char letter) => letter switch
    {
        'U' => Mark("America"),
        'E' => Mark("Europe"),
        'J' => Mark("Japan"),
        'A' or 'H' => Mark("Asia"),
        'K' => Mark("Korea"),
        'C' => Mark("China"),
        'I' => Mark("International"),
        _ => "",
    };
}
