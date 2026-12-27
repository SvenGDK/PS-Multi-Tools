using System.Globalization;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>What is taken out of a PS5 package.</summary>
/// <param name="Passcode">The 32 characters of the creator. Needed for the game files and for licenses and network files.</param>
/// <param name="WithGameFiles">The files of the app. Only possible for packages for debug mode.</param>
/// <param name="WithInstallationData">Tables for the installer (sce_suppl), as the publishing tools extract them.</param>
public sealed record Ps5ExtractOptions(string Passcode, bool WithGameFiles, bool WithInstallationData);

/// <param name="Files">Number of written files.</param>
/// <param name="Encrypted">Names of entries that cannot be read with the passcode. They are saved as they are stored.</param>
public sealed record Ps5ExtractResult(int Files, IReadOnlyList<string> Encrypted);

/// <summary>Extracts PS5 packages into the folder layout of an app: game files, sce_sys with param.json and pictures, sce_suppl.</summary>
public static class Ps5Extractor
{
    /// <summary>Entries that only a console can read are saved here.</summary>
    internal const string EncryptedFolder = "encrypted";

    public static Ps5ExtractResult Extract(string path, string folder, Ps5ExtractOptions options, Operation operation)
    {
        int count = 0;
        using var package = Ps5Package.Open(path);
        operation.Log(ListOf([package.Title, package.ContentId]));

        // The passcode is checked first, so nothing is written with a wrong one.
        using var image = options.WithGameFiles ? Ps5Image.Open(path, options.Passcode, operation) : null;
        if (image is not null)
        {
            DiskSpace.Require(folder, image.Files.Sum(f => f.Size));
            operation.Log(ListOf([Counts.Files(image.Files.Count), ByteSize.Format(image.Files.Sum(f => f.Size))]));
            foreach (string empty in image.EmptyFolders) Folders.Create(FileNames.CombineInside(folder, empty));
        }
        var encrypted = new List<string>();
        count += SaveMetadata(package, folder, options.Passcode, encrypted, image is null ? operation : operation.Part(0, 0.02));
        if (options.WithInstallationData) count += package.ExtractSupplement(Path.Combine(folder, "sce_suppl"), operation);
        // The game files are the last ones, because some of them cannot be read in packages of old versions of LibProsperoPkg.
        if (image is not null) count += image.Extract(folder, image.Files, operation.Part(0.02, 1));
        return new Ps5ExtractResult(count, encrypted);
    }

    /// <summary>Saves param.json, pictures, trophies and all other entries of the metadata container below sce_sys.</summary>
    private static int SaveMetadata(Ps5Package package, string folder, string passcode, List<string> encrypted, Operation operation)
    {
        int count = 0;
        // Entries whose name starts with a dot are tables of the package format.
        var entries = package.Entries.Where(e => !e.Name.StartsWith('.')).ToList();
        long done = 0, total = Math.Max(1, entries.Sum(e => e.Size));
        foreach (var entry in entries)
        {
            operation.Report(done, total, T($"Extracting {entry.Name}"));
            byte[]? decrypted = entry.IsEncrypted ? package.Decrypt(entry, passcode) : null;
            bool isLocked = entry.IsEncrypted && decrypted is null;
            string target = isLocked
                ? Path.Combine(folder, EncryptedFolder, string.Create(CultureInfo.InvariantCulture, $"{Path.GetFileName(package.MetadataPath)}_{entry.Id:X}"))
                : FileNames.CombineInside(Path.Combine(folder, "sce_sys"), entry.Name);
            if (isLocked)
            {
                encrypted.Add(entry.Name);
                operation.Log(T($"{entry.Name} is encrypted for the console. It is saved as it is: {EncryptedFolder}/{Path.GetFileName(target)}"));
            }
            using var output = new OutputFile(target, entry.Size);
            if (decrypted is null) package.Copy(entry, output.Stream, Operation.None);
            else output.Stream.Write(decrypted);
            output.Commit();
            done += entry.Size;
            count++;
        }
        return count;
    }
}
