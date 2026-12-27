using Avalonia.Input;

namespace PSMultiTools.Controls;

/// <summary>The shortcuts of the program: with Ctrl on Windows and Linux, with Cmd on macOS.</summary>
public static class Shortcuts
{
    public static KeyGesture Search { get; } = With(Key.K);

    public static KeyGesture Save { get; } = With(Key.S);

    /// <summary>Starts the job of a page.</summary>
    public static KeyGesture Start { get; } = With(Key.Enter);

    public static KeyGesture Undo { get; } = With(Key.Z);

    public static KeyGesture Redo { get; } = OperatingSystem.IsMacOS() ? new KeyGesture(Key.Z, KeyModifiers.Meta | KeyModifiers.Shift) : With(Key.Y);

    public static KeyGesture Back { get; } = OperatingSystem.IsMacOS() ? With(Key.OemOpenBrackets) : new KeyGesture(Key.Left, KeyModifiers.Alt);

    /// <summary>The keyboards of most Macs have no Delete key. There the Finder deletes with Cmd and Backspace.</summary>
    public static KeyGesture Delete { get; } = OperatingSystem.IsMacOS() ? With(Key.Back) : new KeyGesture(Key.Delete);

    public static bool IsDelete(KeyEventArgs e) => e.Key == Key.Delete || Delete.Matches(e);

    /// <summary>Shown in the search field of the home page.</summary>
    public static string SearchText { get; } = OperatingSystem.IsMacOS() ? "⌘K" : "Ctrl+K";

    private static KeyGesture With(Key key) => new(key, OperatingSystem.IsMacOS() ? KeyModifiers.Meta : KeyModifiers.Control);
}
