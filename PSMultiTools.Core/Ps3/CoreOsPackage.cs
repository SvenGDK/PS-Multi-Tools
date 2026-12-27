using System.Security.Cryptography;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Ps3;

/// <summary>
/// Encrypted CoreOS package (CORE_OS_PACKAGE.pkg) of the firmware. The external program fwpkg does the work, because it has the firmware keys.
/// </summary>
public static class CoreOsPackage
{
    /// <summary>The program always ends without an error code, so its messages and files have to be checked.</summary>
    private static ExternalTool Tool => ExternalTool.Bundled("fwpkg");

    /// <summary>Decrypts a package into an image.</summary>
    public static async Task<CoreOsImage> DecryptAsync(string package, string target, Operation operation)
    {
        CheckPackage(package);
        string temporary = TemporaryFile();
        try
        {
            await RunAsync("d", package, temporary, operation).ConfigureAwait(false);
            CoreOsImage image;
            try { image = CoreOsImage.Load(temporary); }
            catch (UserException ex)
            {
                throw new UserException(T($"{Path.GetFileName(package)} could not be decrypted. fwpkg has no key for this firmware, or it is not a CoreOS package."), ex);
            }
            FinishFile(temporary, target, operation);
            return image;
        }
        finally { File.Delete(temporary); }
    }

    /// <summary>Encrypts an image and checks the package by decrypting it again.</summary>
    public static async Task EncryptAsync(string image, string target, Operation operation)
    {
        CoreOsImage.Load(image);
        string temporary = TemporaryFile(), check = TemporaryFile();
        try
        {
            await RunAsync("e", image, temporary, operation).ConfigureAwait(false);
            operation.Begin(T("Checking the package"));
            await RunAsync("d", temporary, check, operation).ConfigureAwait(false);
            long before = ByteSize.OfFile(image), after = ByteSize.OfFile(check);
            if (before != after || !Hash(image).SequenceEqual(Hash(check)))
            {
                throw new UserException(T($"fwpkg wrote a damaged package: only {ByteSize.Format(after)} of {ByteSize.Format(before)} can be read again. The package was deleted, because a console cannot start with it. This version of fwpkg does not finish its compressed data. Use a corrected one."));
            }
            FinishFile(temporary, target, operation);
        }
        finally
        {
            File.Delete(temporary);
            File.Delete(check);
        }
    }

    private static async Task RunAsync(string mode, string source, string target, Operation operation)
    {
        var tool = Tool;
        tool.Require();
        // A crash leaves a report in the working folder.
        var run = await tool.RunAsync([mode, source, target], operation, new ToolRunOptions
        {
            WorkingDirectory = AppPaths.CacheFolder("fwpkg"),
            LogOutput = false,
            Environment = new Dictionary<string, string> { ["CYGWIN"] = "nodosfilewarning" },
        }).ConfigureAwait(false);
        foreach (string line in run.Output.Split('\n').Where(l => l.Contains("Size:", StringComparison.Ordinal) || l.Contains("Start:", StringComparison.Ordinal)))
            operation.Log(line.Replace('\t', ' ').Trim());
        string? error = run.Errors.Split('\n').FirstOrDefault(l => l.StartsWith("ERROR", StringComparison.Ordinal));
        if (error is not null || new FileInfo(target) is not { Exists: true, Size: > 0 })
            throw new UserException(Sentences(mode == "d" ? T($"fwpkg could not decrypt {Path.GetFileName(source)}.") : T($"fwpkg could not encrypt {Path.GetFileName(source)}."), error ?? T("It wrote no data.")));
    }

    private static void CheckPackage(string path)
    {
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        var head = file.ReadUpTo(0, 0x20).Bytes;
        if (head.Length < 0x20 || head.U32Be(0) != SelfFile.Magic || head.U16Be(0x0A) != 3)
            throw new UserException(T($"{Path.GetFileName(path)} is not an encrypted system package. Choose CORE_OS_PACKAGE.pkg from the unpacked firmware."));
    }

    private static string TemporaryFile() => Path.Combine(AppPaths.CacheFolder("fwpkg"), $"{Guid.NewGuid():N}.tmp");

    private static void FinishFile(string source, string target, Operation operation)
    {
        using var input = File.OpenRead(source);
        using var output = new OutputFile(target, input.Length);
        input.CopyBytesTo(output.Stream, input.Length, operation, status: T($"Writing {Path.GetFileName(target)}"));
        output.Commit();
    }

    private static byte[] Hash(string path)
    {
        using var file = File.OpenRead(path);
        return SHA256.HashData(file);
    }
}
