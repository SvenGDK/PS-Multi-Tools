using LibProsperoPkg.Content;
using LibProsperoPkg.PFS;
using LibProsperoPkg.PKG;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>A file inside of the image of a package.</summary>
/// <param name="Path">Path with "/" from the root of the application, for example "sce_sys/about/right.sprx".</param>
public sealed record Ps5ImageFile(string Path, long Size);

/// <summary>
/// The game files of a package. Fake-signed packages can be opened without their passcode, all others for debug mode need the one of their creator.
/// </summary>
public sealed class Ps5Image : IDisposable
{
    private readonly ProsperoPackageReader package;

    private Ps5Image(ProsperoPackageReader package) => (this.package, Files) = (package, [.. package.Files.Select(f => new Ps5ImageFile(f.RelativePath, f.Size))]);

    /// <summary>All files, sorted by path.</summary>
    public IReadOnlyList<Ps5ImageFile> Files { get; }

    /// <summary>Folders without any content.</summary>
    public IReadOnlyList<string> EmptyFolders => package.EmptyFolders;

    public static Ps5Image Open(string path, string passcode, Operation operation)
    {
        if (passcode.Length != 32) throw new UserException(T("The passcode needs 32 characters."));
        string contentId;
        using (var details = Ps5Package.Open(path))
        {
            contentId = details.ContentId;
            // Only an encrypted image needs it, together with the passcode.
            if (!details.IsFakeSigned && details.ContentIdProblem is { } problem) throw new UserException(problem);
            if (details.Type == Ps5PackageType.Metadata) throw new UserException(T("This package contains only metadata, no game files."));
            if (details.Type == Ps5PackageType.Retail)
                throw new UserException(T("The game files of store packages are encrypted with a key that only a console has. They cannot be extracted."));
        }
        operation.Begin(T("Opening the image"));
        // Without a content ID the library looks for the one of the package and has its own message when it is missing.
        var key = contentId.Length == Ps5Package.ContentIdLength ? ProsperoExtractionKey.FromPasscode(contentId, passcode) : ProsperoExtractionKey.FromPasscode(passcode);
        return Read(() => new Ps5Image(ProsperoPackageReader.Open(path, key, operation.Log)));
    }

    /// <summary>Unpacks files into a folder. Returns the number of files.</summary>
    public int Extract(string targetFolder, IEnumerable<Ps5ImageFile> selection, Operation operation)
    {
        var wanted = selection.ToList();
        long total = Math.Max(1, wanted.Sum(f => f.Size));
        string current = "";
        var progress = new DirectProgress<long>(done => operation.Report(done, total, T($"Extracting {current}")));
        return Read(() => package.Extract(targetFolder, wanted.Select(f => f.Path), line => current = line.Trim(), progress, operation.Token)).Count;
    }

    /// <summary>Unpacks one file to a path of its own.</summary>
    public void ExtractFile(Ps5ImageFile item, string target, Operation operation)
    {
        using var output = new OutputFile(target, item.Size);
        Copy(item, output.Stream, operation);
        output.Commit();
    }

    /// <summary>The complete content of a file.</summary>
    public byte[] ReadFile(Ps5ImageFile item, Operation operation)
    {
        using var copy = new MemoryStream(checked((int)item.Size));
        Copy(item, copy, operation);
        return copy.ToArray();
    }

    /// <summary>Tells which programs of the package can start.</summary>
    internal ProsperoLaunchReadinessReport InspectPrograms() => Read(() => ProsperoLaunchReadiness.InspectPackage(package));

    public void Dispose() => package.Dispose();

    private void Copy(Ps5ImageFile item, Stream target, Operation operation) => Read(() =>
    {
        package.CopyTo(item.Path, target, new DirectProgress<long>(done => operation.Report(done, item.Size, T($"Extracting {item.Path}"))), operation.Token);
        return true;
    });

    private static T Read<T>(Func<T> action)
    {
        try { return action(); }
        catch (ProsperoExtractionException ex) { throw new UserException(FromLibrary(ex.Message), ex); }
    }
}
