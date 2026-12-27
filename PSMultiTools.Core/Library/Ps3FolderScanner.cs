using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Packages;
using PSMultiTools.Core.Ps3;

namespace PSMultiTools.Core.Library;

/// <summary>Finds backups for the PS3 in folders of this computer: game folders, packages and disc images of PS3, PSP, PS2 and PS1.</summary>
public static class Ps3FolderScanner
{
    private const int SmallestRawImage = 1 << 20;

    private enum Candidate
    {
        DiscFolder,
        InstalledFolder,
        PspFolder,
        Package,
        Image,

        /// <summary>A .bin, .img or .mdf file that may be something else.</summary>
        PossibleImage,
        Ps2Classic,
    }

    /// <summary>Searches a folder with all subfolders.</summary>
    /// <param name="folder">The folder.</param>
    /// <param name="sink">Receives the backups.</param>
    /// <param name="operation">Progress and cancellation.</param>
    /// <param name="threads">Number of backups that are read at the same time.</param>
    public static void Scan(string folder, ILibrarySink sink, Operation operation, int threads = 4)
    {
        operation.Begin(T($"Searching {folder}"));
        var found = new List<(Candidate Type, string Path)>();
        Search(folder, found, operation, 0);
        int done = 0;
        operation.Report(0, Math.Max(1, found.Count), T(found.Count, $"{found.Count} backup found", $"{found.Count} backups found"));
        Parallel.ForEach(found, new ParallelOptions { MaxDegreeOfParallelism = Math.Clamp(threads, 1, 64), CancellationToken = operation.Token }, candidate =>
        {
            try { if (Read(candidate.Type, candidate.Path) is { } item) sink.Add(item); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException or InvalidDataException)
            {
                sink.Skip(candidate.Path, UserException.Describe(ex));
            }
            int count = Interlocked.Increment(ref done);
            operation.Report(count, found.Count, T($"Reading {Path.GetFileName(candidate.Path)} ({count} of {found.Count})"));
        });
    }

    /// <summary>Games are not searched for more games inside, otherwise every update and extra folder of a disc would be listed.</summary>
    private static void Search(string folder, List<(Candidate, string)> found, Operation operation, int depth)
    {
        operation.ThrowIfCancelled();
        if (depth > 40) return;
        if (depth == 0 && Ps3GameFolder.Find(folder) is { } chosen) { found.Add((Candidate.DiscFolder, chosen)); return; }
        if (File.Exists(Path.Combine(folder, "PS3_GAME", "PARAM.SFO"))) { found.Add((Candidate.DiscFolder, folder)); return; }
        if (File.Exists(Path.Combine(folder, "PSP_GAME", "PARAM.SFO"))) { found.Add((Candidate.PspFolder, folder)); return; }
        if (File.Exists(Path.Combine(folder, "PARAM.SFO")))
        {
            // Save data and game data have a PARAM.SFO as well, but no USRDIR with a program.
            if (Directory.Exists(Path.Combine(folder, "USRDIR"))) found.Add((Candidate.InstalledFolder, folder));
            return;
        }

        var files = Directory.EnumerateFiles(folder, "*", FileNames.TopFiles).Order(StringComparer.OrdinalIgnoreCase).ToList();
        var tracks = files.Where(f => FileNames.HasExtension(f, ".cue")).SelectMany(TracksOf).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (string file in files)
        {
            if (file.EndsWith(".bin.enc", StringComparison.OrdinalIgnoreCase)) found.Add((Candidate.Ps2Classic, file));
            else if (FileNames.HasExtension(file, ".pkg")) found.Add((Candidate.Package, file));
            else if (FileNames.HasExtension(file, ".iso", ".cue", ".cso", ".zso") || file.EndsWith(".iso.0", StringComparison.OrdinalIgnoreCase)) found.Add((Candidate.Image, file));
            else if (FileNames.HasExtension(file, ".bin", ".img", ".mdf") && !tracks.Contains(file) && ByteSize.OfFile(file) >= SmallestRawImage)
                found.Add((Candidate.PossibleImage, file));
        }
        foreach (string subfolder in Directory.EnumerateDirectories(folder, "*", FileNames.TopFiles).Where(f => !FolderTree.LeadsBack(f)).Order(StringComparer.OrdinalIgnoreCase))
            Search(subfolder, found, operation, depth + 1);
    }

    private static IEnumerable<string> TracksOf(string cue)
    {
        try { return CueSheet.Load(cue).Files; }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { return []; }
    }

    private static Ps3LibraryItem? Read(Candidate type, string path) => type switch
    {
        Candidate.DiscFolder => ReadFolder(path, Path.Combine(path, "PS3_GAME"), Ps3BackupKind.Folder, ConsoleId.PS3, T("PS3 game folder")),
        Candidate.PspFolder => ReadFolder(path, Path.Combine(path, "PSP_GAME"), Ps3BackupKind.Folder, ConsoleId.PSP, T("PSP game folder")),
        Candidate.InstalledFolder => ReadFolder(path, path, Ps3BackupKind.Installed, ConsoleId.PS3, T("Installed PS3 game")),
        Candidate.Package => ReadPackage(path),
        Candidate.Ps2Classic => ReadPs2Classic(path),
        Candidate.PossibleImage => ReadImage(path, isCertain: false),
        _ => ReadImage(path, isCertain: true),
    };

    private static Ps3LibraryItem? ReadFolder(string path, string content, Ps3BackupKind kind, ConsoleId platform, string typeName)
    {
        var sfo = SfoFile.Load(Path.Combine(content, "PARAM.SFO"));
        // Game data belongs to another game and save data cannot be started.
        if (kind == Ps3BackupKind.Installed && sfo.Text("CATEGORY") is "GD" or "SD" or "MS") return null;
        var item = new Ps3LibraryItem
        {
            Path = path, Title = Path.GetFileName(path), Kind = kind, Platform = platform, Group = Ps3LibraryItem.GroupOf(kind, platform), Format = "Folder",
            Size = ByteSize.OfFolder(path),
        };
        item.Cover = ReadSmall(Path.Combine(content, "ICON0.PNG")) ?? ReadSmall(Path.Combine(content, "PKGDIR", "ICON0.PNG"));
        string background = Path.Combine(content, "PIC1.PNG"), sound = Path.Combine(content, "SND0.AT3");
        if (File.Exists(background)) item.LoadBackground = _ => Task.FromResult(ReadSmall(background));
        if (File.Exists(sound)) item.LoadSound = _ => Task.FromResult<string?>(sound);
        Ps3Details.Fill(item, sfo, typeName, betterTitle: kind == Ps3BackupKind.Folder && platform == ConsoleId.PS3 ? Ps3GameFolder.ReadTitle(path) : null);
        return item;
    }

    private static Ps3LibraryItem? ReadPackage(string path)
    {
        using var package = NpPackage.Open(path);
        if (package.Platform is NpPlatform.Vita or NpPlatform.Unknown) throw new UserException(T("This is not a package for PS3 or PSP."));
        var sfo = package.ReadSfo();
        var platform = package.Platform == NpPlatform.Psp ? ConsoleId.PSP : ConsoleId.PS3;
        var item = new Ps3LibraryItem
        {
            Path = path, Title = BackupNames.Parse(Path.GetFileName(path)).Title, Id = package.TitleId, Kind = Ps3BackupKind.Package, Platform = platform,
            Group = Ps3LibraryItem.GroupOf(Ps3BackupKind.Package, platform), Format = "PKG", Size = package.Size, Cover = package.ReadFile("ICON0.PNG", Ps3Details.MaxPicture),
        };
        if (package.Find("PIC1.PNG") is not null) item.LoadBackground = _ => Task.FromResult(FromPackage(path, "PIC1.PNG", Ps3Details.MaxPicture));
        if (package.Find("SND0.AT3") is not null) item.LoadSound = _ => Task.FromResult(Ps3Details.SaveSound(path, FromPackage(path, "SND0.AT3", Ps3Details.MaxSound)));
        if (!package.IsComplete) item.Note = T($"The package is incomplete: {ByteSize.Format(package.Size)} of {ByteSize.Format(package.ExpectedSize)}.");
        string typeName = platform == ConsoleId.PSP ? T("PSP package") : package.IsUpdate ? T("PS3 update package") : package.IsDebug ? T("PS3 debug package") : T("PS3 package");
        Ps3Details.Fill(item, sfo, typeName, package.ContentId);
        return item;
    }

    private static byte[]? FromPackage(string path, string name, int maxSize)
    {
        using var package = NpPackage.Open(path);
        return package.ReadFile(name, maxSize);
    }

    private static Ps3LibraryItem ReadPs2Classic(string path)
    {
        var (title, id) = BackupNames.Parse(Path.GetFileName(path));
        var item = new Ps3LibraryItem
        {
            Path = path, Title = title, Id = id, Kind = Ps3BackupKind.Image, Platform = ConsoleId.PS2, Group = Ps3LibraryItem.GroupOf(Ps3BackupKind.Image, ConsoleId.PS2),
            Format = "BIN.ENC", Size = ByteSize.OfFile(path), CoverUrls = Ps3Details.CoverUrls(ConsoleId.PS2, id),
        };
        Ps3Details.Fill(item, null, T("PS2 classic for the PS3"));
        return item;
    }

    /// <param name="path">The image.</param>
    /// <param name="isCertain">False for files that may have nothing to do with discs. They are left out without a message.</param>
    private static Ps3LibraryItem? ReadImage(string path, bool isCertain)
    {
        // Images with 2048-byte sectors. The names of PS3 discs need the Joliet part.
        if (FileNames.HasExtension(path, ".iso") || SplitFiles.IsPart(path))
        {
            using var iso = OpenIso(path);
            if (iso is { IsPs3: true }) return FromPs3Image(path, iso);
        }
        using var disc = isCertain ? DiscImage.Open(path) : DiscImage.TryOpen(path);
        if (disc is null) return null;
        long size = FileNames.HasExtension(path, ".cue") ? CueSheet.Load(path).Files.Sum(f => ByteSize.OfFile(f)) : SplitFiles.PartsOf(path).Sum(p => ByteSize.OfFile(p));
        string format = disc.Format == "ISO" && !FileNames.HasExtension(path, ".iso") && !SplitFiles.IsPart(path)
            ? Path.GetExtension(path).TrimStart('.').ToUpperInvariant() : disc.Format;
        var (title, id) = BackupNames.Parse(Path.GetFileName(path));

        if (disc.FolderExists("PSP_GAME"))
        {
            var item = Create(ConsoleId.PSP, id);
            item.Cover = disc.ReadFile("PSP_GAME/ICON0.PNG", Ps3Details.MaxPicture);
            if (disc.FileExists("PSP_GAME/PIC1.PNG")) item.LoadBackground = _ => Task.FromResult(FromDisc(path, "PSP_GAME/PIC1.PNG", Ps3Details.MaxPicture));
            if (disc.FileExists("PSP_GAME/SND0.AT3")) item.LoadSound = _ => Task.FromResult(Ps3Details.SaveSound(path, FromDisc(path, "PSP_GAME/SND0.AT3", Ps3Details.MaxSound)));
            Ps3Details.Fill(item, disc.ReadFile("PSP_GAME/PARAM.SFO", 1 << 20) is { } data ? SfoFile.TryParse(data) : null, T("PSP disc image"));
            return item;
        }
        if (disc.FileExists("SYSTEM.CNF") || disc.FileExists("PSX.EXE"))
        {
            var platform = DiscIds.IsPs2(disc) ? ConsoleId.PS2 : ConsoleId.PS1;
            string discId = DiscIds.Read(disc) ?? id;
            var item = Create(platform, discId);
            item.CoverUrls = Ps3Details.CoverUrls(platform, discId);
            Ps3Details.Fill(item, null, platform == ConsoleId.PS2 ? T("PS2 disc image") : T("PS1 disc image"));
            return item;
        }
        if (!isCertain) return null;

        var other = new Ps3LibraryItem { Path = path, Title = title, Id = id, Kind = Ps3BackupKind.Image, Group = Ps3LibraryItem.OtherDiscs, Format = format, Size = size };
        Ps3Details.Fill(other, null, disc.FolderExists("BDMV") ? T("Blu-ray movie") : disc.FolderExists("VIDEO_TS") ? T("DVD movie") : T("Disc image"));
        return other;

        Ps3LibraryItem Create(ConsoleId platform, string gameId) => new()
        {
            Path = path, Title = title, Id = gameId, Kind = Ps3BackupKind.Image, Platform = platform, Group = Ps3LibraryItem.GroupOf(Ps3BackupKind.Image, platform),
            Format = format, Size = size,
        };
    }

    private static Ps3Iso? OpenIso(string path)
    {
        try { return Ps3Iso.Open(path); }
        catch (UserException) { return null; }
    }

    private static Ps3LibraryItem FromPs3Image(string path, Ps3Iso iso)
    {
        var item = new Ps3LibraryItem
        {
            Path = path, Title = BackupNames.Parse(Path.GetFileName(path)).Title, Kind = Ps3BackupKind.Image,
            Group = Ps3LibraryItem.GroupOf(Ps3BackupKind.Image, ConsoleId.PS3), Format = iso.Parts.Count > 1 ? $"ISO x{iso.Parts.Count}" : "ISO",
            Size = iso.Data.Length, IsEncrypted = iso.IsEncrypted, Cover = iso.ReadIcon(),
        };
        if (iso.Find("PS3_GAME/PIC1.PNG") is not null) item.LoadBackground = _ => Task.FromResult(FromIso(path, "PS3_GAME/PIC1.PNG", Ps3Details.MaxPicture));
        if (iso.Find("PS3_GAME/SND0.AT3") is not null) item.LoadSound = _ => Task.FromResult(Ps3Details.SaveSound(path, FromIso(path, "PS3_GAME/SND0.AT3", Ps3Details.MaxSound)));
        if (!iso.IsComplete) item.Note = T($"The image is incomplete: {ByteSize.Format(iso.Data.Length)} of {ByteSize.Format(iso.ExpectedSize)}.");
        Ps3Details.Fill(item, iso.ReadSfo(), T("PS3 disc image"), betterTitle: iso.ReadTitle());
        return item;
    }

    private static byte[]? FromIso(string path, string name, int maxSize)
    {
        using var iso = Ps3Iso.Open(path);
        return iso.ReadFile(name, maxSize);
    }

    private static byte[]? FromDisc(string path, string name, int maxSize)
    {
        using var disc = DiscImage.Open(path);
        return disc.ReadFile(name, maxSize);
    }

    private static byte[]? ReadSmall(string path) => new FileInfo(path) is { Exists: true, Size: > 0 and < Ps3Details.MaxPicture } ? File.ReadAllBytes(path) : null;
}
