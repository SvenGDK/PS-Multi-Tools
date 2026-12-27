namespace PSMultiTools.Core.Languages;

/// <summary>Marks a constant with a text that is translated later, where it is shown: T(constant). It does the same as <see cref="Texts.Mark"/>.</summary>
[AttributeUsage(AttributeTargets.Field)]
public sealed class TextAttribute : Attribute;
