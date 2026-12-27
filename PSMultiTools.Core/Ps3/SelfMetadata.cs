using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Ps3;

/// <summary>The encrypted part of a SELF header. The external program readself reads it when the user has the key files.</summary>
public static class SelfMetadata
{
    /// <summary>Folder in which readself looks for key files: the variable SONY_KEYS, or ".ps3" in the home folder.</summary>
    public static string KeyFolder => Environment.GetEnvironmentVariable("SONY_KEYS") is { Length: > 0 } folder
        ? folder : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".ps3");

    public static bool HasKeys => Directory.Exists(KeyFolder) && Directory.EnumerateFiles(KeyFolder).Any();

    /// <summary>The section "Encrypted Metadata" as text, or null when the program or a matching key is missing.</summary>
    public static async Task<string?> ReadAsync(string path, Operation operation)
    {
        var tool = ExternalTool.Bundled("readself");
        if (!tool.Exists || !HasKeys) return null;
        try
        {
            var run = await tool.RunAsync([path], operation, new ToolRunOptions
            {
                WorkingDirectory = AppPaths.CacheFolder("readself"), LogOutput = false,
                Environment = new Dictionary<string, string> { ["CYGWIN"] = "nodosfilewarning", ["SONY_KEYS"] = KeyFolder },
            }).ConfigureAwait(false);
            return SelfReport.FindMetadata(run.Output);
        }
        catch (UserException ex)
        {
            AppLog.Error("readself could not be used", ex);
            return null;
        }
    }
}
