using System.Reflection;

namespace PSMultiTools.Core.App;

/// <summary>Name, version and addresses of the application.</summary>
public static class AppInfo
{
    public const string Name = "PS Multi Tools";
    public const string RepositoryUrl = "https://github.com/SvenGDK/PS-Multi-Tools";
    public const string ReleasesUrl = RepositoryUrl + "/releases";
    public const string IssuesUrl = RepositoryUrl + "/issues";
    public const string RawUrl = "https://raw.githubusercontent.com/SvenGDK/PS-Multi-Tools/main/";
    public const string CoversUrl = "https://raw.githubusercontent.com/SvenGDK/PSMT-Covers/main/";

    /// <summary>Version of the running program, for example 17.0.0.</summary>
    public static Version Version { get; } = ReadVersion();

    public static string VersionText => Version.ToString(3);

    /// <summary>The copyright notice of the program file.</summary>
    public static string? Copyright => typeof(AppInfo).Assembly.GetCustomAttribute<AssemblyCopyrightAttribute>()?.Copyright;

    private static Version ReadVersion()
    {
        var assembly = typeof(AppInfo).Assembly;
        string? text = assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
        int cut = text?.IndexOfAny(['+', '-']) ?? -1;
        if (cut > 0) text = text![..cut];
        return Version.TryParse(text, out var version) && version.Build >= 0 ? version : assembly.GetName().Version ?? new Version(0, 0, 0);
    }
}
