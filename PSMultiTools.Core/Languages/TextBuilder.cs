using System.Globalization;
using System.Runtime.CompilerServices;
using System.Text;

namespace PSMultiTools.Core.Languages;

/// <summary>
/// Takes a text with values apart, so the text can be translated: $"{count} files in {folder}" becomes "{0} files in {1}" and its two values.
/// The compiler uses it for every such text in <see cref="Texts.T(TextBuilder)"/>.
/// </summary>
[InterpolatedStringHandler]
public struct TextBuilder(int literalLength, int formattedCount)
{
    /// <summary>These two marks keep the order of a value, for example a path, inside of a text that runs from right to left.</summary>
    private const char ValueStart = '\u2068', ValueEnd = '\u2069';

    private readonly StringBuilder text = new(literalLength + (formattedCount * 3));
    private readonly string[] values = formattedCount == 0 ? [] : new string[formattedCount];
    private int count;

    /// <summary>The text with {0}, {1} and so on in the places of the values.</summary>
    public readonly string Text => text.ToString();

    public readonly void AppendLiteral(string value) => text.Append(value.AsSpan().ContainsAny('{', '}') ? value.Replace("{", "{{").Replace("}", "}}") : value);

    public void AppendFormatted<T>(T value, string? format = null)
        => Add(value switch { null => "", string own => own, IFormattable item => item.ToString(format, CultureInfo.CurrentCulture), _ => value.ToString() ?? "" });

    public void AppendFormatted(ReadOnlySpan<char> value) => Add(value.ToString());

    private void Add(string value)
    {
        text.Append('{').Append(count).Append('}');
        values[count++] = value;
    }

    /// <summary>Puts the values into a translation of the text.</summary>
    internal readonly string Fill(string translation, bool isRightToLeft) => Fill(translation, isRightToLeft, values);

    /// <summary>Puts the values into the English text. Values that are translated texts become English again.</summary>
    internal readonly string FillInEnglish(string own) => Fill(own, isRightToLeft: false, [.. values.Select(v => Texts.InEnglish(v ?? ""))]);

    private readonly string Fill(string translation, bool isRightToLeft, string[] values)
    {
        var result = new StringBuilder(translation.Length + 32);
        for (int i = 0; i < translation.Length; i++)
        {
            char c = translation[i];
            if (c is not ('{' or '}')) { result.Append(c); continue; }
            int end = translation.IndexOf('}', i);
            if (c == '{' && end > i && int.TryParse(translation.AsSpan(i + 1, end - i - 1), NumberStyles.None, CultureInfo.InvariantCulture, out int index) && index < count)
            {
                if (isRightToLeft && values[index].Length > 0) result.Append(ValueStart).Append(values[index]).Append(ValueEnd);
                else result.Append(values[index]);
                i = end;
                continue;
            }
            // Two braces stand for one.
            result.Append(c);
            if (i + 1 < translation.Length && translation[i + 1] == c) i++;
        }
        return result.ToString();
    }
}
