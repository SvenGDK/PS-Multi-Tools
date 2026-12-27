namespace PSMultiTools.Languages;

/// <summary>
/// Translates a text in a view: Text="{lang:T 'Open folder'}". Pages are created again when the language changes. A quotation mark in the text
/// needs a backslash in front.
/// </summary>
public sealed class T(string text)
{
    /// <summary>Tells which meaning of a word is meant: {lang:T 'Play', Explanation='game'}.</summary>
    public string? Explanation { get; set; }

    public string ProvideValue() => Explanation is null ? Texts.T(text) : Texts.T(text, Explanation);
}
