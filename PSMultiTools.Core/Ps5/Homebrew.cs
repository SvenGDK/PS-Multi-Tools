using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps5;

/// <summary>A homebrew folder that websrv shows in its menu.</summary>
public sealed record HomebrewItem(string Path, bool HasScript)
{
    public string FolderName => RemotePath.NameOf(Path);

    public string ScriptPath => Path + "/" + Homebrew.ScriptName;

    public string IconPath => Path + "/sce_sys/icon0.png";
}

/// <summary>Homebrew for the payload websrv: folders with a homebrew.js or an eboot.elf in "homebrew" on the internal drive, USB and M.2 drives.</summary>
public static class Homebrew
{
    public const string ScriptName = "homebrew.js";
    public const string ProgramName = "eboot.elf";
    public const string MainFolder = "/data/homebrew";
    private static readonly string[] PictureExtensions = [".jpg", ".jpeg", ".png"];

    /// <summary>The beginnings of paths outside of the folder of a homebrew.</summary>
    private static readonly string[] OwnPlaces = ["/mnt/", "/user/", "/system", "/data/homebrew/"];

    /// <summary>All installed homebrew, the internal drive first.</summary>
    public static async Task<IReadOnlyList<HomebrewItem>> ListAsync(ConsoleFtp ftp, CancellationToken token)
    {
        var roots = new List<string>();
        if (await ftp.ExistsAsync(MainFolder, token).ConfigureAwait(false)) roots.Add(MainFolder);
        if (await ftp.ExistsAsync("/mnt", token).ConfigureAwait(false))
            foreach (var drive in (await ftp.ListAsync("/mnt", token).ConfigureAwait(false)).Where(d => d.IsFolder && (IsDrive(d.Name, "usb") || IsDrive(d.Name, "ext"))))
                if (await ftp.ExistsAsync($"{drive.Path}/homebrew", token).ConfigureAwait(false)) roots.Add($"{drive.Path}/homebrew");

        var found = new List<HomebrewItem>();
        foreach (string root in roots)
            foreach (var folder in (await ftp.ListAsync(root, token).ConfigureAwait(false)).Where(e => e.IsFolder))
            {
                var files = await ftp.ListAsync(folder.Path, token).ConfigureAwait(false);
                bool hasScript = files.Any(f => f.Name == ScriptName);
                if (hasScript || files.Any(f => f.Name == ProgramName)) found.Add(new HomebrewItem(folder.Path, hasScript));
            }
        return found;
    }

    /// <summary>Checks a folder on the computer before it is copied to the console. Returns an error text or null.</summary>
    public static string? CheckFolder(string folder)
        => File.Exists(Path.Combine(folder, ScriptName)) || File.Exists(Path.Combine(folder, ProgramName)) ? null
            : T($"{Path.GetFileName(Path.TrimEndingDirectorySeparator(folder))} is not homebrew for websrv: it has no {ScriptName} and no {ProgramName}.");

    /// <summary>Copies a homebrew folder to the console. Files that exist already are replaced, other files stay.</summary>
    public static async Task<HomebrewItem> InstallAsync(ConsoleFtp ftp, string folder, Operation operation)
    {
        if (CheckFolder(folder) is { } problem) throw new UserException(problem);
        string target = RemotePath.Combine(MainFolder, Path.GetFileName(Path.TrimEndingDirectorySeparator(folder)));
        await ftp.UploadFolderAsync(folder, target, operation).ConfigureAwait(false);
        return new HomebrewItem(target, File.Exists(Path.Combine(folder, ScriptName)));
    }

    /// <summary>Folder of the ROM or media files. Normally the value of the script is a path below the folder of the homebrew.</summary>
    /// <param name="isComplete">Nothing stands in front of the value in the script. In that case it can also be a place of its own on the console, for example "/mnt/usb0/roms".</param>
    public static string ContentFolder(HomebrewItem item, string value, bool isComplete) => IsOwnPlace(value, isComplete) ? RemotePath.Clean(value) : RemotePath.Combine(item.Path, value);

    /// <summary>True for a path of a script that leads out of the folder of the homebrew, see <see cref="ContentFolder"/>.</summary>
    public static bool IsOwnPlace(string value, bool isComplete) => isComplete && OwnPlaces.Any(p => value.StartsWith(p, StringComparison.Ordinal));

    /// <summary>All files of a content folder with its sub-folders. Pictures that belong to a ROM are left out when <paramref name="withoutPictures"/> is set.</summary>
    public static async Task<IReadOnlyList<FtpEntry>> ListContentAsync(ConsoleFtp ftp, string folder, bool withoutPictures, Operation operation)
    {
        if (!await ftp.ExistsAsync(folder, operation.Token).ConfigureAwait(false)) return [];
        var files = (await ftp.ListTreeAsync(folder, operation).ConfigureAwait(false)).Where(e => !e.IsFolder);
        return [.. (withoutPictures ? files.Where(f => !IsPicture(f.Name)) : files).OrderBy(f => f.Path, StringComparer.OrdinalIgnoreCase)];
    }

    public static bool IsPicture(string name) => FileNames.HasExtension(name, PictureExtensions);

    /// <summary>The picture of a ROM has the same name with another extension.</summary>
    public static string PicturePath(string rom, string extension)
    {
        string name = RemotePath.NameOf(rom);
        int dot = name.LastIndexOf('.');
        return RemotePath.Combine(RemotePath.FolderOf(rom), (dot > 0 ? name[..dot] : name) + extension);
    }

    /// <summary>The picture of a ROM, or null when there is none.</summary>
    public static async Task<byte[]?> ReadPictureAsync(ConsoleFtp ftp, string rom, string extension, CancellationToken token)
        => await ftp.ReadAsync(PicturePath(rom, extension), token).ConfigureAwait(false) ?? await ftp.ReadAsync(PicturePath(rom, extension == ".png" ? ".jpg" : ".png"), token).ConfigureAwait(false);

    /// <summary>Deletes a ROM and its pictures.</summary>
    public static async Task DeleteRomAsync(ConsoleFtp ftp, string rom, CancellationToken token)
    {
        await ftp.DeleteFileAsync(rom, token).ConfigureAwait(false);
        foreach (string picture in PictureExtensions.Select(e => PicturePath(rom, e)))
            if (await ftp.ExistsAsync(picture, token).ConfigureAwait(false)) await ftp.DeleteFileAsync(picture, token).ConfigureAwait(false);
    }

    private static bool IsDrive(string name, string kind) => name.Length == kind.Length + 1 && name.StartsWith(kind, StringComparison.Ordinal) && char.IsAsciiDigit(name[^1]);
}
