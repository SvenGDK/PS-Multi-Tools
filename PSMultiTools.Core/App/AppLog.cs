using System.Globalization;

namespace PSMultiTools.Core.App;

/// <summary>Writes one log file per day and keeps the last ten.</summary>
public static class AppLog
{
    private const int KeepFiles = 10;
    private static readonly Lock Gate = new();
    private static bool cleaned;

    public static void Info(string message) => Write("INFO", message, null);

    public static void Error(string message, Exception? error = null) => Write("ERROR", message, error);

    private static void Write(string level, string message, Exception? error)
    {
        lock (Gate)
        {
            try
            {
                var now = DateTime.Now;
                string file = Path.Combine(AppPaths.Logs, $"psmt-{now:yyyyMMdd}.log");
                string text = string.Create(CultureInfo.InvariantCulture, $"{now:HH:mm:ss.fff} {level} {Texts.InEnglish(message)}{Environment.NewLine}");
                if (error is not null) text += error + Environment.NewLine;
                // The message of an error is in the language of the user.
                if (error is not null && Texts.InEnglish(error.Message) is var english && english != error.Message) text += $"In English: {english}{Environment.NewLine}";
                File.AppendAllText(file, text);
                if (!cleaned) { cleaned = true; Clean(); }
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                // Logging must never stop the program.
            }
        }
    }

    private static void Clean()
    {
        foreach (string old in Directory.GetFiles(AppPaths.Logs, "psmt-*.log").OrderDescending(StringComparer.Ordinal).Skip(KeepFiles)) File.Delete(old);
    }
}
