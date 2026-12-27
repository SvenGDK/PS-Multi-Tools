using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps5;

/// <summary>Where and why a JSON text cannot be read. Line and column start at 1, 0 means that the place is unknown.</summary>
public sealed record JsonProblem(string Message, int Line, int Column)
{
    public override string ToString() => Line > 0 ? T($"Line {Line}, column {Column}: {Message}") : Message;
}

/// <summary>
/// A JSON file that is edited in place: unknown keys, the order of the keys, the way numbers are written, indentation and line ends stay.
/// An unchanged file is written back byte for byte.
/// </summary>
public sealed class JsonFile
{
    private const int MaxSize = 8 << 20;
    private static readonly JsonDocumentOptions Strict = new() { AllowDuplicateProperties = false };
    private static readonly JsonDocumentOptions Tolerant = new() { AllowDuplicateProperties = false, AllowTrailingCommas = true, CommentHandling = JsonCommentHandling.Skip };
    private readonly JsonStyle style;

    private JsonFile(JsonObject root, JsonStyle style, bool hasExtras) => (Root, this.style, HasExtras) = (root, style, hasExtras);

    /// <summary>The content. Changes made here end up in the saved file.</summary>
    public JsonObject Root { get; }

    /// <summary>True when the text has comments or a comma behind a last value. Both are no valid JSON and are gone after saving.</summary>
    public bool HasExtras { get; }

    public static JsonFile Load(string path)
    {
        var info = new FileInfo(path);
        if (!info.Exists) throw new FileNotFoundException(null, path);
        if (info.Size > MaxSize) throw new UserException(T($"{info.Name} is too large for this file type."));
        return Read(File.ReadAllBytes(path), info.Name);
    }

    /// <param name="name">Shown in error messages.</param>
    public static JsonFile Read(ReadOnlySpan<byte> data, string name)
        => TryParse(Decode(data, name), out var problem) ?? throw new UserException(T($"{name} cannot be read. {problem}"));

    /// <summary>Reads a text and stops with a message when it is not a JSON object.</summary>
    public static JsonFile Parse(string text) => TryParse(text, out var problem) ?? throw new UserException(T($"The text is not valid JSON. {problem}"));

    /// <summary>Reads a text. Returns null and the first problem when it is not a JSON object.</summary>
    public static JsonFile? TryParse(string text, out JsonProblem? problem)
    {
        problem = null;
        if (string.IsNullOrWhiteSpace(text)) { problem = new JsonProblem(T("The file is empty."), 0, 0); return null; }
        bool hasExtras = false;
        JsonNode? node;
        try
        {
            try { node = JsonNode.Parse(text, documentOptions: Strict); }
            catch (JsonException)
            {
                node = JsonNode.Parse(text, documentOptions: Tolerant);
                hasExtras = true;
            }
        }
        catch (JsonException)
        {
            // The strict error names the right place, for example the word behind a missing comma.
            problem = Explain(text);
            return null;
        }
        catch (InvalidOperationException) { problem = HalfCharacter(); return null; }
        if (node is not JsonObject root) { problem = new JsonProblem(T("The file has to start with { and end with }."), 1, 1); return null; }
        try { return new JsonFile(root, JsonStyle.Learn(text, root), hasExtras); }
        catch (InvalidOperationException) { problem = HalfCharacter(); return null; }
    }

    /// <summary>The text of a file. Understands UTF-8 and UTF-16 with byte order mark and leaves out zero bytes at the end.</summary>
    public static string Decode(ReadOnlySpan<byte> data, string name)
    {
        try
        {
            string text = data switch
            {
                [0xFF, 0xFE, ..] => new UnicodeEncoding(false, false, true).GetString(data[2..]),
                [0xFE, 0xFF, ..] => new UnicodeEncoding(true, false, true).GetString(data[2..]),
                [0xEF, 0xBB, 0xBF, ..] => new UTF8Encoding(false, true).GetString(data[3..]),
                _ => new UTF8Encoding(false, true).GetString(data),
            };
            return text.TrimEnd('\0');
        }
        catch (DecoderFallbackException ex) { throw new UserException(T($"{name} is not a text file."), ex); }
    }

    public string ToText() => style.Write(Root);

    /// <summary>UTF-8 without byte order mark, as the console writes it.</summary>
    public byte[] ToBytes() => Encoding.UTF8.GetBytes(ToText());

    public void Save(string path) => OutputFile.WriteAllBytes(path, ToBytes());

    /// <summary>Names of keys with half of a surrogate pair, such as "\ud83d", stop the reader with another error.</summary>
    private static JsonProblem HalfCharacter() => new(T("The name of a key contains an incomplete character."), 0, 0);

    private static JsonProblem Explain(string text)
    {
        try
        {
            using var document = JsonDocument.Parse(text, Strict);
            return new JsonProblem(T("The text is not valid."), 0, 0);
        }
        catch (JsonException ex)
        {
            const string Duplicate = "Duplicate property '";
            if (ex.Message.StartsWith(Duplicate, StringComparison.Ordinal))
            {
                string key = ex.Message[Duplicate.Length..ex.Message.IndexOf('\'', Duplicate.Length)];
                var (line, column) = FindSecond(text, key);
                return new JsonProblem(T($"The key \"{key}\" is used twice."), line, column);
            }
            string message = ex.Message;
            int cut = message.IndexOf(" LineNumber:", StringComparison.Ordinal);
            if (cut > 0) message = message[..cut];
            message = string.Join(' ', message.Split(['\r', '\n', '\t', ' '], StringSplitOptions.RemoveEmptyEntries));
            if (message.Contains("trailing comma", StringComparison.Ordinal)) message = T("There is a comma after the last value.");
            else if (message.Contains("is invalid after a value", StringComparison.Ordinal)) message = T("Unexpected character. A comma may be missing before it.");
            else if (message.Contains("0x0A", StringComparison.Ordinal) || message.Contains("0x0D", StringComparison.Ordinal)) message = T("A closing \" is missing before the end of the line.");
            return ex.LineNumber is { } row ? new JsonProblem(message, (int)row + 1, ColumnOf(text, (int)row, (int)(ex.BytePositionInLine ?? 0))) : new JsonProblem(message, 0, 0);
        }
    }

    /// <summary>The reader counts bytes, the editor counts letters.</summary>
    private static int ColumnOf(string text, int line, int bytes)
    {
        int start = 0;
        for (int i = 0; i < line; i++) start = text.IndexOf('\n', start) + 1;
        int end = text.IndexOf('\n', start);
        byte[] row = Encoding.UTF8.GetBytes(end < 0 ? text[start..] : text[start..end]);
        return Encoding.UTF8.GetCharCount(row.AsSpan(0, Math.Min(bytes, row.Length))) + 1;
    }

    /// <summary>Line and column of the second use of a key inside of the same object.</summary>
    private static (int Line, int Column) FindSecond(string text, string key)
    {
        byte[] data = Encoding.UTF8.GetBytes(text);
        var reader = new Utf8JsonReader(data, new JsonReaderOptions { AllowTrailingCommas = true, CommentHandling = JsonCommentHandling.Skip });
        var open = new Stack<bool>();
        while (reader.Read())
        {
            if (reader.TokenType == JsonTokenType.StartObject) open.Push(false);
            else if (reader.TokenType == JsonTokenType.EndObject) open.Pop();
            else if (reader.TokenType == JsonTokenType.PropertyName && reader.ValueTextEquals(key))
            {
                if (open.Pop())
                {
                    string before = Encoding.UTF8.GetString(data.AsSpan(0, (int)reader.TokenStartIndex));
                    return (before.Count(c => c == '\n') + 1, before.Length - before.LastIndexOf('\n'));
                }
                open.Push(true);
            }
        }
        return (0, 0);
    }
}
