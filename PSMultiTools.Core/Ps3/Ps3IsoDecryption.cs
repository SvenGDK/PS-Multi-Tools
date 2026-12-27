using System.Globalization;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Ps3;

/// <summary>Decrypts disc images with the external program ps3dec and checks the result.</summary>
public static class Ps3IsoDecryption
{
    /// <summary>Suggested name for the result: "Game.iso" becomes "Game_decrypted.iso".</summary>
    public static string SuggestName(string iso) => Path.GetFileNameWithoutExtension(iso) + "_decrypted.iso";

    /// <summary>Stops when an image does not have to or cannot be decrypted.</summary>
    /// <returns>Title ID of the game, or "".</returns>
    public static string Check(string iso)
    {
        if (SplitFiles.IsPart(iso)) throw new UserException(T("The image is split. Join its parts first."));
        if (!FileNames.HasExtension(iso, ".iso")) throw new UserException(T("ps3dec only opens files with the extension .iso."));
        using var image = Ps3Iso.Open(iso);
        if (!image.IsPs3) throw new UserException(T($"{Path.GetFileName(iso)} is not a PS3 disc image. It has no folder PS3_GAME."));
        if (image.IsEncrypted == false) throw new UserException(T($"{Path.GetFileName(iso)} is already decrypted."));
        if (!image.IsComplete) throw new UserException(T($"{Path.GetFileName(iso)} is incomplete: {ByteSize.Format(image.Data.Length)} of {ByteSize.Format(image.ExpectedSize)}."));
        return image.ReadSfo()?.Text("TITLE_ID") ?? "";
    }

    /// <param name="iso">The encrypted image.</param>
    /// <param name="key">32 hex characters.</param>
    /// <param name="target">The new image. An existing file is replaced when everything worked.</param>
    /// <param name="operation">Log and cancellation. ps3dec reports no progress.</param>
    public static async Task DecryptAsync(string iso, string key, string target, Operation operation)
    {
        var tool = ExternalTool.Bundled("ps3dec");
        tool.Require();
        Check(iso);
        (iso, target) = (Path.GetFullPath(iso), Path.GetFullPath(target));
        string targetFolder = Path.GetDirectoryName(target)!;
        Folders.Create(targetFolder);
        // The program writes a folder with logs into its working folder.
        var options = new ToolRunOptions { WorkingDirectory = AppPaths.CacheFolder("ps3dec"), LogOutput = false };

        // Version 0.2 (Windows) always writes next to the image and replaces what is there. Version 2.0 (Linux, macOS) takes the image without an option and writes into any folder.
        bool isOld = (await tool.RunAsync(["--help"], operation, options).ConfigureAwait(false)).Output.Contains("--iso", StringComparison.Ordinal);
        string folder = Path.Combine(targetFolder, $".ps3dec-{Guid.NewGuid():N}"), output = isOld ? iso + "_decrypted.iso" : Path.Combine(folder, "image.iso");
        string? earlier = isOld && File.Exists(output) ? $"{output}.{Guid.NewGuid():N}" : null;
        DiskSpace.Require(isOld ? Path.GetDirectoryName(iso)! : targetFolder, ByteSize.OfFile(iso));
        if (earlier is not null) File.Move(output, earlier);
        if (!isOld) Folders.Create(folder);
        try
        {
            operation.Begin(T($"Decrypting {Path.GetFileName(iso)}"));
            string[] arguments = isOld ? ["--iso", iso, "--dk", key, "--skip"] : [iso, "--dk", key, "--skip", "--output-dir", folder, "--output-name", "image"];
            var run = await tool.RunAsync(arguments, operation, options).ConfigureAwait(false);
            foreach (string line in run.Output.Split('\n').Where(l => l.Contains(" - ", StringComparison.Ordinal) && !l.Contains(key, StringComparison.OrdinalIgnoreCase)))
                operation.Log(line[(line.IndexOf(" - ", StringComparison.Ordinal) + 3)..]);
            if (!File.Exists(output) || !run.Output.Contains("Data written to", StringComparison.Ordinal))
                throw new UserException(Sentences(T($"ps3dec could not decrypt the image."), LastMessage(run)));

            // A wrong key gives a file without any error.
            operation.Begin(T("Checking the result"));
            using (var image = Ps3Iso.Open(output))
                if (image.IsEncrypted == true) throw new UserException(T("The key does not belong to this image. The game files are still not readable after decrypting them."));
            if (output == target) earlier = Discard(earlier);
            else Move(output, target, operation);
        }
        catch
        {
            TryDelete(() => File.Delete(output));
            throw;
        }
        finally
        {
            if (!isOld) TryDelete(() => Directory.Delete(folder, recursive: true));
            if (earlier is not null) File.Move(earlier, output);
        }
    }

    private static string LastMessage(ToolRun run)
    {
        string line = run.LastLine;
        int cut = line.IndexOf(" - ", StringComparison.Ordinal);
        return cut >= 0 ? line[(cut + 3)..] : line;
    }

    /// <summary>Renames the file on the same drive and copies it to another one.</summary>
    private static void Move(string source, string target, Operation operation)
    {
        // The own folder of version 2 is next to the target. On Windows the drive tells whether a file can simply be renamed.
        if (Path.GetDirectoryName(Path.GetDirectoryName(source)) == Path.GetDirectoryName(target)
            || (OperatingSystem.IsWindows() && string.Equals(Path.GetPathRoot(source), Path.GetPathRoot(target), StringComparison.OrdinalIgnoreCase)))
        {
            File.Move(source, target, overwrite: true);
            return;
        }
        using (var input = new FileStream(source, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan))
        using (var output = new OutputFile(target, input.Length))
        {
            input.CopyBytesTo(output.Stream, input.Length, operation, status: T($"Moving the image to {Path.GetDirectoryName(target)}"));
            output.Commit();
        }
        File.Delete(source);
    }

    /// <summary>Deletes the file that was replaced.</summary>
    private static string? Discard(string? file)
    {
        if (file is not null) TryDelete(() => File.Delete(file));
        return null;
    }

    private static void TryDelete(Action delete)
    {
        try { delete(); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error("Temporary files of ps3dec could not be deleted", ex); }
    }
}
