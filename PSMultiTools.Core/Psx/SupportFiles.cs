using System.Text;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx.Drives;

namespace PSMultiTools.Core.Psx;

/// <summary>A program on the drive that installed games need.</summary>
/// <param name="Folder">Folder inside of the partition, "/" or for example "/POPS".</param>
/// <param name="Size">Null when the file is not on the drive.</param>
public sealed record SupportFile(string Name, string Partition, string Folder, string Purpose, long? Size)
{
    public bool Exists => Size is not null;

    /// <summary>Games also start without it.</summary>
    public bool IsOptional { get; init; }

    public string Location => $"{Partition}{(Folder == "/" ? "" : Folder)}";
}

/// <summary>
/// Checks the files that are not part of a project: POPSTARTER needs the emulator POPS, and the launcher of PS2 games starts Open PS2 Loader.
/// </summary>
public static class SupportFiles
{
    private const string Common = "__common";
    private const string DefaultLoader = "+OPL";

    /// <summary>Looks for all files on the drive.</summary>
    public static async Task<IReadOnlyList<SupportFile>> ReadAsync(IDriveHost host, Ps2Drive drive, ApaTable table, Operation operation)
    {
        operation.Begin(T("Looking for the files"));
        var common = table.Find(Common) is null ? [] : await ReadFoldersAsync(new PfsFiles(host, drive, Common), ["POPS", "OPL"], operation).ConfigureAwait(false);
        string loader = DefaultLoader;
        if (common.GetValueOrDefault("OPL")?.FirstOrDefault(f => f.Name == "conf_hdd.cfg") is { } config)
        {
            using var work = new WorkFolder();
            string file = await new PfsFiles(host, drive, Common).DownloadAsync("/OPL", [config], work.Path, operation).ConfigureAwait(false);
            loader = ParseLoaderPartition(File.ReadAllText(file, Encoding.UTF8));
        }
        // The launcher looks into a folder when the partition has no name with +.
        string folder = loader.StartsWith('+') ? "/" : "/OPL";
        IReadOnlyList<PfsEntry> loaderFiles = table.Find(loader) is null ? []
            : folder == "/" ? await new PfsFiles(host, drive, loader).ListAsync("/", operation).ConfigureAwait(false)
            : (await ReadFoldersAsync(new PfsFiles(host, drive, loader), ["OPL"], operation).ConfigureAwait(false)).GetValueOrDefault("OPL") ?? [];
        var pops = common.GetValueOrDefault("POPS") ?? [];
        return
        [
            new SupportFile("OPNPS2LD.ELF", loader, folder, T("Open PS2 Loader. PS2 games do not start without it."), SizeOf(loaderFiles, "OPNPS2LD.ELF")),
            new SupportFile("POPS.ELF", Common, "/POPS", T("The PS1 emulator. PS1 games do not start without it."), SizeOf(pops, "POPS.ELF")),
            new SupportFile("IOPRP252.IMG", Common, "/POPS", T("Belongs to POPS.ELF."), SizeOf(pops, "IOPRP252.IMG")),
            new SupportFile("POPSTARTER.ELF", Common, "/POPS", T("Lets Open PS2 Loader start PS1 games. The menu of the console does not need it."), SizeOf(pops, "POPSTARTER.ELF")) { IsOptional = true },
        ];
    }

    /// <summary>Copies a file from the computer to its place, whatever its name is. Creates the partition of Open PS2 Loader when it is missing.</summary>
    public static async Task CopyAsync(IDriveHost host, Ps2Drive drive, ApaTable table, SupportFile file, string source, Operation operation)
    {
        long size = table.Find(file.Partition)?.Size ?? ApaTable.Chunk;
        if (table.Find(file.Partition) is null)
        {
            if (file.Partition == Common) throw new UserException(T($"The drive has no partition {Common}. The console creates it when it formats the drive."));
            if (table.FreeSize < ApaTable.Chunk) throw new UserException(T($"There is no free space for the partition {file.Partition}."));
            await new PsxInstaller(host, drive).CreatePartitionAsync(file.Partition, (int)(ApaTable.Chunk >> 20), operation).ConfigureAwait(false);
        }
        var files = new PfsFiles(host, drive, file.Partition, size);
        if (file.Folder != "/" && !(await files.ListAsync("/", operation).ConfigureAwait(false)).Any(e => e.IsFolder && e.Name == file.Folder[1..])) await files.CreateFolderAsync("/", file.Folder[1..], operation).ConfigureAwait(false);
        using var work = new WorkFolder();
        File.Copy(source, work[file.Name]);
        await files.UploadAsync([work[file.Name]], file.Folder, operation).ConfigureAwait(false);
    }

    /// <summary>The first line of conf_hdd.cfg is "hdd_partition=+OPL". The launcher takes the text behind the first equals sign.</summary>
    internal static string ParseLoaderPartition(string config)
    {
        string line = config.Split('\r', '\n')[0];
        string name = line.IndexOf('=') is >= 0 and var cut ? line[(cut + 1)..].Trim() : "";
        return name.Length > 0 ? name : DefaultLoader;
    }

    private static async Task<Dictionary<string, IReadOnlyList<PfsEntry>>> ReadFoldersAsync(PfsFiles files, string[] names, Operation operation)
    {
        var found = (await files.ListAsync("/", operation).ConfigureAwait(false)).Where(e => e.IsFolder && names.Contains(e.Name)).Select(e => "/" + e.Name).ToList();
        if (found.Count == 0) return [];
        return (await files.ListManyAsync(found, operation).ConfigureAwait(false)).ToDictionary(f => f.Key[1..], f => f.Value);
    }

    private static long? SizeOf(IReadOnlyList<PfsEntry> files, string name) => files.FirstOrDefault(f => !f.IsFolder && f.Name == name)?.Size;
}
