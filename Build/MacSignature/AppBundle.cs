using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace MacSignature;

/// <summary>
/// The folder PSMultiTools.app. macOS calls a downloaded bundle damaged when its signature does not cover all files. Only programs and
/// libraries may be in Contents/MacOS. All other files are in Contents/Resources, with links at their usual places.
/// </summary>
public static class AppBundle
{
    /// <summary>
    /// Signs all libraries and the program, and writes the list with the hashes of all files.
    /// </summary>
    /// <param name="bundle">The folder that ends with ".app".</param>
    /// <param name="links">Links below Contents that are added when the bundle is packed, for example "MacOS/Tools" to "../Resources/Tools".</param>
    public static void Seal(string bundle, IReadOnlyDictionary<string, string> links)
    {
        string contents = Path.Combine(bundle, "Contents");
        byte[] infoPlist = File.ReadAllBytes(Path.Combine(contents, "Info.plist"));
        string text = Encoding.UTF8.GetString(infoPlist), identifier = ValueOf(text, "CFBundleIdentifier"), program = "MacOS/" + ValueOf(text, "CFBundleExecutable");

        var parts = links.ToDictionary(l => l.Key, l => $"\t\t<dict>\n\t\t\t<key>symlink</key>\n\t\t\t<string>{Escape(l.Value)}</string>\n\t\t</dict>\n", StringComparer.Ordinal);
        var resources = new SortedDictionary<string, string>(StringComparer.Ordinal);
        foreach (string file in Directory.EnumerateFiles(contents, "*", SearchOption.AllDirectories))
        {
            string name = Path.GetRelativePath(contents, file).Replace('\\', '/');
            if (name == "Info.plist" || name == program || name.StartsWith("_CodeSignature/", StringComparison.Ordinal)) continue;
            byte[] data = File.ReadAllBytes(file);
            if (name.StartsWith("MacOS/", StringComparison.Ordinal))
            {
                if (!MachFile.IsMachFile(data)) throw new InvalidDataException($"{name} is neither a program nor a library, so it has to be in Resources.");
                byte[] signed = MachFile.Sign(data, $"{identifier}.{Path.GetFileNameWithoutExtension(name)}", null, null, out byte[] codeHash);
                File.WriteAllBytes(file, signed);
                parts.Add(name, $"\t\t<dict>\n\t\t\t<key>cdhash</key>\n{Data(codeHash, 3)}\t\t\t<key>requirement</key>\n\t\t\t<string>cdhash H\"{Convert.ToHexStringLower(codeHash)}\"</string>\n\t\t</dict>\n");
                continue;
            }
            // The rules below let the user delete languages.
            string optional = name.Contains(".lproj/", StringComparison.Ordinal) ? "\t\t\t<key>optional</key>\n\t\t\t<true/>\n" : "";
            parts.Add(name, $"\t\t<dict>\n\t\t\t<key>hash2</key>\n{Data(SHA256.HashData(data), 3)}{optional}\t\t</dict>\n");
            // Only macOS before 10.9 reads this second list, but it has to be there.
            resources.Add(name, optional.Length > 0 ? $"\t\t<dict>\n\t\t\t<key>hash</key>\n{Data(SHA1.HashData(data), 3)}{optional}\t\t</dict>\n" : Data(SHA1.HashData(data), 2));
        }

        var list = new StringBuilder("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<dict>\n\t<key>files</key>\n\t<dict>\n");
        foreach (var (name, value) in resources) list.Append($"\t\t<key>{Escape(name)}</key>\n{value}");
        list.Append("\t</dict>\n\t<key>files2</key>\n\t<dict>\n");
        foreach (var (name, value) in parts.OrderBy(p => p.Key, StringComparer.Ordinal)) list.Append($"\t\t<key>{Escape(name)}</key>\n{value}");
        list.Append("\t</dict>\n").Append(Rules).Append("</dict>\n</plist>\n");
        byte[] hashes = Encoding.UTF8.GetBytes(list.ToString());
        Directory.CreateDirectory(Path.Combine(contents, "_CodeSignature"));
        File.WriteAllBytes(Path.Combine(contents, "_CodeSignature", "CodeResources"), hashes);

        string main = Path.Combine(contents, program);
        File.WriteAllBytes(main, MachFile.Sign(File.ReadAllBytes(main), identifier, infoPlist, hashes, out _));
    }

    private static string ValueOf(string plist, string key)
        => Regex.Match(plist, $@"<key>{key}</key>\s*<string>([^<]+)</string>") is { Success: true } match ? match.Groups[1].Value : throw new InvalidDataException($"Info.plist has no {key}.");

    private static string Escape(string text) => text.Replace("&", "&amp;", StringComparison.Ordinal).Replace("<", "&lt;", StringComparison.Ordinal).Replace(">", "&gt;", StringComparison.Ordinal);

    private static string Data(byte[] value, int depth)
    {
        string indent = new('\t', depth);
        return $"{indent}<data>\n{indent}{Convert.ToBase64String(value)}\n{indent}</data>\n";
    }

    /// <summary>Which files belong to the signature. These are the usual rules of codesign.</summary>
    private static readonly string Rules = Rule("rules", 1,
        ("^Resources/", null, 0), (@"^Resources/.*\.lproj/", "optional", 1000), (@"^Resources/.*\.lproj/locversion.plist$", "omit", 1100), (@"^Resources/Base\.lproj/", null, 1010),
        ("^version.plist$", null, 0))
        + Rule("rules2", 1,
        (@".*\.dSYM($|/)", null, 11), (@"^(.*/)?\.DS_Store$", "omit", 2000),
        ("^(Frameworks|SharedFrameworks|PlugIns|Plug-ins|XPCServices|Helpers|MacOS|Library/(Automator|Spotlight|LoginItems))/", "nested", 10), ("^.*", null, 0),
        (@"^Info\.plist$", "omit", 20), ("^PkgInfo$", "omit", 20), ("^Resources/", null, 20), (@"^Resources/.*\.lproj/", "optional", 1000),
        (@"^Resources/.*\.lproj/locversion.plist$", "omit", 1100), (@"^Resources/Base\.lproj/", null, 1010), ("^[^/]+$", "nested", 10),
        (@"^embedded\.provisionprofile$", null, 20), (@"^version\.plist$", null, 20));

    private static string Rule(string name, int depth, params (string Pattern, string? Kind, int Weight)[] rules)
    {
        string indent = new('\t', depth);
        var text = new StringBuilder($"{indent}<key>{name}</key>\n{indent}<dict>\n");
        foreach (var (pattern, kind, weight) in rules)
        {
            text.Append($"{indent}\t<key>{pattern}</key>\n");
            if (weight == 0) { text.Append($"{indent}\t<true/>\n"); continue; }
            text.Append($"{indent}\t<dict>\n");
            if (kind is not null) text.Append($"{indent}\t\t<key>{kind}</key>\n{indent}\t\t<true/>\n");
            text.Append($"{indent}\t\t<key>weight</key>\n{indent}\t\t<real>{weight}</real>\n{indent}\t</dict>\n");
        }
        return text.Append($"{indent}</dict>\n").ToString();
    }
}
