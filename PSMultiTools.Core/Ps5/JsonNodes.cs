using System.Text.Json;
using System.Text.Json.Nodes;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps5;

/// <summary>Reads and changes values of a JSON object by their path, for example "pubtools", "toolVersion".</summary>
public static class JsonNodes
{
    extension(JsonObject root)
    {
        public JsonNode? Find(params ReadOnlySpan<string> path)
        {
            JsonNode? node = root;
            foreach (string part in path)
            {
                if (node is not JsonObject item || !item.TryGetPropertyValue(part, out node)) return null;
            }
            return node;
        }

        /// <summary>True when the key exists, also when its value is null.</summary>
        public bool Has(params ReadOnlySpan<string> path)
        {
            JsonNode? node = root;
            foreach (string part in path)
            {
                if (node is not JsonObject item || !item.TryGetPropertyValue(part, out node)) return false;
            }
            return true;
        }

        /// <summary>The text of a value, "" when it is missing or no text or number.</summary>
        public string Text(params ReadOnlySpan<string> path) => Find(root, path).AsText();

        /// <summary>The value of a whole number, null when it is missing or something else.</summary>
        public long? Number(params ReadOnlySpan<string> path) => Find(root, path) is JsonValue value
            && value.GetValueKind() == JsonValueKind.Number && value.TryGetValue(out long number) ? number : null;

        /// <summary>A list that is going to be changed. Fails with a clear message when the file has something else in its place.</summary>
        public JsonArray List(params ReadOnlySpan<string> path) => Find(root, path) as JsonArray ?? throw HoldsSingleValue(path);

        /// <summary>
        /// Sets a value. An existing key keeps its place. A new key is sorted in when the other keys are sorted, as in the files of the PS5, else it comes last.
        /// </summary>
        public void Put(ReadOnlySpan<string> path, JsonNode? value)
        {
            var item = root;
            for (int i = 0; i < path.Length - 1; i++)
            {
                if (!item.TryGetPropertyValue(path[i], out var child)) Insert(item, path[i], child = new JsonObject());
                item = child as JsonObject ?? throw HoldsSingleValue(path[..(i + 1)]);
            }
            if (item.ContainsKey(path[^1])) item[path[^1]] = value;
            else Insert(item, path[^1], value);
        }

        /// <summary>Removes a value and the objects around it that are empty then.</summary>
        public bool Take(params ReadOnlySpan<string> path)
        {
            if (Find(root, path[..^1]) is not JsonObject item || !item.Remove(path[^1])) return false;
            if (item.Count == 0 && path.Length > 1) Take(root, path[..^1]);
            return true;
        }
    }

    extension(JsonNode? node)
    {
        /// <summary>A text or number as text, "" for everything else.</summary>
        public string AsText()
        {
            if (node is not JsonValue value) return "";
            if (value.GetValueKind() != JsonValueKind.String) return value.ToJsonString();
            // Half of a surrogate pair such as "\ud83d" is valid JSON, but no valid text. It is shown as it is written in the file.
            try { return value.GetValue<string>(); }
            catch (InvalidOperationException) { return value.TryGetValue(out JsonElement element) ? element.GetRawText().Trim('"') : ""; }
        }
    }

    private static UserException HoldsSingleValue(ReadOnlySpan<string> path) => new(T($"\"{string.Join('.', path)}\" holds a single value in this file. Remove it first."));

    private static void Insert(JsonObject item, string key, JsonNode? value)
    {
        int place = 0;
        string? last = null;
        foreach (var (name, _) in item)
        {
            if (last is not null && string.CompareOrdinal(last, name) > 0) { item.Add(key, value); return; }
            if (string.CompareOrdinal(name, key) < 0) place++;
            last = name;
        }
        item.Insert(place, key, value);
    }
}
