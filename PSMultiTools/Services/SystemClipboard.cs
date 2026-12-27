using Avalonia.Input.Platform;

namespace PSMultiTools.Services;

/// <summary>Copies text to the clipboard.</summary>
public static class SystemClipboard
{
    public static async Task<bool> SetTextAsync(string text)
    {
        if (AppHost.Files.Owner?.Clipboard is not { } clipboard) return false;
        try { await clipboard.SetTextAsync(text); return true; }
        catch (Exception ex) when (ex is InvalidOperationException or System.Runtime.InteropServices.COMException or TimeoutException)
        {
            Core.App.AppLog.Error("The clipboard is not available", ex);
            AppHost.Toasts.Error(T("The clipboard is in use by another program. Try again."));
            return false;
        }
    }
}
