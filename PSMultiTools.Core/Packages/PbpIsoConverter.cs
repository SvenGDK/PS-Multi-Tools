using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using Microsoft.Win32.SafeHandles;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Packages;

/// <summary>
/// PSP disc image to signed PBP file and back. The work is done by the external program IsoPbpConverter, which only exists for Windows.
/// It has a window and tells nothing to other programs, so a copy of it runs hidden in an own folder with a settings file that turns on its log.
/// The log is written when a job ends, no matter how.
/// </summary>
public static partial class PbpIsoConverter
{
    private const string Settings = "WriteLog = True\r\nSingleInstance = False\r\n";

    /// <summary>The program asks for .NET 2.0, which is an optional part of Windows. It also runs with version 4, which is always there.</summary>
    private const string Runtime = """<?xml version="1.0"?><configuration><startup useLegacyV2RuntimeActivationPolicy="true"><supportedRuntime version="v4.0"/><supportedRuntime version="v2.0.50727"/></startup></configuration>""";

    public static ExternalTool Tool => ExternalTool.WindowsOnly("IsoPbpConverter.exe");

    /// <summary>Packs an image into a signed EBOOT.PBP in the output folder.</summary>
    /// <param name="startPicture">Shown when the game starts, PNG, JPG or BMP. Null for none.</param>
    /// <returns>Path of the created EBOOT.PBP.</returns>
    public static async Task<string> ToPbpAsync(string iso, string? startPicture, string outputFolder, Operation operation)
    {
        CheckImage(iso);
        return await RunAsync(iso, startPicture, outputFolder, T("Converting the image"), operation).ConfigureAwait(false);
    }

    /// <summary>Extracts the image from a PBP file into the output folder. The program names it after the disc id.</summary>
    /// <returns>Path of the created ISO file.</returns>
    public static async Task<string> ToIsoAsync(string pbp, string outputFolder, Operation operation)
    {
        using (var file = PbpFile.Open(pbp))
            if (file.Content != PbpContent.PspDisc) throw new UserException(T($"{Path.GetFileName(pbp)} does not contain a PSP disc image. Its content is: {PbpFile.Describe(file.Content)}."));
        return await RunAsync(pbp, null, outputFolder, T("Extracting the image"), operation).ConfigureAwait(false);
    }

    /// <summary>The program looks for the same text at the start of the volume.</summary>
    private static void CheckImage(string iso)
    {
        using var file = new FileStream(iso, FileMode.Open, FileAccess.Read, FileShare.Read);
        var system = file.ReadUpTo(0x8000, 0x28).Bytes;
        if (system.Length < 0x28 || !system[1..].StartsWith("CD001"u8) || !(system[8..].StartsWith("PSP GAME"u8) || system[8..].StartsWith("UMD VIDEO"u8) || system[8..].StartsWith("UMD AUDIO"u8)))
            throw new UserException(T($"{Path.GetFileName(iso)} is not a PSP disc image. Compressed images (CSO) have to be converted to ISO first."));
    }

    private static async Task<string> RunAsync(string input, string? picture, string outputFolder, string status, Operation operation)
    {
        if (!OperatingSystem.IsWindows()) throw new UserException(T("This conversion needs the program IsoPbpConverter, which only runs on Windows."));
        Tool.Require();
        Folders.Create(outputFolder);
        DiskSpace.Require(outputFolder, ByteSize.OfFile(input));
        string work = Path.Combine(AppPaths.CacheFolder("IsoPbpConverter"), Guid.NewGuid().ToString("N"));
        // The program writes into its own folder, the result is then moved into the chosen folder with the name the program chose.
        string output = Path.Combine(outputFolder, $".isopbp.{Guid.NewGuid():N}");
        Folders.Create(work);
        Folders.Create(output);
        try
        {
            string program = Path.Combine(work, "IsoPbpConverter.exe"), log = Path.ChangeExtension(program, ".log");
            File.Copy(Tool.Path, program);
            File.WriteAllText(Path.ChangeExtension(program, ".ini"), Settings);
            File.WriteAllText(program + ".config", Runtime);

            operation.Begin(status);
            string[] arguments = picture is null ? [input, "-c", "-d", output] : [input, picture, "-c", "-d", output];
            using var process = ExternalTool.At(program).Launch(arguments, work, hideWindow: true, new Dictionary<string, string> { ["TEMP"] = work, ["TMP"] = work });
            string text = await WaitForLogAsync(process, work, log, ByteSize.OfFile(input), status, operation).ConfigureAwait(false);
            // The keys of the image help nobody and make the log hard to read.
            foreach (string line in text.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Where(l => !l.StartsWith("KEY", StringComparison.Ordinal) && !l.Contains(" key: ", StringComparison.Ordinal))) operation.Log(line);

            string? result = Directory.EnumerateFiles(output).FirstOrDefault(f => ByteSize.OfFile(f) > 0);
            if (result is null || !text.Contains("Complete", StringComparison.Ordinal)) throw new UserException(T($"IsoPbpConverter could not convert {Path.GetFileName(input)}. Games with changed files are often refused."));
            // The program names an EBOOT.PBP, or an ISO after the disc id. The name is kept.
            string target = FileNames.MakeUnique(Path.Combine(outputFolder, Path.GetFileName(result)));
            File.Move(result, target, overwrite: false);
            operation.Report(1, 1);
            return target;
        }
        finally
        {
            Remove(output);
            Remove(work);
        }
    }

    /// <summary>Waits for the log and closes the program, which would stay open otherwise.</summary>
    [SupportedOSPlatform("windows")]
    private static async Task<string> WaitForLogAsync(Process process, string work, string log, long inputSize, string status, Operation operation)
    {
        try
        {
            while (true)
            {
                if (File.Exists(log) && TryRead(log) is { Length: > 0 } text) return text;
                if (process.HasExited) throw new UserException(T("IsoPbpConverter was closed before the conversion was finished."));
                if (BytesRead(work) is > 0 and var read) operation.Report(Math.Min(read, inputSize - 1), inputSize, status);
                await Task.Delay(300, operation.Token).ConfigureAwait(false);
            }
        }
        finally
        {
            try { if (!process.HasExited) process.Kill(entireProcessTree: true); await process.WaitForExitAsync(CancellationToken.None).ConfigureAwait(false); }
            catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception or AggregateException) { AppLog.Error("IsoPbpConverter could not be closed", ex); }
        }
    }

    /// <summary>The program unpacks its worker into the temporary folder. How much that has read tells the progress.</summary>
    [SupportedOSPlatform("windows")]
    private static long BytesRead(string work)
    {
        foreach (string name in (string[])["signnp", "npdpc"])
            foreach (var worker in Process.GetProcessesByName(name))
                using (worker)
                {
                    try
                    {
                        if (worker.MainModule?.FileName.StartsWith(work, StringComparison.OrdinalIgnoreCase) == true && GetProcessIoCounters(worker.SafeHandle, out var counters)) return (long)counters.ReadBytes;
                    }
                    catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception) { /* It has just ended. */ }
                }
        return 0;
    }

    private static string? TryRead(string file)
    {
        try { return File.ReadAllText(file); }
        catch (IOException) { return null; }
    }

    private static void Remove(string folder)
    {
        try { Directory.Delete(folder, recursive: true); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"Could not delete {folder}", ex); }
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct IoCounters
    {
        public ulong Reads, Writes, Others, ReadBytes, WrittenBytes, OtherBytes;
    }

    [LibraryImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool GetProcessIoCounters(SafeProcessHandle process, out IoCounters counters);
}
