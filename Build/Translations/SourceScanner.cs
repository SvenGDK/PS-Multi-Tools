using System.Globalization;
using System.Text;
using System.Text.Json.Nodes;
using System.Xml.Linq;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp;
using Microsoft.CodeAnalysis.CSharp.Syntax;
using PSMultiTools.Core.Languages;

namespace Translations;

/// <summary>Finds the texts in the source code: T("..."), T($"..."), T(number, $"...", $"..."), Mark("..."), [Text] constants, {lang:T '...'} in views, and the lists of the folder Data.</summary>
internal static class SourceScanner
{
    private const string ViewNamespace = "using:PSMultiTools.Languages";
    private static readonly string[] Projects = ["PSMultiTools", "PSMultiTools.Core"];

    public static TextList Scan(string root)
    {
        var texts = new TextList();
        foreach (string project in Projects)
            foreach (string path in Directory.EnumerateFiles(Path.Combine(root, project), "*", SearchOption.AllDirectories).Order(StringComparer.Ordinal))
            {
                string file = Path.GetRelativePath(root, path).Replace('\\', '/');
                if (file.Contains("/obj/", StringComparison.Ordinal) || file.Contains("/bin/", StringComparison.Ordinal)) continue;
                if (file.EndsWith(".cs", StringComparison.Ordinal)) ScanCode(path, file, texts);
                else if (file.EndsWith(".axaml", StringComparison.Ordinal)) ScanView(path, file, texts);
            }
        AppScanner.Scan(root, texts);
        ScanList(root, "PSMultiTools.Core/Data/downloads.json", texts, "category", "title", "note");
        ScanList(root, "PSMultiTools.Core/Data/guides.json", texts, "section", "title", "text");
        SystemFiles.AddTexts(texts);
        ScriptTexts.AddTexts(root, texts);
        ScanLibrary(root, LibraryScanner.ListFile, texts);
        AddNotes(root, "Build/Translations/Notes.txt", texts);
        return texts;
    }

    private static void ScanCode(string path, string file, TextList texts)
    {
        var tree = CSharpSyntaxTree.ParseText(File.ReadAllText(path), new CSharpParseOptions(LanguageVersion.Latest));
        foreach (var node in tree.GetRoot().DescendantNodes())
        {
            if (node is InvocationExpressionSyntax call && NameOf(call.Expression) is "T" or "Mark") ScanCall((InvocationExpressionSyntax)node, file, texts);
            else if (node is FieldDeclarationSyntax field && field.AttributeLists.Any(l => l.Attributes.Any(a => a.Name.ToString() == "Text")))
                foreach (var variable in field.Declaration.Variables)
                    if (variable.Initializer?.Value is { } value && Constant(value) is { } text) texts.Add(new TextEntry(text, null, null, false), file);
        }
    }

    private static string? NameOf(ExpressionSyntax expression) => expression switch
    {
        IdentifierNameSyntax name => name.Identifier.Text,
        MemberAccessExpressionSyntax { Expression: IdentifierNameSyntax { Identifier.Text: "Texts" }, Name: var name } => name.Identifier.Text,
        _ => null,
    };

    private static void ScanCall(InvocationExpressionSyntax call, string file, TextList texts)
    {
        var arguments = call.ArgumentList.Arguments.Select(a => a.Expression).ToList();
        string place = $"{file}({call.GetLocation().GetLineSpan().StartLinePosition.Line + 1})";
        switch (arguments)
        {
            case [var single]:
                if (Constant(single) is { } text) texts.Add(new TextEntry(text, null, null, false), file);
                else if (Format(single) is { } format) texts.Add(new TextEntry(format.Text, null, null, true), file, Describe(format.Values));
                else if (single is ConditionalExpressionSyntax or BinaryExpressionSyntax { RawKind: (int)SyntaxKind.AddExpression }
                    && single.ChildNodes().Any(n => n is LiteralExpressionSyntax { RawKind: (int)SyntaxKind.StringLiteralExpression } or InterpolatedStringExpressionSyntax))
                    texts.Problems.Add($"{place}: put T(...) around each complete text instead of joining parts.");
                break;
            case [var first, var second] when Constant(first) is { } word:
                if (Constant(second) is { } explanation) texts.Add(new TextEntry(word, null, explanation, false), file, explanation);
                else texts.Problems.Add($"{place}: the explanation has to be a constant text.");
                break;
            case [_, var one, var other]:
                if (Format(one) is not { } single1 || Format(other) is not { } several) { texts.Problems.Add($"{place}: T(number, ...) needs two texts with values."); break; }
                if (!single1.Values.SequenceEqual(several.Values)) texts.Problems.Add($"{place}: both texts need the same values in the same order.");
                texts.Add(new TextEntry(single1.Text, several.Text, null, true), file, Describe(several.Values));
                break;
        }
    }

    private static string? Constant(ExpressionSyntax expression) => expression switch
    {
        LiteralExpressionSyntax { RawKind: (int)SyntaxKind.StringLiteralExpression } literal => literal.Token.ValueText,
        ParenthesizedExpressionSyntax inside => Constant(inside.Expression),
        BinaryExpressionSyntax { RawKind: (int)SyntaxKind.AddExpression } sum when Constant(sum.Left) is { } left && Constant(sum.Right) is { } right => left + right,
        _ => null,
    };

    /// <summary>The same text that TextBuilder makes while the program runs.</summary>
    private static (string Text, List<string> Values)? Format(ExpressionSyntax expression)
    {
        var parts = new List<InterpolatedStringExpressionSyntax>();
        if (!Collect(expression)) return null;
        var text = new StringBuilder();
        var values = new List<string>();
        foreach (var content in parts.SelectMany(p => p.Contents))
        {
            // Roslyn leaves two braces as they are.
            if (content is InterpolatedStringTextSyntax plain) text.Append(plain.TextToken.ValueText);
            else if (content is InterpolationSyntax value)
            {
                text.Append(CultureInfo.InvariantCulture, $"{{{values.Count}}}");
                values.Add(value.Expression.ToString());
            }
        }
        return (text.ToString(), values);

        bool Collect(ExpressionSyntax part)
        {
            if (part is InterpolatedStringExpressionSyntax own) { parts.Add(own); return true; }
            return part is BinaryExpressionSyntax { RawKind: (int)SyntaxKind.AddExpression } sum && Collect(sum.Left) && Collect(sum.Right);
        }
    }

    private static IEnumerable<string> Describe(List<string> values) => values.Select((v, i) => $"{{{i}}} = {(v.Length > 70 ? v[..70] + "..." : v).ReplaceLineEndings(" ")}");

    private static void ScanView(string path, string file, TextList texts)
    {
        var root = XDocument.Load(path).Root!;
        if (root.GetPrefixOfNamespace(ViewNamespace) is not { } prefix) return;
        string start = $"{{{prefix}:T '";
        foreach (var attribute in root.DescendantsAndSelf().SelectMany(e => e.Attributes()))
            for (int at = attribute.Value.IndexOf(start, StringComparison.Ordinal); at >= 0; at = attribute.Value.IndexOf(start, at + 1, StringComparison.Ordinal))
            {
                var text = new StringBuilder();
                int i = at + start.Length;
                for (; i < attribute.Value.Length && attribute.Value[i] != '\''; i++)
                {
                    if (attribute.Value[i] == '\\') i++;
                    text.Append(attribute.Value[i]);
                }
                // Braces at the start of a text are escaped with {}.
                if (text.Length > 1 && text[0] == '{' && text[1] == '}') text.Remove(0, 2);
                string found = text.ToString();
                const string More = "', Explanation='";
                string? explanation = attribute.Value.AsSpan(i).StartsWith(More) ? attribute.Value[(i + More.Length)..attribute.Value.IndexOf('\'', i + More.Length)] : null;
                texts.Add(new TextEntry(found, null, explanation, found.Contains("{0", StringComparison.Ordinal)), file, explanation is null ? [] : [explanation]);
            }
    }

    /// <summary>Titles are mostly names of programs. Only those with "translate" are descriptions.</summary>
    private static void ScanList(string root, string file, TextList texts, params string[] names)
    {
        foreach (var entry in JsonNode.Parse(File.ReadAllText(Path.Combine(root, file)))!.AsArray())
            foreach (string name in names)
                if ((string?)entry![name] is { Length: > 0 } text && (name != "title" || (bool?)entry["translate"] == true)) texts.Add(new TextEntry(text, null, null, false), file, name is "note" or "text" ? $"About {entry["title"]}" : "");
    }

    /// <summary>Explanations of words that are easy to misunderstand.</summary>
    private static void AddNotes(string root, string file, TextList texts)
    {
        foreach (string line in File.ReadLines(Path.Combine(root, file)).Where(l => l.Length > 0 && l[0] != '#'))
        {
            if (line.Split('\t') is not [var text, var note]) { texts.Problems.Add($"{file}: a line needs a text, a tab and an explanation: {line}"); continue; }
            if (texts.Entries.Find(e => e.Id == text && e.Context is null) is { } entry) entry.Notes.Add(note);
            else texts.Problems.Add($"{file}: the program has no text \"{text}\" any more.");
        }
    }

    /// <summary>Messages of LibProsperoPkg that the program shows. The library itself is English.</summary>
    private static void ScanLibrary(string root, string file, TextList texts)
    {
        string path = Path.Combine(root, file);
        if (!File.Exists(path)) return;
        foreach (string line in File.ReadLines(path).Where(l => l.Length > 0 && l[0] != '#')) texts.Add(new TextEntry(line, null, LibraryTexts.Context, line.Contains("{0}", StringComparison.Ordinal)), file);
    }
}
