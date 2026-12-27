using System.Globalization;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Text;

namespace PSMultiTools.Core.Languages;

/// <summary>The language the program uses when the user has not chosen one.</summary>
public static partial class SystemLanguage
{
    private const string CoreFoundation = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation";
    private const uint Utf8 = 0x08000100;

    /// <summary>The first language of the user that the program knows, else English.</summary>
    public static Language Current { get; } = Cultures().Select(Language.FindFor).FirstOrDefault(l => l is not null) ?? Language.English;

    private static List<CultureInfo> Cultures() => OperatingSystem.IsMacOS() && ReadMacList() is { Count: > 0 } list ? list : [Language.SystemMenuCulture];

    /// <summary>
    /// The languages in the settings of macOS, the best one first. .NET only gives the ones that the file Info.plist of the program names, and an update of version 16 leaves the old file.
    /// </summary>
    [SupportedOSPlatform("macos")]
    private static List<CultureInfo> ReadMacList()
    {
        var result = new List<CultureInfo>();
        nint list = CFLocaleCopyPreferredLanguages();
        if (list == 0) return result;
        try
        {
            byte[] name = new byte[128];
            for (nint i = 0; i < CFArrayGetCount(list); i++)
            {
                if (!CFStringGetCString(CFArrayGetValueAtIndex(list, i), name, name.Length, Utf8)) continue;
                try { result.Add(CultureInfo.GetCultureInfo(Encoding.UTF8.GetString(name.AsSpan(0, name.AsSpan().IndexOf((byte)0))))); }
                catch (CultureNotFoundException) { /* A language without data in .NET is not one of the program. */ }
            }
        }
        finally { CFRelease(list); }
        return result;
    }

    [LibraryImport(CoreFoundation)]
    private static partial nint CFLocaleCopyPreferredLanguages();

    [LibraryImport(CoreFoundation)]
    private static partial nint CFArrayGetCount(nint array);

    [LibraryImport(CoreFoundation)]
    private static partial nint CFArrayGetValueAtIndex(nint array, nint index);

    [LibraryImport(CoreFoundation)]
    [return: MarshalAs(UnmanagedType.U1)]
    private static partial bool CFStringGetCString(nint text, [Out] byte[] buffer, nint size, uint encoding);

    [LibraryImport(CoreFoundation)]
    private static partial void CFRelease(nint item);
}
