using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Psx.Drives;
using PSMultiTools.Core.Psx.Projects;

namespace PSMultiTools.Core.Psx;

/// <summary>A file of a project and its place in the partition.</summary>
/// <param name="Folder">"/", "/res" or "/res/image". The folders on the computer are the same below the project folder.</param>
public sealed record ProjectFile(string Folder, string Name, string Source, long Size)
{
    public string Path => PfsFiles.Join(Folder, Name);
}

/// <summary>What an installation will do. The question before the start shows it.</summary>
public sealed record InstallPlan
{
    public required PsxProject Project { get; init; }

    /// <summary>Partition for the menu of the PSX.</summary>
    public required string Partition { get; init; }

    public required int SizeInMb { get; init; }

    /// <summary>Hidden partition with the game data. Only for PS2 games.</summary>
    public string? GamePartition { get; init; }

    public GameImage? Image { get; init; }

    public required IReadOnlyList<ProjectFile> Files { get; init; }

    /// <summary>Space on the drive in bytes, with the game data.</summary>
    public long NeededSpace { get; init; }
}

/// <summary>Installs prepared projects on the drive, updates and removes them.</summary>
public sealed class PsxInstaller(IDriveHost host, Ps2Drive drive)
{
    private const long Chunk = ApaTable.Chunk;
    private const int ChunkInMb = (int)(Chunk >> 20);

    private static readonly string[] ResourceFiles = ["info.sys", "jkt_001.png", "jkt_002.png", "jkt_cp.png", "man.xml", "notice.jpg"];
    private static readonly string[] ImageFiles = ["0.png", "1.png", "2.png"];
    private static readonly string[] OptionalFiles = ["title.cfg", "VMCDIR.TXT"];
    private static readonly string[] HeaderFiles = ["system.cnf", "icon.sys", "list.ico", "del.ico", "boot.kelf", "boot.elf", "boot.kirx"];

    /// <summary>Partitions the last installation has created. After an error they are incomplete.</summary>
    public IReadOnlyList<string> Created { get; private set; } = [];

    // --- Plan ---

    /// <summary>Name for the menu: the saved one, or one that fits the project.</summary>
    public static string SuggestPartition(PsxProject project, string title, ApaTable? table) => project switch
    {
        { Kind: PsxProjectKind.Ps2Game } => PartitionNames.ForGame(PsxProject.ToStartFile(project.Id), title, hidden: false),
        { Partition.Length: > 0 } => project.Partition,
        { Kind: PsxProjectKind.Homebrew } => PartitionNames.ForProgram(title.Length > 0 ? title : project.Name, table is null ? null : name => table.Find(name) is not null),
        { TitleId.Length: > 0 } => PartitionNames.ForGame(project.TitleId, title, hidden: false),
        _ => PartitionNames.VisiblePrefix + PartitionNames.Simplify(title.Length > 0 ? title : project.Name, 24),
    };

    /// <summary>The partition of a project on the drive, or null when it is not installed. See <see cref="IsComplete"/>.</summary>
    public static ApaPartition? FindInstalled(PsxProject project, string title, ApaTable table)
    {
        if (project.Partition.Length > 0 && table.Find(project.Partition) is { } saved) return saved;
        // Projects of earlier versions do not know their partition. The header has the title and the id.
        if (project.Kind == PsxProjectKind.Ps2Game)
        {
            // Only the hidden partition with the game data is there when the installation ended before the menu was written.
            string game = PartitionNames.ForGame(PsxProject.ToStartFile(project.Id), title, hidden: false);
            if ((table.Find(game) ?? table.Find(PartitionNames.Hidden(game))) is { } part) return part;
        }
        if (table.Partitions.FirstOrDefault(p => p.IsVisible && p.IsPfs && title.Length > 0 && p.HeaderTitle == title && p.HeaderId == IconSubtitle(project)) is { } same) return same;
        // An interrupted installation has the suggested name, but no title in its header yet.
        return table.Find(SuggestPartition(project, title, null)) is { IsPfs: true } begun && !IsComplete(begun) ? begun : null;
    }

    /// <summary>False when only a part of a project is on the drive. The title in the header of the visible partition is written at the very end.</summary>
    public static bool IsComplete(ApaPartition partition) => partition.IsVisible && partition.HeaderTitle.Length > 0;

    /// <summary>Checks the project and calculates names and sizes. Nothing is written.</summary>
    public static InstallPlan Plan(PsxProject project, string partition, ApaTable table)
    {
        if (!ProjectPreparer.IsPrepared(project)) throw new UserException(T("The project is not prepared yet."));
        if (PartitionNames.CheckVisible(partition) is { } problem) throw new UserException(problem);
        var files = CollectFiles(project);
        if (table.Find(partition) is not null) throw new UserException(T($"There is already a partition with the name {partition} on the drive."));
        int size = PartitionSize(files.Select(f => f.Size));
        long needed = size * (Chunk / ChunkInMb);
        string? game = null;
        GameImage? image = null;
        if (project.Kind == PsxProjectKind.Ps2Game)
        {
            if (!File.Exists(project.Source)) throw new UserException(T($"The disc image {project.Source} does not exist."));
            if (PsxProject.ToStartFile(project.Id).Length == 0) throw new UserException(T("The project has no valid game ID. Enter it in the form SLUS_123.45."));
            image = GameImage.Open(project.Source);
            if (image.Problem is { } reason) throw new UserException(T($"{Path.GetFileName(project.Source)} cannot be installed. {reason}"));
            game = PartitionNames.Hidden(partition);
            if (table.Find(game) is not null) throw new UserException(T($"The game is already on the drive: {game}."));
            needed += GamePartitionSize(image.DataSize);
        }
        if (table.FreeSize < needed) throw new UserException(T($"There is not enough free space on the drive. Needed: {ByteSize.Format(needed)}, free: {ByteSize.Format(table.FreeSize)}."));
        return new InstallPlan { Project = project, Partition = partition, SizeInMb = size, GamePartition = game, Image = image, Files = files, NeededSpace = needed };
    }

    /// <summary>Everything the project folder has for the console. Copies of discs that are no longer part of the project stay out.</summary>
    public static IReadOnlyList<ProjectFile> CollectFiles(PsxProject project)
    {
        var files = new List<ProjectFile>();
        void Add(string folder, string name, bool required = false)
        {
            var file = new FileInfo(project.PathOf([.. folder.Split('/', StringSplitOptions.RemoveEmptyEntries), name]));
            if (file.Exists) files.Add(new ProjectFile(folder, name, file.FullName, file.Size));
            else if (required) throw new UserException(T($"{file.FullName} is missing. Save and prepare the project again."));
        }
        Add("/", PsxProject.ProgramFile, required: true);
        // Not created by this program, but taken over when the user puts them into the project folder.
        foreach (string name in OptionalFiles) Add("/", name);
        if (project.Kind == PsxProjectKind.Ps1Game)
        {
            Add("/", "DISCS.TXT");
            for (int i = 0; i < project.Discs.Count; i++) Add("/", PsxProject.DiscName(i), required: true);
        }
        foreach (string name in ResourceFiles) Add("/res", name);
        foreach (string name in ImageFiles) Add("/res/image", name);
        return files;
    }

    /// <summary>Size of a partition in MB for these files, a multiple of 128.</summary>
    public static int PartitionSize(IEnumerable<long> files)
    {
        long needed = PfsFiles.Reserve + files.Sum(PfsFiles.SpaceOf);
        return (int)((needed + Chunk - 1) / Chunk) * ChunkInMb;
    }

    /// <summary>
    /// hdl_dump needs 4 MB for the first part and 1 MB for every other one. The number of parts depends on the gaps on the drive, so this is the upper limit.
    /// </summary>
    internal static long GamePartitionSize(long imageSize)
    {
        long chunks = (imageSize + Chunk - 1) / Chunk;
        return (imageSize + (4L << 20) + (Math.Max(0, chunks - 1) << 20) + Chunk - 1) / Chunk * Chunk;
    }

    // --- Installation ---

    /// <summary>Installs a project. After an error <see cref="Created"/> has the partitions that are incomplete.</summary>
    public async Task InstallAsync(InstallPlan plan, Operation operation)
    {
        var project = plan.Project;
        Created = [];
        var before = await ReadCheckedTableAsync(operation.Part(0, 0.01)).ConfigureAwait(false);
        // The drive may have changed since the plan was made.
        Plan(project, plan.Partition, before);
        try
        {
            double gameShare = plan.Image is null ? 0.01 : 0.9;
            if (plan.Image is { } image) await WriteGameAsync(plan, image, operation.Part(0.01, gameShare)).ConfigureAwait(false);
            await CreatePartitionAsync(plan.Partition, plan.SizeInMb, operation).ConfigureAwait(false);
            await CopyFilesAsync(project, plan.Partition, plan.Files, [], isNew: true, operation.Part(gameShare, 1)).ConfigureAwait(false);
            operation.ThrowIfCancelled();
            // The header comes last. Without its title the console and FindInstalled see that the installation is not complete.
            await WriteHeaderAsync(project, plan.Partition, operation).ConfigureAwait(false);
            project.Partition = plan.Partition;
            project.Save();
        }
        catch
        {
            Created = await FindCreatedAsync(before, plan).ConfigureAwait(false);
            throw;
        }
    }

    /// <summary>
    /// Writes changed texts, pictures and programs of an installed project again. Discs of PS1 games are only copied when their size differs.
    /// </summary>
    public async Task UpdateAsync(PsxProject project, string partition, bool withDiscs, Operation operation)
    {
        if (!ProjectPreparer.IsPrepared(project)) throw new UserException(T("The project is not prepared yet."));
        var files = CollectFiles(project);
        var table = await ReadCheckedTableAsync(operation.Part(0, 0.02)).ConfigureAwait(false);
        var target = table.Find(partition) ?? throw new UserException(T($"The partition {partition} is not on the drive."));
        if (!target.IsPfs || !target.IsVisible) throw new UserException(T($"{partition} is not a partition of a project."));
        if (PartitionSize(files.Select(f => f.Size)) * (Chunk / ChunkInMb) > target.Size) throw new UserException(T($"The project has become larger than its partition ({ByteSize.Format(target.Size)}). Remove it from the drive and install it again."));

        operation.Begin(T("Reading the files on the drive"));
        var existing = await ReadFilesAsync(partition, operation).ConfigureAwait(false);
        var changed = files.Where(f => withDiscs || !IsDisc(f.Name) || existing.GetValueOrDefault(f.Path) != f.Size).ToList();
        // Pictures and discs that are no longer part of the project.
        var known = ResourceFiles.Select(n => "/res/" + n).Concat(ImageFiles.Select(n => "/res/image/" + n)).Concat(Enumerable.Range(0, PsxProject.MaxDiscs).Select(i => "/" + PsxProject.DiscName(i)));
        var obsolete = known.Where(p => existing.ContainsKey(p) && files.All(f => f.Path != p)).ToList();
        await WriteHeaderAsync(project, partition, operation).ConfigureAwait(false);
        await CopyFilesAsync(project, partition, changed, obsolete, isNew: false, operation.Part(0.05, 0.95)).ConfigureAwait(false);

        if (project.Kind == PsxProjectKind.Ps2Game && table.Find(PartitionNames.Hidden(partition)) is { Game: { } game } hidden)
        {
            string title = TitleOf(project);
            if (game.Flags != project.Flags || game.DmaText != project.Dma) await ChangeGameAsync(hidden.Name, project.Flags, project.Dma, operation).ConfigureAwait(false);
            if (title.Length > 0 && game.Title != LimitTitle(title)) partition = await ChangeTitleAsync(table, hidden, title, changeMenu: false, operation).ConfigureAwait(false);
        }
        project.Partition = partition;
        project.Save();
    }

    /// <summary>Deletes partitions one after the other. Partitions of the console are refused.</summary>
    public async Task RemoveAsync(IReadOnlyList<string> partitions, Operation operation)
    {
        var table = await host.ReadTableAsync(drive, operation).ConfigureAwait(false);
        var names = partitions.Where(p => table.Find(p) is not null).ToList();
        if (names.Count == 0) return;
        await host.PfsShellAsync(drive, [.. names.Select(ShellStep.RemovePartition)], Path.GetTempPath(), operation).ConfigureAwait(false);
        table = await host.ReadTableAsync(drive, operation).ConfigureAwait(false);
        if (names.Where(n => table.Find(n) is not null).ToList() is { Count: > 0 } left) throw new UserException(T($"Not deleted: {ListOf(left)}."));
        foreach (string name in names) operation.Log(T($"{name} was deleted."));
    }

    /// <summary>Partitions that belong to an installed project: the visible one and the hidden game.</summary>
    public static IReadOnlyList<string> PartitionsOf(ApaTable table, string partition)
    {
        List<string> names = [partition];
        if (partition.StartsWith(PartitionNames.VisiblePrefix, StringComparison.Ordinal) && table.Find(PartitionNames.Hidden(partition)) is { Game: not null } game) names.Add(game.Name);
        return names;
    }

    // --- Changes of games and partitions ---

    /// <summary>Creates an empty PFS partition and checks its size.</summary>
    public async Task CreatePartitionAsync(string name, int sizeInMb, Operation operation)
    {
        await host.PfsShellAsync(drive, [ShellStep.MakePartition(name, sizeInMb)], Path.GetTempPath(), operation).ConfigureAwait(false);
        var table = await host.ReadTableAsync(drive, operation).ConfigureAwait(false);
        var created = table.Find(name) ?? throw new UserException(T($"pfsshell did not create the partition {name}."));
        // pfsshell gives no message when it finds only a part of the space.
        if (created.Size < sizeInMb * (Chunk / ChunkInMb)) throw new UserException(T($"Only {ByteSize.Format(created.Size)} of {ByteSize.Format(sizeInMb * (Chunk / ChunkInMb))} could be created for {name}. The free space of the drive is split into too many parts."));
    }

    public Task ChangeGameAsync(string partition, int flags, string dma, Operation operation) => RunHdlAsync(HdlCommand.Modify, [partition, HdlOptions.FlagsArgument(flags), dma], operation);

    /// <summary>
    /// Changes the title of a game. Its partition name contains the title, and the launcher in the visible partition finds the game
    /// by this name, so both are renamed together.
    /// </summary>
    /// <param name="changeMenu">Also changes the texts in the visible partition.</param>
    /// <returns>New name of the visible partition.</returns>
    public async Task<string> ChangeTitleAsync(ApaTable table, ApaPartition game, string title, bool changeMenu, Operation operation)
    {
        if (game.Game is not { } old) throw new UserException(T($"{game.Name} contains no game."));
        title = LimitTitle(title);
        string hidden = PartitionNames.ForGame(old.Startup, title, hidden: true), visible = PartitionNames.Visible(hidden);
        // A game that is not hidden has no second partition.
        string target = game.IsHidden ? hidden : visible;
        var pair = game.IsHidden ? table.Find(PartitionNames.Visible(game.Name)) : null;
        foreach (string name in pair is null ? (string[])[target] : [target, visible])
            if (table.Find(name) is { } other && other.Start != game.Start && other.Start != pair?.Start) throw new UserException(T($"There is already a partition with the name {name}. Choose another title."));

        if (!target.Equals(game.Name, StringComparison.Ordinal)) await host.RenameAsync(drive, game.Name, target, operation).ConfigureAwait(false);
        if (pair is not null && !visible.Equals(pair.Name, StringComparison.Ordinal)) await host.RenameAsync(drive, pair.Name, visible, operation).ConfigureAwait(false);
        await host.SetGameTitleAsync(drive, target, title, operation).ConfigureAwait(false);
        if (changeMenu && pair is { IsPfs: true }) await ChangeMenuTitleAsync(pair with { Name = visible }, title, operation).ConfigureAwait(false);
        return visible;
    }

    /// <summary>Hides a partition from the menu of the PSX or shows it again. Only the start of the name changes.</summary>
    public Task SetVisibleAsync(ApaPartition partition, bool visible, Operation operation)
        => host.RenameAsync(drive, partition.Name, visible ? PartitionNames.Visible(partition.Name) : PartitionNames.Hidden(partition.Name), operation);

    // --- Steps ---

    /// <summary>
    /// Reads the partition table twice, directly and with hdl_dump. Both have to see the same partitions, which proves that hdl_dump works on the same drive.
    /// </summary>
    private async Task<ApaTable> ReadCheckedTableAsync(Operation operation)
    {
        var table = await host.ReadTableAsync(drive, operation).ConfigureAwait(false);
        using var work = new WorkFolder();
        var rows = HdlDump.ParseToc((await host.HdlDumpAsync(drive, HdlCommand.Toc, [], work.Path, null, operation).ConfigureAwait(false)).Output);
        if (rows.Count != table.Partitions.Count || !rows.Zip(table.Partitions).All(p => IsSame(p.First, p.Second)))
            throw new UserException(T("hdl_dump sees different partitions than this program. Nothing was written. Disconnect the drive and choose it again."));
        return table;
    }

    /// <summary>hdl_dump prints names without checking their end, and letters outside of ASCII in a way that depends on the system.</summary>
    private static bool IsSame(TocRow row, ApaPartition partition) => row.Type == partition.Type && (long)row.SizeInMb << 20 == partition.Size
        && (row.Name.StartsWith(partition.Name, StringComparison.Ordinal) || !Ascii.IsValid(partition.Name));

    private async Task WriteGameAsync(InstallPlan plan, GameImage image, Operation operation)
    {
        var project = plan.Project;
        string title = LimitTitle(TitleOf(project)), startup = PsxProject.ToStartFile(project.Id), simple = PartitionNames.ToAscii(title);
        using var work = new WorkFolder();
        string source = ToolPaths.WithoutDriveLetter(Path.GetFullPath(image.DataFile));
        string? link = null;
        if (!ToolPaths.IsReadable(source)) (link, source) = (source, "image" + Path.GetExtension(source));
        if (image.SectorSize != DiscImage.SectorSize)
        {
            // hdl_dump reads raw sectors only through a CUE sheet with one track.
            File.WriteAllText(work["game.cue"], $"FILE \"{source}\" BINARY\r\n  TRACK 01 MODE{image.TrackMode}/2352\r\n    INDEX 01 00:00:00\r\n", ToolEncoding(source));
            source = "game.cue";
        }
        List<string> arguments = [simple, source, startup];
        if (project.Flags != 0) arguments.Add(HdlOptions.FlagsArgument(project.Flags));
        arguments.AddRange([project.Dma, "-hide"]);
        await host.HdlDumpAsync(drive, image.IsDvd ? HdlCommand.InjectDvd : HdlCommand.InjectCd, arguments, work.Path, link, operation).ConfigureAwait(false);

        // Beside an ISO file hdl_dump looks for a ZSO file with the same name and takes this one.
        bool isCompressed = File.Exists(Path.ChangeExtension(image.DataFile, ".zso")) && image.SectorSize == DiscImage.SectorSize;
        long size = isCompressed ? 0 : image.DataSize / 1024;
        if (isCompressed) operation.Log(T("The compressed image with the extension .zso next to the disc image was installed."));
        operation.Begin(T("Checking the game"));
        var list = HdlDump.ParseGames((await host.HdlDumpAsync(drive, HdlCommand.Games, [], work.Path, null, operation).ConfigureAwait(false)).Output);
        var table = await host.ReadTableAsync(drive, operation).ConfigureAwait(false);
        if (table.Find(plan.GamePartition!)?.Game is not { } game || game.Startup != startup || !list.Any(g => g.Startup == startup && g.SizeInKb == game.ImageSize / 1024) || (size > 0 && game.ImageSize / 1024 != size))
            throw new UserException(T($"The game was written, but {plan.GamePartition} is not complete on the drive."));
        if (simple != title) await host.SetGameTitleAsync(drive, plan.GamePartition!, title, operation).ConfigureAwait(false);
    }

    /// <summary>
    /// modify_header takes its files from the working folder, in small letters. A file it cannot use is left out without an error, so the result is read back.
    /// </summary>
    private async Task WriteHeaderAsync(PsxProject project, string partition, Operation operation)
    {
        operation.Begin(T("Writing the header of the partition"));
        using var work = new WorkFolder();
        var written = new Dictionary<string, byte[]>();
        foreach (string name in HeaderFiles)
        {
            // Earlier versions wrote SYSTEM.CNF in capital letters.
            string? file = Directory.EnumerateFiles(project.Folder, "*", FileNames.TopFiles).FirstOrDefault(f => Path.GetFileName(f).Equals(name, StringComparison.OrdinalIgnoreCase));
            if (file is null) continue;
            written[name] = File.ReadAllBytes(file);
            File.WriteAllBytes(work[name], written[name]);
        }
        if (!written.TryGetValue("icon.sys", out byte[]? icon) || icon.Length > IconSys.MaxSize) throw new UserException(T("icon.sys of the project is missing or too large. Edit and save the project again."));
        await WriteHeaderFilesAsync(partition, work.Path, written, operation).ConfigureAwait(false);
    }

    private async Task WriteHeaderFilesAsync(string partition, string folder, IReadOnlyDictionary<string, byte[]> written, Operation operation)
    {
        await host.HdlDumpAsync(drive, HdlCommand.ModifyHeader, [partition], folder, null, operation).ConfigureAwait(false);
        var table = await host.ReadTableAsync(drive, operation).ConfigureAwait(false);
        var header = await host.ReadHeaderAsync(drive, (table.Find(partition) ?? throw new UserException(T($"{partition} is not on the drive."))).Start, operation).ConfigureAwait(false);
        foreach (string name in (string[])["system.cnf", "icon.sys", "list.ico", "boot.kelf"])
            if (written.TryGetValue(name, out byte[]? data) && data.Length > 0 && header.FirstOrDefault(f => f.Name == name)?.Data.AsSpan().SequenceEqual(data) != true)
                throw new UserException(T($"hdl_dump did not write {name} into the header of {partition}. The file may be too large."));
    }

    /// <summary>The files have the same paths in the project folder and in the partition.</summary>
    private async Task CopyFilesAsync(PsxProject project, string partition, IReadOnlyList<ProjectFile> files, IReadOnlyList<string> obsolete, bool isNew, Operation operation)
    {
        List<ShellStep> steps = [ShellStep.Mount(partition)];
        steps.AddRange(obsolete.Select(p => ShellStep.Remove(PfsFiles.FromRoot(p))));
        foreach (string name in (string[])["res", "res/image"])
            if (Directory.Exists(project.PathOf([.. name.Split('/')]))) steps.Add(ShellStep.MakeFolder(name) with { MayFail = !isNew });
        foreach (var file in files)
        {
            // pfsshell does not shorten a longer file that exists already.
            if (!isNew) steps.Add(ShellStep.Remove(PfsFiles.FromRoot(file.Path)) with { MayFail = true });
            steps.Add(ShellStep.Put(PfsFiles.FromRoot(file.Path), file.Size));
        }
        steps.Add(ShellStep.Unmount());
        await host.PfsShellAsync(drive, steps, ToolPaths.WithoutDriveLetter(project.Folder), operation).ConfigureAwait(false);
        await new PfsFiles(host, drive, partition).CheckAsync(files.Select(f => (f.Path, f.Size)), operation).ConfigureAwait(false);
    }

    /// <summary>Sizes of all files of a project partition by their path.</summary>
    private async Task<Dictionary<string, long>> ReadFilesAsync(string partition, Operation operation)
    {
        var content = new PfsFiles(host, drive, partition);
        var result = new Dictionary<string, long>();
        string folder = "/";
        foreach (string next in (string[])["res", "image", ""])
        {
            var entries = await content.ListAsync(folder, operation).ConfigureAwait(false);
            foreach (var entry in entries.Where(e => !e.IsFolder)) result[PfsFiles.Join(folder, entry.Name)] = entry.Size;
            if (!entries.Any(e => e.IsFolder && e.Name == next)) break;
            folder = PfsFiles.Join(folder, next);
        }
        return result;
    }

    /// <summary>Changes the title in the header and in res/info.sys of a partition.</summary>
    private async Task ChangeMenuTitleAsync(ApaPartition partition, string title, Operation operation)
    {
        using var work = new WorkFolder();
        var header = await host.ReadHeaderAsync(drive, partition.Start, operation).ConfigureAwait(false);
        if (header.FirstOrDefault(f => f.Name == "icon.sys") is { } file)
        {
            var icon = IconSys.Parse(file.Data);
            icon.Title = title;
            if (icon.Remaining >= 0)
            {
                File.WriteAllBytes(work["icon.sys"], icon.ToBytes());
                await WriteHeaderFilesAsync(partition.Name, work.Path, new Dictionary<string, byte[]> { ["icon.sys"] = icon.ToBytes() }, operation).ConfigureAwait(false);
            }
        }
        var files = new PfsFiles(host, drive, partition.Name);
        var entries = await files.ListAsync("/", operation).ConfigureAwait(false);
        if (!entries.Any(e => e.IsFolder && e.Name == "res")) return;
        if ((await files.ListAsync("/res", operation).ConfigureAwait(false)).FirstOrDefault(e => e.Name == "info.sys") is not { } info) return;
        string local = await files.DownloadAsync("/res", [info], work.Path, operation).ConfigureAwait(false);
        var text = InfoSys.Parse(File.ReadAllBytes(local));
        text.Title = title;
        File.WriteAllBytes(local, text.ToBytes());
        await files.UploadAsync([local], "/res", operation).ConfigureAwait(false);
    }

    private async Task RunHdlAsync(HdlCommand command, IReadOnlyList<string> arguments, Operation operation)
    {
        using var work = new WorkFolder();
        await host.HdlDumpAsync(drive, command, arguments, work.Path, null, operation).ConfigureAwait(false);
    }

    /// <summary>The partitions of this plan that exist now and did not exist before. The job may be cancelled, so this runs without its token.</summary>
    private async Task<IReadOnlyList<string>> FindCreatedAsync(ApaTable before, InstallPlan plan)
    {
        try
        {
            var now = await host.ReadTableAsync(drive, Operation.None).ConfigureAwait(false);
            return [.. new[] { plan.Partition, plan.GamePartition }.OfType<string>().Where(n => now.Find(n) is not null && before.Find(n) is null)];
        }
        catch (UserException) { return []; }
    }

    /// <summary>Title for the game list: the one of the menu, not the name of the project.</summary>
    private static string TitleOf(PsxProject project)
    {
        string file = project.PathOf("icon.sys");
        string title = File.Exists(file) ? IconSys.Parse(File.ReadAllBytes(file)).Title : "";
        return title.Length > 0 ? title : project.Name;
    }

    /// <summary>Titles of installed games have at most 64 bytes.</summary>
    internal static string LimitTitle(string title)
    {
        title = title.Trim();
        while (Encoding.UTF8.GetByteCount(title) > HdlGameHeader.MaxTitle) title = title[..^1].TrimEnd();
        return title.Length > 0 && char.IsHighSurrogate(title[^1]) ? title[..^1] : title;
    }

    private static string IconSubtitle(PsxProject project) => project.Id;

    private static bool IsDisc(string name) => name.StartsWith("IMAGE", StringComparison.Ordinal) && name.EndsWith(".VCD", StringComparison.Ordinal);

    /// <summary>hdl_dump for Windows reads the CUE sheet in the letters of the system language.</summary>
    private static Encoding ToolEncoding(string path) => (Ascii.IsValid(path) ? null : ToolPaths.SystemLetters) ?? new UTF8Encoding(false);
}
