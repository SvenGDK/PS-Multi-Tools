using Avalonia.Controls;

namespace PSMultiTools.Theme;

/// <summary>
/// Gives the standard controls the colors of our palettes: every row maps resource names of the Fluent theme to one of our tokens.
/// </summary>
internal static class FluentBridge
{
    private static readonly (string Token, string[] Keys)[] Map =
    [
        ("Bg.Sunken", ["TextControlBackground", "TextControlBackgroundPointerOver", "TextControlBackgroundFocused", "ComboBoxBackground", "ComboBoxBackgroundPointerOver", "ComboBoxBackgroundPressed", "ComboBoxBackgroundUnfocused",
            "CheckBoxCheckBackgroundFillUnchecked", "CheckBoxCheckBackgroundFillUncheckedPointerOver", "CheckBoxCheckBackgroundFillUncheckedPressed", "RadioButtonOuterEllipseFill", "RadioButtonOuterEllipseFillPointerOver", "RadioButtonOuterEllipseFillPressed",
            "ToggleSwitchFillOff", "ToggleSwitchFillOffPointerOver", "ToggleSwitchFillOffPressed"]),
        ("Bg.Card", ["TextControlBackgroundDisabled", "ComboBoxBackgroundDisabled", "CheckBoxCheckBackgroundFillUncheckedDisabled", "RadioButtonOuterEllipseFillDisabled", "ToggleSwitchFillOffDisabled", "ExpanderHeaderBackground", "ExpanderContentBackground", "ExpanderHeaderBackgroundDisabled"]),
        ("Bg.CardHover", ["ExpanderHeaderBackgroundPointerOver", "ExpanderHeaderBackgroundPressed", "SystemControlHighlightListLowBrush", "TableViewRowBackgroundPointerOver"]),
        ("Bg.Control", ["ToggleButtonBackground", "SplitButtonBackground", "ScrollBarTrackFillPointerOver"]),
        ("Bg.ControlHover", ["ToggleButtonBackgroundPointerOver", "SplitButtonBackgroundPointerOver", "RepeatButtonBackgroundPointerOver", "TextControlButtonBackgroundPointerOver", "ExpanderChevronBackgroundPointerOver"]),
        ("Bg.ControlPressed", ["ToggleButtonBackgroundPressed", "SplitButtonBackgroundPressed", "RepeatButtonBackgroundPressed", "TextControlButtonBackgroundPressed", "ExpanderChevronBackgroundPressed", "SystemControlHighlightListMediumBrush", "TableViewRowBackgroundPressed"]),
        ("Bg.Popup", ["ComboBoxDropDownBackground", "MenuFlyoutPresenterBackground", "FlyoutPresenterBackground", "ToolTipBackground", "DatePickerFlyoutPresenterBackground", "NotificationCardBackgroundBrush"]),
        ("Bg.PopupHover", ["ComboBoxItemBackgroundPointerOver", "ComboBoxItemBackgroundPressed", "MenuFlyoutItemBackgroundPointerOver", "MenuFlyoutItemBackgroundPressed", "MenuFlyoutSubItemBackgroundPointerOver"]),
        ("Line", ["ExpanderHeaderBorderBrush", "ExpanderContentBorderBrush", "ExpanderHeaderBorderBrushDisabled", "ExpanderHeaderBorderBrushPointerOver", "ExpanderHeaderBorderBrushPressed", "TextControlBorderBrushDisabled", "ComboBoxBorderBrushDisabled", "SystemControlBackgroundBaseLowBrush", "SliderTrackFill", "SliderTrackFillPointerOver", "SliderTrackFillPressed", "SliderTrackFillDisabled", "TableViewColumnHeaderSeparatorBackground", "MenuFlyoutSeparatorBackground"]),
        ("Line.Strong", ["TextControlBorderBrush", "TextControlBorderBrushPointerOver", "ComboBoxBorderBrush", "ComboBoxBorderBrushPointerOver", "ComboBoxBorderBrushPressed", "ComboBoxDropDownBorderBrush", "MenuFlyoutPresenterBorderBrush", "FlyoutBorderThemeBrush", "ToolTipBorderBrush", "ToggleButtonBorderBrush",
            "ToggleButtonBorderBrushPointerOver", "CheckBoxCheckBackgroundStrokeUnchecked", "CheckBoxCheckBackgroundStrokeUncheckedPointerOver", "CheckBoxCheckBackgroundStrokeUncheckedPressed", "CheckBoxCheckBackgroundStrokeUncheckedDisabled", "RadioButtonOuterEllipseStroke", "RadioButtonOuterEllipseStrokePointerOver",
            "RadioButtonOuterEllipseStrokePressed", "RadioButtonOuterEllipseStrokeDisabled", "ToggleSwitchStrokeOff", "ToggleSwitchStrokeOffPointerOver", "ToggleSwitchStrokeOffPressed", "ToggleSwitchStrokeOffDisabled", "SplitButtonBorderBrush"]),
        ("Fg", ["TextControlForeground", "TextControlForegroundPointerOver", "TextControlForegroundFocused", "ComboBoxForeground", "ComboBoxForegroundFocused", "ComboBoxForegroundFocusedPressed", "ComboBoxItemForeground", "ComboBoxItemForegroundPointerOver", "ComboBoxItemForegroundPressed", "ComboBoxItemForegroundSelected",
            "ComboBoxItemForegroundSelectedPointerOver", "ComboBoxItemForegroundSelectedPressed", "MenuFlyoutItemForeground", "MenuFlyoutItemForegroundPointerOver", "MenuFlyoutItemForegroundPressed", "ToolTipForeground", "CheckBoxForegroundChecked", "CheckBoxForegroundCheckedPointerOver", "CheckBoxForegroundCheckedPressed",
            "CheckBoxForegroundUnchecked", "CheckBoxForegroundUncheckedPointerOver", "CheckBoxForegroundUncheckedPressed", "CheckBoxForegroundIndeterminate", "RadioButtonForeground", "RadioButtonForegroundPointerOver", "RadioButtonForegroundPressed", "ToggleSwitchContentForeground", "ToggleButtonForeground",
            "ToggleButtonForegroundPointerOver", "ToggleButtonForegroundPressed", "ExpanderHeaderForeground", "ExpanderHeaderForegroundPointerOver", "ExpanderHeaderForegroundPressed", "SystemControlHighlightAltBaseHighBrush", "SystemControlForegroundBaseHighBrush", "SplitButtonForeground", "SplitButtonForegroundPointerOver",
            "TableViewRowForegroundPointerOver", "TableViewRowForegroundPressed", "TableViewRowForegroundSelected", "TableViewRowForegroundSelectedPointerOver", "TableViewRowForegroundSelectedPressed"]),
        ("Fg.Dim", ["ComboBoxDropDownGlyphForeground", "ComboBoxDropDownGlyphForegroundFocused", "ComboBoxDropDownGlyphForegroundFocusedPressed", "TextControlButtonForeground", "TextControlButtonForegroundPointerOver", "ExpanderChevronForeground", "ExpanderChevronForegroundPointerOver", "ExpanderChevronForegroundPressed",
            "MenuFlyoutSubItemChevron", "MenuFlyoutSubItemChevronPointerOver", "ToggleSwitchKnobFillOff", "ToggleSwitchKnobFillOffPointerOver", "ToggleSwitchKnobFillOffPressed", "MenuFlyoutItemKeyboardAcceleratorTextForeground"]),
        ("Fg.Muted", ["TextControlPlaceholderForeground", "TextControlPlaceholderForegroundPointerOver", "TextControlPlaceholderForegroundFocused", "ComboBoxPlaceHolderForeground"]),
        ("Fg.Disabled", ["TextControlForegroundDisabled", "TextControlPlaceholderForegroundDisabled", "ComboBoxForegroundDisabled", "ComboBoxDropDownGlyphForegroundDisabled", "ComboBoxItemForegroundDisabled", "MenuFlyoutItemForegroundDisabled", "CheckBoxForegroundCheckedDisabled", "CheckBoxForegroundUncheckedDisabled",
            "RadioButtonForegroundDisabled", "ToggleButtonForegroundDisabled", "ExpanderHeaderForegroundDisabled", "SystemControlDisabledBaseMediumLowBrush", "ToggleSwitchHeaderForegroundDisabled", "ToggleSwitchKnobFillOffDisabled", "CheckBoxCheckBackgroundFillCheckedDisabled", "SliderTrackValueFillDisabled", "SliderThumbBackgroundDisabled", "RepeatButtonForegroundDisabled"]),
        ("Accent", ["CheckBoxCheckBackgroundFillChecked", "CheckBoxCheckBackgroundFillIndeterminate", "RadioButtonOuterEllipseCheckedFill", "RadioButtonOuterEllipseCheckedStroke", "ToggleSwitchFillOn", "SliderTrackValueFill", "SliderThumbBackground", "ToggleButtonBackgroundChecked", "ToggleButtonBorderBrushChecked",
            "SystemControlHighlightAccentBrush", "TextControlBorderBrushFocused", "ComboBoxBackgroundBorderBrushFocused", "CheckBoxCheckBackgroundStrokeChecked"]),
        ("Accent.Hover", ["CheckBoxCheckBackgroundFillCheckedPointerOver", "CheckBoxCheckBackgroundFillIndeterminatePointerOver", "RadioButtonOuterEllipseCheckedFillPointerOver", "RadioButtonOuterEllipseCheckedStrokePointerOver", "ToggleSwitchFillOnPointerOver", "SliderTrackValueFillPointerOver", "SliderThumbBackgroundPointerOver",
            "ToggleButtonBackgroundCheckedPointerOver", "ToggleButtonBorderBrushCheckedPointerOver", "CheckBoxCheckBackgroundStrokeCheckedPointerOver"]),
        ("Accent.Pressed", ["CheckBoxCheckBackgroundFillCheckedPressed", "RadioButtonOuterEllipseCheckedFillPressed", "RadioButtonOuterEllipseCheckedStrokePressed", "ToggleSwitchFillOnPressed", "SliderTrackValueFillPressed", "SliderThumbBackgroundPressed", "ToggleButtonBackgroundCheckedPressed"]),
        ("Accent.Soft", ["ComboBoxItemBackgroundSelected", "ComboBoxItemBackgroundSelectedPointerOver", "ComboBoxItemBackgroundSelectedPressed", "SystemControlHighlightListAccentLowBrush", "SystemControlHighlightListAccentMediumBrush", "SystemControlHighlightListAccentHighBrush",
            "TableViewRowBackgroundSelected", "TableViewRowBackgroundSelectedPointerOver", "TableViewRowBackgroundSelectedPressed", "TreeViewItemBackgroundSelected", "TreeViewItemBackgroundSelectedPointerOver", "TreeViewItemBackgroundSelectedPressed"]),
        ("Accent.Selection", ["TextControlSelectionHighlightColor"]),
        ("Fg.OnAccent", ["CheckBoxCheckGlyphForegroundChecked", "CheckBoxCheckGlyphForegroundCheckedPointerOver", "CheckBoxCheckGlyphForegroundCheckedPressed", "CheckBoxCheckGlyphForegroundIndeterminate", "RadioButtonCheckGlyphFill", "RadioButtonCheckGlyphFillPointerOver", "RadioButtonCheckGlyphFillPressed",
            "ToggleSwitchKnobFillOn", "ToggleSwitchKnobFillOnPointerOver", "ToggleSwitchKnobFillOnPressed", "ToggleButtonForegroundChecked", "ToggleButtonForegroundCheckedPointerOver", "ToggleButtonForegroundCheckedPressed"]),
        ("Bad", ["SystemControlErrorTextForegroundBrush"]),
    ];

    public static void Apply(ResourceDictionary palettes)
    {
        foreach (var dictionary in palettes.ThemeDictionaries.Values.OfType<ResourceDictionary>())
            foreach (var (token, keys) in Map)
                if (dictionary.TryGetValue(token, out object? brush))
                    foreach (string key in keys) dictionary[key] = brush;
    }
}
