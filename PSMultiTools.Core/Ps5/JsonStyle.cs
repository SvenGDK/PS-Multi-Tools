using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace PSMultiTools.Core.Ps5;

/// <summary>How a JSON text is laid out. It is learned from the file, so a saved file differs only in the changed values.</summary>
internal sealed class JsonStyle
{
    /// <summary>How one object or array was written.</summary>
    private struct Layout
    {
        public bool IsBroken;
        public bool IsPadded;
        public bool HasItems;
    }

    private readonly Dictionary<JsonNode, Layout> known = new(ReferenceEqualityComparer.Instance);
    private string before = "";
    private string after = "";
    private string? indent;
    private string? newLine;
    private string? colon;
    private string? comma;

    public static JsonStyle Learn(string text, JsonObject root)
    {
        var style = new JsonStyle();
        byte[] data = Encoding.UTF8.GetBytes(text);
        var layouts = new List<Layout>();
        var open = new Stack<int>();
        var reader = new Utf8JsonReader(data, new JsonReaderOptions { AllowTrailingCommas = true, CommentHandling = JsonCommentHandling.Skip });
        int end = 0;
        bool afterName = false, isFirst = false;
        while (reader.Read())
        {
            int start = (int)reader.TokenStartIndex;
            string gap = Encoding.UTF8.GetString(data, end, start - end);
            bool closes = reader.TokenType is JsonTokenType.EndObject or JsonTokenType.EndArray;
            if (open.Count == 0) style.before = gap;
            else
            {
                var layout = layouts[open.Peek()];
                int line = gap.LastIndexOf('\n');
                if (line >= 0)
                {
                    style.newLine ??= line > 0 && gap[line - 1] == '\r' ? "\r\n" : "\n";
                    if (!afterName) layout.IsBroken = true;
                    if (open.Count == 1 && !closes && !afterName) style.indent ??= gap[(line + 1)..];
                }
                else if (afterName) style.colon ??= gap;
                else if (isFirst) layout.IsPadded = gap.Length > 0;
                else if (!closes && !gap.Contains('/')) style.comma ??= gap;
                if (!closes && !afterName) layout.HasItems = true;
                layouts[open.Peek()] = layout;
            }

            isFirst = reader.TokenType is JsonTokenType.StartObject or JsonTokenType.StartArray;
            if (isFirst) { open.Push(layouts.Count); layouts.Add(default); }
            else if (closes) open.Pop();
            afterName = reader.TokenType == JsonTokenType.PropertyName;
            // The reader has consumed the colon behind a name already.
            end = afterName ? start + reader.ValueSpan.Length + 2 : (int)reader.BytesConsumed;
        }
        style.after = Encoding.UTF8.GetString(data, end, data.Length - end);
        if (style.before.Contains('/')) style.before = "";
        if (style.after.Contains('/')) style.after = style.newLine ?? "";

        int next = 0;
        style.Assign(root, layouts, ref next);
        return style;
    }

    public string Write(JsonObject root)
    {
        var text = new StringBuilder(before);
        Write(text, root, 0, isBroken: true);
        return text.Append(after).ToString();
    }

    /// <summary>The layouts were collected in the order of the text, which is also the order of the nodes.</summary>
    private void Assign(JsonNode? node, List<Layout> layouts, ref int next)
    {
        if (node is JsonObject item)
        {
            known[node] = layouts[next++];
            foreach (var (_, child) in item) Assign(child, layouts, ref next);
        }
        else if (node is JsonArray list)
        {
            known[node] = layouts[next++];
            foreach (var child in list) Assign(child, layouts, ref next);
        }
    }

    private void Write(StringBuilder text, JsonNode? node, int depth, bool isBroken)
    {
        switch (node)
        {
            case JsonObject item: WriteGroup(text, node, '{', '}', [.. item.Select(p => ((string?)p.Key, p.Value))], depth, isBroken); break;
            case JsonArray list: WriteGroup(text, node, '[', ']', [.. list.Select(v => ((string?)null, v))], depth, isBroken); break;
            case JsonValue value: WriteValue(text, value); break;
            default: text.Append("null"); break;
        }
    }

    private void WriteGroup(StringBuilder text, JsonNode node, char open, char close, List<(string? Name, JsonNode? Value)> items, int depth, bool parentIsBroken)
    {
        bool isKnown = known.TryGetValue(node, out var layout);
        // An empty group has no layout that would fit for new values.
        bool isBroken = isKnown && layout.HasItems ? layout.IsBroken : parentIsBroken;
        text.Append(open);
        if (items.Count == 0)
        {
            if (isKnown && !layout.HasItems && layout.IsBroken) Break(text, depth);
            text.Append(close);
            return;
        }
        for (int i = 0; i < items.Count; i++)
        {
            if (i > 0) text.Append(isBroken ? "," : comma ?? ", ");
            if (isBroken) Break(text, depth + 1);
            else if (i == 0 && layout.IsPadded) text.Append(' ');
            if (items[i].Name is { } name)
            {
                Quote(text, name);
                text.Append(colon ?? ": ");
            }
            Write(text, items[i].Value, depth + 1, isBroken);
        }
        if (isBroken) Break(text, depth);
        else if (layout.IsPadded) text.Append(' ');
        text.Append(close);
    }

    private void Break(StringBuilder text, int depth)
    {
        text.Append(newLine ?? "\n");
        for (int i = 0; i < depth; i++) text.Append(indent ?? "  ");
    }

    /// <summary>Values from the file are written as they were, for example 1.0 or "\u00e9".</summary>
    private static void WriteValue(StringBuilder text, JsonValue value)
    {
        if (value.TryGetValue(out JsonElement element)) text.Append(element.GetRawText());
        else if (value.GetValueKind() == JsonValueKind.String) Quote(text, value.GetValue<string>());
        else text.Append(value.ToJsonString());
    }

    private static void Quote(StringBuilder text, string value)
    {
        text.Append('"');
        for (int i = 0; i < value.Length; i++)
        {
            char c = value[i];
            if (c is '"' or '\\') text.Append('\\').Append(c);
            else if (c == '\n') text.Append("\\n");
            else if (c == '\r') text.Append("\\r");
            else if (c == '\t') text.Append("\\t");
            else if (char.IsHighSurrogate(c) && i + 1 < value.Length && char.IsLowSurrogate(value[i + 1])) text.Append(c).Append(value[++i]);
            else if (char.IsControl(c) || char.IsSurrogate(c)) text.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture));
            else text.Append(c);
        }
        text.Append('"');
    }
}
