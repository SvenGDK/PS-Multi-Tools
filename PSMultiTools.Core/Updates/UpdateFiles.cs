using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Updates;

/// <summary>
/// Puts the files of a new version into the folder of the old one. Either all of them are replaced or none, so a full drive or a file in
/// use never leaves a mixed program behind.
/// </summary>
internal static class UpdateFiles
{
    private const string New = ".psmt-new";
    private const string Old = ".psmt-old";
    private static readonly TimeSpan BetweenAttempts = TimeSpan.FromMilliseconds(500);

    /// <summary>Replaces files with the same name. All other files of the target stay.</summary>
    /// <param name="attempts">Virus scanners and the old process can hold a file for a moment.</param>
    public static void Replace(string source, string targetFolder, int attempts = 20)
    {
        var files = new List<(string Path, bool IsAdded)>();
        try
        {
            foreach (string file in Directory.EnumerateFiles(source, "*", SearchOption.AllDirectories))
            {
                string target = Path.Combine(targetFolder, Path.GetRelativePath(source, file));
                Folders.Create(Path.GetDirectoryName(target)!);
                // Links stay links. In the bundle of macOS some files are in another folder, and a file in place of its link cannot be signed.
                if (File.Exists(target) && File.ResolveLinkTarget(target, returnFinalTarget: true) is { } real) target = real.FullName;
                files.Add((target, !File.Exists(target)));
                File.Copy(file, target + New, overwrite: true);
            }
            foreach (var (target, _) in files) Exchange(target, attempts);
        }
        catch
        {
            foreach (var (target, isAdded) in files) Restore(target, isAdded);
            throw;
        }
        foreach (var (target, _) in files) Delete(target + Old);
    }

    /// <summary>Removes files that were still in use after an update. Called at the start of the program.</summary>
    /// <returns>False when a file is still in use.</returns>
    public static bool RemoveOld(string folder)
    {
        bool isClean = true;
        foreach (string file in FolderTree.Paths(folder, "*" + Old).ToList())
        {
            string target = file[..^Old.Length];
            // The computer was turned off in the middle of the exchange.
            if (!File.Exists(target)) Restore(target, isAdded: false);
            Delete(file);
            isClean &= !File.Exists(file);
        }
        return isClean;
    }

    /// <summary>
    /// The old file gets another name first. Windows allows this for programs that are running, but does not let them be overwritten. macOS
    /// remembers the signature of a program file and would stop the program when its content changed in place.
    /// </summary>
    private static void Exchange(string target, int attempts)
    {
        for (int attempt = 1; ; attempt++)
        {
            try
            {
                if (File.Exists(target)) File.Move(target, target + Old, overwrite: true);
                File.Move(target + New, target);
                return;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                if (attempt == attempts) throw new UserException(T($"{target} cannot be replaced. {UserException.Describe(ex)}"), ex);
                Thread.Sleep(BetweenAttempts);
            }
        }
    }

    private static void Restore(string target, bool isAdded)
    {
        // Without its new file the exchange was already done.
        if (isAdded && !File.Exists(target + New)) Delete(target);
        Delete(target + New);
        if (!File.Exists(target + Old)) return;
        try { File.Move(target + Old, target, overwrite: true); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{target} could not be restored", ex); }
    }

    private static void Delete(string path)
    {
        if (!File.Exists(path)) return;
        try
        {
            if (OperatingSystem.IsWindows()) File.SetAttributes(path, FileAttributes.Normal);
            File.Delete(path);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Info($"{path} stays until the next start: {ex.Message}"); }
    }
}
