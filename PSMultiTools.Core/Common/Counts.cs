namespace PSMultiTools.Core.Common;

/// <summary>Numbers with their word, to stand alone or in a list: "5 files, 2 folders". Sentences need their own text, because the word changes in many languages.</summary>
public static class Counts
{
    public static string Files(long count) => T(count, $"{count:N0} file", $"{count:N0} files");

    public static string Folders(long count) => T(count, $"{count:N0} folder", $"{count:N0} folders");

    public static string Bytes(long count) => T(count, $"{count:N0} byte", $"{count:N0} bytes");

    public static string Entries(long count) => T(count, $"{count:N0} entry", $"{count:N0} entries");
}
