using System.Globalization;
using System.Text;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp;
using Microsoft.CodeAnalysis.CSharp.Syntax;

namespace Translations;

/// <summary>
/// Collects the messages of LibProsperoPkg from its source code. The library only knows English, PS Multi Tools translates what it says.
/// A message with values becomes a pattern: "{0} is missing." The result is the file LibProsperoPkg.txt.
/// </summary>
internal static class LibraryScanner
{
    public const string ListFile = "Build/Translations/LibProsperoPkg.txt";

    /// <summary>Parts of the library that PS Multi Tools does not use.</summary>
    private static readonly string[] Unused =
    [
        "Keys/", "PFS/Compression/ProsperoCompressedPfsImage.cs", "PFS/Compression/ProsperoCompressedPfsFileWriter.cs", "PFS/ProsperoPfsc.cs", "PFS/ProsperoPfscEncoder.cs", "PFS/ProsperoPfsImage.cs",
        "PFS/ProsperoPfsBuilder.cs", "PFS/ProsperoPfsLayout.cs", "PKG/ProsperoPkgMerger.cs", "PKG/ProsperoPkgSigner.cs", "ProsperoBackupConverter.cs", "DiscBackup/ProsperoConcatStream.cs", "Util/Crypto.cs",
    ];

    /// <summary>Most argument errors tell a programmer that a call is wrong. In these files they are about what the user has chosen.</summary>
    private static readonly string[] WithArguments =
    [
        "ProsperoPackageBuilder.cs", "Content/ProsperoFself.cs", "Content/ProsperoElfHeader.cs", "Content/ProsperoUcp.cs", "Content/ProsperoLaunchReadiness.cs", "License/ProsperoEntitlementKey.cs",
        "License/ProsperoLicenseFiles.cs", "Metadata/ProsperoParamEnums.cs", "PKG/ProsperoExtractionKey.cs", "PKG/ProsperoPackageReader.cs", "PKG/ProsperoPkgBuilder.cs", "Util/OutputFile.cs",
    ];

    /// <summary>Messages with these words are for the developers of the library.</summary>
    private static readonly string[] Internal = ["PKG-metadata", "EKPFS", "[outer]", "  {0}"];

    /// <param name="source">The folder with the source code of LibProsperoPkg.</param>
    public static IReadOnlyList<string> Scan(string source)
    {
        var found = new SortedSet<string>(StringComparer.Ordinal);
        foreach (string path in Directory.EnumerateFiles(source, "*.cs", SearchOption.AllDirectories))
        {
            string file = Path.GetRelativePath(source, path).Replace('\\', '/');
            if (file.StartsWith("obj/", StringComparison.Ordinal) || file.StartsWith("bin/", StringComparison.Ordinal) || Unused.Any(u => file.StartsWith(u, StringComparison.Ordinal))) continue;
            var tree = CSharpSyntaxTree.ParseText(File.ReadAllText(path), new CSharpParseOptions(LanguageVersion.Preview));
            foreach (var message in tree.GetRoot().DescendantNodes().SelectMany(n => MessagesOf(n, file)))
                foreach (string text in Expand(message).Select(Number))
                    if (text.Any(char.IsLetter) && !Internal.Any(w => text.Contains(w, StringComparison.Ordinal)) && !text.EndsWith(".json", StringComparison.Ordinal) && text.Replace("{0}", "", StringComparison.Ordinal).Trim().Length > 2) found.Add(text);
        }
        return [.. found];
    }

    private static IEnumerable<ExpressionSyntax> MessagesOf(SyntaxNode node, string file)
    {
        switch (node)
        {
            case BaseObjectCreationExpressionSyntax { ArgumentList.Arguments: [var first, ..] arguments } created:
                string type = created is ObjectCreationExpressionSyntax named ? named.Type.ToString() : TypeOfReturn(created);
                if (type == "ModuleLaunchReadiness") yield return arguments[^1].Expression;
                else if (type.EndsWith("Exception", StringComparison.Ordinal) && type is not ("ArgumentNullException" or "ArgumentOutOfRangeException" or "ObjectDisposedException")
                    && (type != "ArgumentException" || WithArguments.Contains(file))) yield return first.Expression;
                break;
            case InvocationExpressionSyntax { ArgumentList.Arguments: { Count: > 0 } arguments } call:
                string name = call.Expression.ToString();
                if (name is "Check" or "Pass" or "Fail" && file.StartsWith("PKG/ProsperoPkg", StringComparison.Ordinal)) { yield return arguments[0].Expression; yield return arguments[^1].Expression; }
                else if (name is "log" or "_log" or "log?.Invoke" or "warnings.Add" or "_warnings.Add" or "Damaged") yield return arguments[0].Expression;
                break;
            case AssignmentExpressionSyntax { Left: IdentifierNameSyntax { Identifier.Text: "error" or "Note" or "Detail" or "Name" }, Right: var value } when value is not IdentifierNameSyntax: yield return value; break;
            case VariableDeclaratorSyntax { Identifier.Text: "Name", Initializer.Value: LiteralExpressionSyntax text, Parent.Parent: LocalDeclarationStatementSyntax }: yield return text; break;
        }
    }

    /// <summary>The type of "new(...)" in a method that returns an error.</summary>
    private static string TypeOfReturn(SyntaxNode node) => node.FirstAncestorOrSelf<MethodDeclarationSyntax>()?.ReturnType.ToString() ?? "";

    /// <summary>All texts an expression can become. Null stands for a value.</summary>
    private static List<List<string?>> Expand(ExpressionSyntax expression)
    {
        switch (expression)
        {
            case LiteralExpressionSyntax { RawKind: (int)SyntaxKind.StringLiteralExpression } text: return [[text.Token.ValueText]];
            case ParenthesizedExpressionSyntax inside: return Expand(inside.Expression);
            case ConditionalExpressionSyntax choice: return [.. Expand(choice.WhenTrue), .. Expand(choice.WhenFalse)];
            // A sum of two values is a number.
            case BinaryExpressionSyntax { RawKind: (int)SyntaxKind.AddExpression } sum: return Join(Expand(sum.Left), Expand(sum.Right)) is var joined && joined.Exists(t => t.Exists(p => p is not null)) ? joined : [[null]];
            case LiteralExpressionSyntax { RawKind: (int)SyntaxKind.NullLiteralExpression }: return [];
            case InterpolatedStringExpressionSyntax parts:
                return parts.Contents.Aggregate(new List<List<string?>> { new() }, (all, part) => Join(all, part is InterpolatedStringTextSyntax plain ? [[plain.TextToken.ValueText.Replace("{{", "{", StringComparison.Ordinal).Replace("}}", "}", StringComparison.Ordinal)]] : Expand(((InterpolationSyntax)part).Expression)));
            // A part of the sentence that was prepared before.
            case IdentifierNameSyntax name when name.FirstAncestorOrSelf<BaseMethodDeclarationSyntax>()?.DescendantNodes().OfType<VariableDeclaratorSyntax>()
                .FirstOrDefault(v => v.Identifier.Text == name.Identifier.Text)?.Initializer?.Value is ConditionalExpressionSyntax prepared && Expand(prepared) is var texts && texts.TrueForAll(t => t.Exists(p => p is not null)): return texts;
            default: return [[null]];
        }

        static List<List<string?>> Join(List<List<string?>> left, List<List<string?>> right) => [.. left.SelectMany(l => right.Select(r => new List<string?>([.. l, .. r])))];
    }

    private static string Number(List<string?> parts)
    {
        var text = new StringBuilder();
        int count = 0;
        foreach (string? part in parts)
        {
            if (part is null) text.Append(CultureInfo.InvariantCulture, $"{{{count++}}}");
            else text.Append(part.Replace("{", "{{", StringComparison.Ordinal).Replace("}", "}}", StringComparison.Ordinal));
        }
        return text.ToString();
    }
}
