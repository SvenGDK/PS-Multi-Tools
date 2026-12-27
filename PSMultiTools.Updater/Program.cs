using System.Diagnostics;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text.Json;
using PSMultiTools.Core.Updates;

// Another address can be given as argument, for tests with an own server.
string source = args is [var own] ? own : "https://raw.githubusercontent.com/SvenGDK/PS-Multi-Tools/main/";
const string ProgramName = "PSMultiTools.exe";

string folder = AppContext.BaseDirectory;
string package = Path.Combine(folder, "Update.zip.part");
Console.Title = "PS Multi Tools Update";
try
{
    await WaitForProgramAsync();
    using var client = new HttpClient { Timeout = Timeout.InfiniteTimeSpan };
    client.DefaultRequestHeaders.UserAgent.ParseAdd("PSMT-Update/17");

    Console.WriteLine("Looking for the newest version");
    var manifest = JsonSerializer.Deserialize(await client.GetStringAsync(source + "LatestBuild.json"), UpdateJson.Default.UpdateManifest);
    if (manifest?.Packages.GetValueOrDefault("win-x64") is not { } update) throw new InvalidDataException("The version information has no package for Windows.");

    Console.WriteLine($"Version {manifest.Version}");
    await DownloadAsync(client, update);
    Console.WriteLine();
    Console.WriteLine($"Installing into {folder}");
    int count = Install(package, folder);
    File.Delete(package);
    Console.WriteLine($"{count} files are installed. PS Multi Tools starts now.");

    Process.Start(new ProcessStartInfo(Path.Combine(folder, ProgramName)) { UseShellExecute = true, WorkingDirectory = folder })?.Dispose();
    await Task.Delay(1500);
    return 0;
}
catch (Exception ex)
{
    Console.WriteLine();
    Console.WriteLine($"The update failed: {ex.Message}");
    Console.WriteLine("Load the newest version from https://github.com/SvenGDK/PS-Multi-Tools/releases");
    try { File.Delete(package); } catch (IOException) { /* Deleted by the next update. */ }
    Console.WriteLine("Press any key to close this window.");
    if (!Console.IsInputRedirected) Console.ReadKey(intercept: true);
    return 1;
}

// The old version starts this program and then closes.
async Task WaitForProgramAsync()
{
    Console.WriteLine("Waiting until PS Multi Tools is closed");
    var end = DateTime.UtcNow.AddSeconds(60);
    while (Process.GetProcessesByName(Path.GetFileNameWithoutExtension(ProgramName)).Any(RunsHere))
    {
        if (DateTime.UtcNow > end) throw new TimeoutException("PS Multi Tools is still running. Close it and start the update again.");
        await Task.Delay(500);
    }
}

bool RunsHere(Process process)
{
    try { return process.MainModule?.FileName.StartsWith(folder, StringComparison.OrdinalIgnoreCase) == true; }
    catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception) { return false; }
    finally { process.Dispose(); }
}

async Task DownloadAsync(HttpClient client, UpdatePackage update)
{
    using var response = await client.GetAsync(update.Url, HttpCompletionOption.ResponseHeadersRead);
    response.EnsureSuccessStatusCode();
    long total = response.Content.Headers.ContentLength ?? update.Size, done = 0;
    using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
    await using (var source = await response.Content.ReadAsStreamAsync())
    await using (var target = File.Create(package))
    {
        byte[] buffer = new byte[1 << 16];
        int shown = -1;
        while (true)
        {
            using var stall = new CancellationTokenSource(TimeSpan.FromSeconds(45));
            int read = await source.ReadAsync(buffer, stall.Token);
            if (read == 0) break;
            await target.WriteAsync(buffer.AsMemory(0, read));
            hash.AppendData(buffer, 0, read);
            done += read;
            int percent = total > 0 ? (int)(done * 100 / total) : 0;
            if (percent == shown) continue;
            shown = percent;
            Console.Write($"\rDownloading {percent} % of {total / 1048576} MB ");
        }
    }
    if (!Convert.ToHexString(hash.GetHashAndReset()).Equals(update.Sha256, StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException("The downloaded file is damaged. Try again.");
}

static int Install(string archivePath, string folder)
{
    using var archive = ZipFile.OpenRead(archivePath);
    string root = Path.GetFullPath(folder);
    int count = 0;
    foreach (var entry in archive.Entries.Where(e => e.Name.Length > 0))
    {
        string target = Path.GetFullPath(Path.Combine(root, entry.FullName));
        if (!target.StartsWith(root, StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException($"The entry {entry.FullName} points outside of the program folder.");
        // This program cannot replace itself while it runs.
        if (target.Equals(Environment.ProcessPath, StringComparison.OrdinalIgnoreCase)) continue;
        Directory.CreateDirectory(Path.GetDirectoryName(target)!);
        for (int attempt = 0; ; attempt++)
        {
            try { entry.ExtractToFile(target, overwrite: true); break; }
            catch (IOException) when (attempt < 20) { Thread.Sleep(500); }
        }
        count++;
    }
    return count;
}
