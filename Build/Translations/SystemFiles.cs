using System.Text.RegularExpressions;
using PSMultiTools.Core.Languages;

namespace Translations;

/// <summary>Texts that the system shows for the program: in the program menu of Linux and in the questions of macOS. They stand in files of the packages.</summary>
internal static class SystemFiles
{
    private const string Description = "Backup manager and toolbox for PlayStation consoles", Package = "PlayStation package", Network = "PS Multi Tools connects to the console in your home network.";
    private const string MenuEntry = "Build/Linux/ps-multi-tools.desktop", BundleInfo = "Build/macOS/Info.plist", BundleTexts = "Build/macOS/Languages";

    /// <summary>The other texts are also in the source code of the program.</summary>
    public static void AddTexts(TextList texts) => texts.Add(new TextEntry(Network, null, null, false), BundleInfo, "macOS shows it when it asks whether the program may use the home network");

    /// <summary>The paths of the files in the repository with the contents that they should have.</summary>
    /// <param name="translate">Gives the translation of a text, or null.</param>
    public static Dictionary<string, string> Create(string root, Func<Language, string, string?> translate)
    {
        string entry = Regex.Replace(Read(root, MenuEntry), @"^Comment\[.*\n", "", RegexOptions.Multiline);
        var comments = Language.All.Where(l => l != Language.English).SelectMany(l => LinuxNames(l.Code).Select(n => (Name: n, Text: translate(l, Description)))).Where(c => c.Text is not null).Select(c => $"Comment[{c.Name}]={c.Text}\n");
        string info = Regex.Replace(Read(root, BundleInfo), @"(<key>CFBundleLocalizations</key>\s*<array>\n).*?(\s*</array>)", m => m.Groups[1].Value + string.Join('\n', Language.All.Select(l => $"        <string>{l.Code}</string>")) + "\n    </array>", RegexOptions.Singleline);
        var files = new Dictionary<string, string> { [MenuEntry] = entry.Replace($"Comment={Description}\n", $"Comment={Description}\n{string.Concat(comments)}"), [BundleInfo] = info };
        foreach (var language in Language.All)
        {
            string Text(string english) => (language == Language.English ? null : translate(language, english)) ?? english;
            files[$"{BundleTexts}/{language.Code}.lproj/InfoPlist.strings"] = $"\"NSLocalNetworkUsageDescription\" = \"{Quote(Text(Network))}\";\n\"{Package}\" = \"{Quote(Text(Package))}\";\n";
        }
        return files;
    }

    public static string? Current(string root, string file) => File.Exists(Path.Combine(root, file)) ? Read(root, file) : null;

    /// <summary>Linux has no name for Latin America, so all countries get the texts of Spain. "pt" stands for every country besides Brazil.</summary>
    private static string[] LinuxNames(string code) => code switch { "es-419" => [], "pt-BR" => ["pt_BR"], "pt-PT" => ["pt"], "zh-Hans" => ["zh_CN", "zh_SG"], "zh-Hant" => ["zh_TW", "zh_HK"], _ => [code] };

    private static string Read(string root, string file) => File.ReadAllText(Path.Combine(root, file)).ReplaceLineEndings("\n");

    private static string Quote(string text) => text.Replace("\\", "\\\\").Replace("\"", "\\\"");
}
