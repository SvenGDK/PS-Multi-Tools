namespace PSMultiTools.Core.Languages;

/// <summary>Which form a word has behind a number. The rules and their order are the ones of the PO files.</summary>
internal static class Plurals
{
    /// <summary>One form for all numbers.</summary>
    public static int None(long n) => 0;

    /// <summary>1 file, 0 files, 2 files.</summary>
    public static int One(long n) => n == 1 ? 0 : 1;

    /// <summary>0 fichier, 1 fichier, 2 fichiers.</summary>
    public static int ZeroAndOne(long n) => n is 0 or 1 ? 0 : 1;

    /// <summary>1 plik, 2 pliki, 5 plików, 22 pliki.</summary>
    public static int Polish(long n) => n == 1 ? 0 : IsFew(n) ? 1 : 2;

    /// <summary>1 файл, 21 файл, 2 файла, 5 файлов.</summary>
    public static int Russian(long n) => n % 10 == 1 && n % 100 != 11 ? 0 : IsFew(n) ? 1 : 2;

    /// <summary>Own forms for 0, 1, 2, 3 to 10, 11 to 99 and for full hundreds.</summary>
    public static int Arabic(long n) => n switch { 0 => 0, 1 => 1, 2 => 2, _ => (n % 100) switch { >= 3 and <= 10 => 3, >= 11 => 4, _ => 5 } };

    public static int CountOf(Func<long, int> rule) => rule == None ? 1 : rule == Arabic ? 6 : rule == Polish || rule == Russian ? 3 : 2;

    /// <summary>The rule as it stands in the head of a PO file, for the programs that edit it.</summary>
    public static string Describe(Func<long, int> rule) => $"nplurals={CountOf(rule)}; plural=" + (rule == None ? "0" : rule == One ? "(n != 1)" : rule == ZeroAndOne ? "(n > 1)"
        : rule == Arabic ? "(n==0 ? 0 : n==1 ? 1 : n==2 ? 2 : n%100>=3 && n%100<=10 ? 3 : n%100>=11 ? 4 : 5)"
        : (rule == Polish ? "(n==1 ? 0 : " : "(n%10==1 && n%100!=11 ? 0 : ") + "n%10>=2 && n%10<=4 && (n%100<10 || n%100>=20) ? 1 : 2)") + ";";

    private static bool IsFew(long n) => n % 10 is >= 2 and <= 4 && n % 100 is < 10 or >= 20;
}
