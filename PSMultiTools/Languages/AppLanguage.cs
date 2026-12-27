using System.Text.RegularExpressions;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Media;

namespace PSMultiTools.Languages;

/// <summary>What the window needs besides the texts of the pages: the direction of a language, fonts with its letters and the texts inside of the controls.</summary>
internal static partial class AppLanguage
{
    /// <summary>These marks set the direction of the text between them, whatever stands around it.</summary>
    private const char ToTheRight = '\u2066', ToTheLeft = '\u2067', End = '\u2069';

    /// <summary>Inter has Latin and Cyrillic letters. The others come from the systems: first the fonts of Windows, then macOS, then the usual ones of Linux.</summary>
    private static string Fonts => Texts.Current.Code switch
    {
        "ar" or "fa" => "Segoe UI, SF Arabic, Geeza Pro, Noto Sans Arabic, Noto Naskh Arabic, DejaVu Sans, ",
        "ja" => "Yu Gothic UI, Meiryo, Hiragino Sans, Noto Sans CJK JP, Noto Sans JP, IPAPGothic, ",
        "ko" => "Malgun Gothic, Apple SD Gothic Neo, Noto Sans CJK KR, Noto Sans KR, NanumGothic, ",
        "zh-Hans" => "Microsoft YaHei UI, PingFang SC, Noto Sans CJK SC, Noto Sans SC, WenQuanYi Micro Hei, ",
        "zh-Hant" => "Microsoft JhengHei UI, PingFang TC, Noto Sans CJK TC, Noto Sans TC, ",
        _ => "",
    };

    public static FlowDirection Direction => Texts.Current.IsRightToLeft ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

    /// <summary>Menus of text boxes and scroll bars, and the file window of Linux systems without an own one. The names belong to Avalonia.</summary>
    private static readonly (string Key, string Text)[] ControlTexts =
    [
        ("StringTextFlyoutCutText", Mark("Cut")),
        ("StringTextFlyoutCopyText", Mark("Copy")),
        ("StringTextFlyoutPasteText", Mark("Paste")),
        ("StringScrollBarScrollHere", Mark("Scroll here")),
        ("StringScrollBarTop", Mark("To the top")),
        ("StringScrollBarBottom", Mark("To the bottom")),
        ("StringScrollBarPageUp", Mark("One page up")),
        ("StringScrollBarPageDown", Mark("One page down")),
        ("StringScrollBarScrollUp", Mark("Scroll up")),
        ("StringScrollBarScrollDown", Mark("Scroll down")),
        ("StringScrollBarLeftEdge", Mark("To the left edge")),
        ("StringScrollBarRightEdge", Mark("To the right edge")),
        ("StringScrollBarPageLeft", Mark("One page to the left")),
        ("StringScrollBarPageRight", Mark("One page to the right")),
        ("StringScrollBarScrollLeft", Mark("Scroll to the left")),
        ("StringScrollBarScrollRight", Mark("Scroll to the right")),
        ("StringManagedFileChooserOkText", Mark("OK")),
        ("StringManagedFileChooserCancelText", Mark("Cancel")),
        ("StringManagedFileChooserFileNamePlaceholder", Mark("File name")),
        ("StringManagedFileChooserNameColumn", Mark("Name")),
        ("StringManagedFileChooserSizeColumn", Mark("Size")),
        ("StringManagedFileChooserTypeColumn", Mark("Type")),
        ("StringManagedFileChooserDateModifiedColumn", Mark("Modified")),
        ("StringManagedFileChooserShowHiddenFilesText", Mark("Show hidden files")),
        ("StringManagedFileChooserOverwritePromptConfirmText", Mark("Yes")),
        ("StringManagedFileChooserOverwritePromptCancelText", Mark("No")),
    ];

    static AppLanguage() => TextBlock.TextProperty.Changed.AddClassHandler<TextBlock>((block, _) => SetDirection(block));

    [GeneratedRegex(@"[\u0590-\u08FF\uFB1D-\uFEFC]")]
    private static partial Regex LettersToTheLeft();

    /// <summary>
    /// In Arabic and Persian every text gets marks for its own direction. Without them "7.xx" becomes "xx.7" on a page that runs from right to left,
    /// and the hint in a field for paths, which runs from left to right, is mixed up.
    /// </summary>
    private static void SetDirection(TextBlock block)
    {
        // Texts that can be copied stay as they are.
        if (!Texts.Current.IsRightToLeft || block is SelectableTextBlock || block.Text is not { Length: > 1 } text || text[0] is ToTheRight or ToTheLeft) return;
        block.SetCurrentValue(TextBlock.TextProperty, string.Join('\n', text.ReplaceLineEndings("\n").Split('\n').Select(l => $"{(LettersToTheLeft().IsMatch(l) ? ToTheLeft : ToTheRight)}{l}{End}")));
    }

    public static void Apply(Application app)
    {
        // Without the right font a Japanese text would get Chinese forms of its letters.
        app.Resources["ContentControlThemeFontFamily"] = new FontFamily($"fonts:Inter#Inter, {Fonts}$Default");
        foreach (var (key, text) in ControlTexts) app.Resources[key] = T(text);
        // Avalonia puts the name of the file in the place of {0}.
        const string Place = "{0}";
        app.Resources["StringManagedFileChooserOverwritePromptFileAlreadyExistsText"] = T($"{Place} already exists. Do you want to replace it?");
        // Screen readers say these names.
        app.Resources["ScrollPosition"] = T("Position");
    }
}
