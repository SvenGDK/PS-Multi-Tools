using System.Buffers.Binary;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.MemoryCards;

/// <summary>
/// The file system of a PS2 memory card in an image file: PCSX2 (.ps2), Open PS2 Loader (VMC), PS3 (.vm2) and images saved from a real card.
/// The image is kept in memory. Changes are written to the file with <see cref="Save"/>.
/// </summary>
public sealed class CardImage
{
    public const int PageSize = 512;
    private const int SpareSize = 16;
    private const int ClusterSize = 1024;
    public const int PagesPerBlock = 16;
    private const int ClustersPerBlock = PagesPerBlock * PageSize / ClusterSize;
    private const int NumbersPerCluster = ClusterSize / 4;
    private const int EntrySize = 512;
    private const int NameSize = 32;
    private const uint InUse = 0x80000000;
    private const uint LastCluster = 0xFFFFFFFF;
    private const uint FreeCluster = 0x7FFFFFFF;

    // Attributes of an entry.
    private const ushort Exists = 0x8000;
    private const ushort Folder = 0x0020;
    private const ushort NewFolder = 0x8427;
    private const ushort NewFile = 0x8497;
    private const ushort RootParent = 0xA426;

    private static readonly byte[] Magic = "Sony PS2 Memory Card Format "u8.ToArray();
    private readonly byte[] data;
    private readonly byte[]? spare;
    private readonly int allocOffset;
    private readonly int clusterCount;
    private readonly int[] indirect = new int[32];
    private int searchFrom;

    private CardImage(byte[] data, byte[]? spare)
    {
        (this.data, this.spare) = (data, spare);
        var head = data.Bytes;
        if (head.U16Le(40) != PageSize || head.U16Le(42) != ClusterSize / PageSize) throw new UserException(T("Memory cards with this page size are not supported."));
        int clusters = (int)Math.Min(head.U32Le(48), (uint)(data.Length / ClusterSize));
        allocOffset = (int)head.U32Le(52);
        for (int i = 0; i < indirect.Length; i++) indirect[i] = (int)head.U32Le(80 + (4 * i));
        if (allocOffset <= 0 || allocOffset >= clusters) throw new UserException(T("The memory card image is damaged."));

        // The console uses only 1000 of every 1024 clusters, one more for the root folder. Blocks with errors are left out.
        var badBlocks = new HashSet<uint>();
        for (int i = 0; i < 32; i++) badBlocks.Add(head.U32Le(208 + (4 * i)));
        int wanted = (clusters / 1000 * 1000) + 1, end = allocOffset;
        for (int found = 0; found < wanted && end < clusters; end++) if (!badBlocks.Contains((uint)(end / ClustersPerBlock))) found++;
        clusterCount = Math.Min(end - allocOffset, (int)Math.Min(head.U32Le(56), int.MaxValue));
    }

    /// <summary>True when the file also stores the error correction data of the pages (528 instead of 512 bytes).</summary>
    public bool HasEcc => spare is not null;

    /// <summary>Size of the card without error correction data.</summary>
    public long Size => data.Length;

    /// <summary>Free space in bytes.</summary>
    public long FreeSpace => (long)FreeClusters() * ClusterSize;

    public static CardImage Open(string path)
    {
        string name = Path.GetFileName(path);
        long length = ByteSize.OfFile(path);
        if (length is < 1 << 20 or > 512 << 20) throw new UserException(T($"{name} is not an image of a PS2 memory card."));
        byte[] file = File.ReadAllBytes(path);
        if (file.AsSpan(0, 2).SequenceEqual("MC"u8)) throw new UserException(T($"{name} is an image of a PS1 memory card. Only PS2 cards can be opened."));
        if (!file.AsSpan().StartsWith(Magic)) throw new UserException(T($"{name} is not an image of a PS2 memory card, or the card is not formatted."));
        try
        {
            // The card itself tells its size. The rest of a larger file is the error correction data.
            long pages = file.Bytes.U32Le(48) * (long)ClusterSize / PageSize;
            if (length < pages * (PageSize + SpareSize)) return new CardImage(file, null);
            byte[] data = new byte[pages * PageSize], spare = new byte[pages * SpareSize];
            for (int i = 0; i < pages; i++)
            {
                file.AsSpan(i * (PageSize + SpareSize), PageSize).CopyTo(data.AsSpan(i * PageSize));
                file.AsSpan((i * (PageSize + SpareSize)) + PageSize, SpareSize).CopyTo(spare.AsSpan(i * SpareSize));
            }
            return new CardImage(data, spare);
        }
        catch (UserException ex) { throw new UserException(Titled(name, ex.Message), ex); }
    }

    /// <summary>A new, formatted card.</summary>
    /// <param name="megabytes">8, 16, 32 or 64. Games are only made for 8 MB.</param>
    /// <param name="withEcc">True for PCSX2 and the PS3, false for Open PS2 Loader.</param>
    /// <param name="time">Time of the root folder.</param>
    public static CardImage Create(int megabytes, bool withEcc, DateTime time)
    {
        int clusters = megabytes * 1024;
        byte[] data = new byte[clusters * ClusterSize];
        data.AsSpan().Fill(0xFF);
        int fatClusters = (((clusters * 4) - 1) / ClusterSize) + 1, indirectClusters = (((fatClusters * 4) - 1) / ClusterSize) + 1;
        int firstIndirect = ClustersPerBlock, firstFat = firstIndirect + indirectClusters, alloc = firstFat + fatClusters;
        int blocks = clusters / ClustersPerBlock, spareBlock = blocks - 2, allocEnd = (spareBlock * ClustersPerBlock) - alloc;

        // Superblock. The values from 340 on are working data that the console writes too.
        var head = data.AsSpan(0, 384);
        head.Clear();
        Magic.CopyTo(head);
        "1.2.0.0"u8.CopyTo(head[28..]);
        BinaryPrimitives.WriteUInt16LittleEndian(head[40..], PageSize);
        BinaryPrimitives.WriteUInt16LittleEndian(head[42..], ClusterSize / PageSize);
        BinaryPrimitives.WriteUInt16LittleEndian(head[44..], PagesPerBlock);
        BinaryPrimitives.WriteUInt16LittleEndian(head[46..], 0xFF00);
        WriteNumbers(head[48..], (uint)clusters, (uint)alloc, (uint)allocEnd, 0, (uint)blocks - 1, (uint)spareBlock);
        for (int i = 0; i < 32; i++) WriteNumbers(head[(80 + (4 * i))..], i < indirectClusters ? (uint)(firstIndirect + i) : 0);
        head.Slice(208, 128).Fill(0xFF);
        (head[336], head[337]) = (2, 0x2B);
        WriteNumbers(head[340..], ClusterSize, NumbersPerCluster, ClustersPerBlock, 0xFFFFFFFF, 0, 0, 0, (uint)((clusters / 1000 * 1000) + 1), 0, 0, 0xFFFFFFFF);

        for (int i = 0; i < fatClusters; i++) WriteNumbers(data.AsSpan((firstIndirect * ClusterSize) + (4 * i)), (uint)(firstFat + i));
        for (int i = 0; i < allocEnd; i++) WriteNumbers(data.AsSpan((firstFat * ClusterSize) + (4 * i)), i == 0 ? LastCluster : FreeCluster);
        var root = data.AsSpan(alloc * ClusterSize, ClusterSize);
        root.Clear();
        WriteEntry(root, ".", NewFolder, 2, 0, 0, time, time);
        WriteEntry(root[EntrySize..], "..", RootParent, 0, 0, 0, time, time);

        var card = new CardImage(data, withEcc ? new byte[clusters * ClusterSize / PageSize * SpareSize] : null);
        if (withEcc) { card.spare!.AsSpan().Fill(0xFF); card.UpdateAllSpare(); }
        return card;
    }

    /// <summary>The same card with or without error correction data.</summary>
    public CardImage Convert(bool withEcc)
    {
        if (withEcc == HasEcc) return this;
        var other = new CardImage(data, withEcc ? new byte[data.Length / PageSize * SpareSize] : null);
        if (withEcc) { other.spare!.AsSpan().Fill(0xFF); other.UpdateAllSpare(); }
        return other;
    }

    /// <summary>Error correction data belongs into the files of PCSX2 (.ps2) and the PS3 (.vm2), but not into those of Open PS2 Loader (.bin). Other names tell nothing.</summary>
    public static bool? WantsEcc(string path) => Path.GetExtension(path).ToLowerInvariant() switch { ".ps2" or ".vm2" => true, ".bin" => false, _ => null };

    /// <summary>Writes the image. An existing file is replaced when everything is written.</summary>
    public void Save(string path)
    {
        using var output = new OutputFile(path, data.Length + (spare?.Length ?? 0));
        if (spare is null) output.Stream.Write(data);
        else
            for (int page = 0; page < data.Length / PageSize; page++)
            {
                output.Stream.Write(data, page * PageSize, PageSize);
                output.Stream.Write(spare, page * SpareSize, SpareSize);
            }
        output.Commit();
    }

    /// <summary>Files and folders of a folder. "" is the root.</summary>
    public IReadOnlyList<CardEntry> List(string folder)
    {
        var parent = RequireFolder(folder);
        string prefix = RealPath(folder);
        return [.. Entries(parent).Skip(2).Where(e => e.IsUsed).Select(e => new CardEntry(CardPath.Join(prefix, e.Name), e.IsFolder, e.IsFolder ? null : e.Length, e.Modified))];
    }

    public byte[] ReadFile(string path)
    {
        if (Find(path) is not { IsFolder: false } entry) throw new UserException(T($"The file {path} is not on the memory card."));
        byte[] content = new byte[entry.Length];
        int done = 0;
        foreach (int cluster in Chain(entry.Cluster))
        {
            if (done >= content.Length) break;
            int part = Math.Min(ClusterSize, content.Length - done);
            Cluster(cluster)[..part].CopyTo(content.AsSpan(done));
            done += part;
        }
        return done == content.Length ? content : throw new UserException(T($"The file {path} on the memory card is damaged."));
    }

    /// <summary>Writes a file into a folder that exists. A file with the same name is replaced.</summary>
    public void WriteFile(string path, ReadOnlySpan<byte> content, DateTime time)
    {
        var (folder, name) = CardPath.Split(path);
        CardPath.CheckName(name);
        var existing = Find(path);
        if (existing is { IsFolder: true }) throw new UserException(T($"{name} is already a folder on the memory card."));
        int clusters = (content.Length + ClusterSize - 1) / ClusterSize, freed = existing is null ? 0 : OnlyIn(existing).Clusters.Count;
        // The folder itself may need one more cluster for its list.
        if (clusters + 1 > FreeClusters() + freed)
            throw new UserException(T($"The memory card does not have enough space for {name}. Needed: {ByteSize.Format(content.Length)}, free: {ByteSize.Format(FreeSpace)}."));
        if (existing is not null) Remove(existing);

        int first = -1, before = -1;
        for (int i = 0; i < clusters; i++)
        {
            int cluster = Allocate();
            var target = Cluster(cluster);
            target.Clear();
            content.Slice(i * ClusterSize, Math.Min(ClusterSize, content.Length - (i * ClusterSize))).CopyTo(target);
            Touch(cluster);
            if (before < 0) first = cluster;
            else SetFat(before, (uint)cluster | InUse);
            before = cluster;
        }
        AddEntry(RequireFolder(folder), name, NewFile, content.Length, (uint)first, time);
    }

    public void CreateFolder(string path, DateTime time)
    {
        var (folder, name) = CardPath.Split(path);
        CardPath.CheckName(name);
        if (Find(path) is not null) throw new UserException(T($"{name} is already on the memory card."));
        if (FreeClusters() < 2) throw new UserException(T("The memory card is full."));
        int cluster = Allocate();
        Cluster(cluster).Clear();
        Touch(cluster);
        var parent = RequireFolder(folder);
        int index = AddEntry(parent, name, NewFolder, 2, (uint)cluster, time);
        // "." points to the entry of the folder, ".." to the entry of the folder above.
        var above = Entries(parent).First();
        WriteEntry(Cluster(cluster), ".", NewFolder, 0, parent.Cluster, index, time, time);
        WriteEntry(Cluster(cluster)[EntrySize..], "..", NewFolder, 0, above.Cluster, above.Parent, time, time);
        Touch(cluster);
    }

    /// <summary>Deletes a file, or a folder with everything inside.</summary>
    public void Delete(string path)
    {
        if (CardPath.Clean(path).Length == 0) throw new UserException(T("The root folder cannot be deleted."));
        Remove(Find(path) ?? throw new UserException(T($"{path} is not on the memory card.")));
    }

    // --- Entries ---

    private sealed record Entry(string Name, ushort Mode, int Length, uint Cluster, int Parent, DateTime? Modified, int Place)
    {
        public bool IsUsed => (Mode & Exists) != 0;
        public bool IsFolder => (Mode & Folder) != 0;
    }

    /// <summary>The root folder. Its own entry "." holds the number of its entries.</summary>
    private Entry Root => ReadEntry(PlaceOf(0, 0)) with { Cluster = 0 };

    private Entry? Find(string path)
    {
        var current = Root;
        foreach (string part in CardPath.Clean(path).Split('/', StringSplitOptions.RemoveEmptyEntries))
        {
            if (!current.IsFolder || Entries(current).Skip(2).FirstOrDefault(e => e.IsUsed && e.Name.Equals(part, StringComparison.OrdinalIgnoreCase)) is not { } next) return null;
            current = next;
        }
        return current;
    }

    /// <summary>The path with the upper and lower case letters that are on the card.</summary>
    private string RealPath(string path)
    {
        string real = "";
        foreach (string part in CardPath.Clean(path).Split('/', StringSplitOptions.RemoveEmptyEntries)) real = CardPath.Join(real, Find(CardPath.Join(real, part))?.Name ?? part);
        return real;
    }

    private Entry RequireFolder(string path) => Find(path) is { IsFolder: true } folder ? folder : throw new UserException(T($"The folder {path} is not on the memory card."));

    private IEnumerable<Entry> Entries(Entry folder)
    {
        int index = 0;
        foreach (int cluster in Chain(folder.Cluster))
            for (int half = 0; half < ClusterSize / EntrySize; half++, index++)
            {
                if (index >= folder.Length) yield break;
                yield return ReadEntry(PlaceOf(cluster, half));
            }
    }

    /// <summary>Position of an entry in the data.</summary>
    private int PlaceOf(int cluster, int half) => ((allocOffset + cluster) * ClusterSize) + (half * EntrySize);

    private Entry ReadEntry(int place)
    {
        var entry = data.Bytes.Slice(place, EntrySize);
        string name = entry.ZeroTerminated(64, NameSize, Encoding.Latin1);
        int length = (int)Math.Min(entry.U32Le(4), int.MaxValue);
        return new Entry(name, entry.U16Le(0), length, entry.U32Le(16), (int)entry.U32Le(20), ReadTime(entry.Slice(24, 8)), place);
    }

    private static void WriteEntry(Span<byte> target, string name, ushort mode, int length, uint cluster, int parent, DateTime created, DateTime modified)
    {
        target[..EntrySize].Clear();
        BinaryPrimitives.WriteUInt16LittleEndian(target, mode);
        BinaryPrimitives.WriteInt32LittleEndian(target[4..], length);
        WriteTime(target[8..], created);
        WriteNumbers(target[16..], cluster, (uint)parent);
        WriteTime(target[24..], modified);
        Encoding.Latin1.GetBytes(name, target.Slice(64, NameSize));
    }

    /// <summary>Uses a free entry of the folder or makes the folder longer.</summary>
    /// <returns>Number of the entry in the folder.</returns>
    private int AddEntry(Entry folder, string name, ushort mode, int length, uint cluster, DateTime time)
    {
        var entries = Entries(folder).ToList();
        if (entries.Count < 2) throw new UserException(T("The memory card image is damaged."));
        int index = entries.FindIndex(2, e => !e.IsUsed), place;
        if (index >= 0) place = entries[index].Place;
        else
        {
            index = entries.Count;
            var chain = Chain(folder.Cluster).ToList();
            if (index / 2 >= chain.Count)
            {
                int more = Allocate();
                Cluster(more).Clear();
                Touch(more);
                SetFat(chain[^1], (uint)more | InUse);
                chain.Add(more);
            }
            place = PlaceOf(chain[index / 2], index % 2);
            BinaryPrimitives.WriteInt32LittleEndian(data.AsSpan(LengthPlace(folder) + 4), index + 1);
        }
        WriteEntry(data.AsSpan(place), name, mode, length, cluster, 0, time, time);
        TouchPlace(place);
        WriteTime(data.AsSpan(LengthPlace(folder) + 24), time);
        TouchPlace(LengthPlace(folder));
        return index;
    }

    /// <summary>The length of a folder is in its entry in the folder above. The root keeps it in its own first entry.</summary>
    private static int LengthPlace(Entry folder) => folder.Place;

    private void Remove(Entry entry)
    {
        var (clusters, entries) = OnlyIn(entry);
        foreach (var gone in entries.Prepend(entry))
        {
            BinaryPrimitives.WriteUInt16LittleEndian(data.AsSpan(gone.Place), (ushort)(gone.Mode & ~Exists));
            TouchPlace(gone.Place);
        }
        foreach (int cluster in clusters) SetFat(cluster, GetFat(cluster) & ~InUse);
        searchFrom = 0;
    }

    /// <summary>
    /// The clusters and entries that nobody reaches without this entry. Free MC Boot stores one program under several names, and on a damaged card two entries can
    /// lead to the same folder. The data has to stay until the last of them is deleted.
    /// </summary>
    private (List<int> Clusters, List<Entry> Entries) OnlyIn(Entry entry)
    {
        var knownClusters = new HashSet<int>();
        HashSet<int> knownPlaces = [entry.Place];
        Follow(Root, knownClusters, knownPlaces);
        return Follow(entry, knownClusters, knownPlaces);
    }

    /// <summary>All clusters of a file, or of a folder with everything inside. What is known already is left out, so a folder that contains itself has an end, too.</summary>
    private (List<int> Clusters, List<Entry> Entries) Follow(Entry start, HashSet<int> knownClusters, HashSet<int> knownPlaces)
    {
        var clusters = new List<int>();
        var entries = new List<Entry>();
        var waiting = new Stack<Entry>([start]);
        while (waiting.TryPop(out var entry))
        {
            clusters.AddRange(Chain(entry.Cluster).Where(knownClusters.Add));
            if (!entry.IsFolder) continue;
            foreach (var child in Entries(entry).Skip(2).Where(e => e.IsUsed && knownPlaces.Add(e.Place)))
            {
                entries.Add(child);
                waiting.Push(child);
            }
        }
        return (clusters, entries);
    }

    // --- Clusters ---

    private Span<byte> Cluster(int number) => data.AsSpan((allocOffset + number) * ClusterSize, ClusterSize);

    /// <summary>All clusters of a file or folder. A chain with an error ends early.</summary>
    private IEnumerable<int> Chain(uint first)
    {
        uint current = first;
        for (int count = 0; current < (uint)clusterCount && count < clusterCount; count++)
        {
            yield return (int)current;
            uint next = GetFat((int)current);
            if (next == LastCluster || (next & InUse) == 0) yield break;
            current = next & ~InUse;
        }
    }

    private int FatPlace(int cluster)
    {
        int table = cluster / NumbersPerCluster;
        int list = indirect[table / NumbersPerCluster];
        long place = ((long)list * ClusterSize) + (4 * (table % NumbersPerCluster));
        long fat = place >= 0 && place + 4 <= data.Length ? data.Bytes.U32Le((int)place) : long.MaxValue;
        if (fat >= data.Length / ClusterSize) throw new UserException(T("The allocation table of the memory card is damaged."));
        return (int)(fat * ClusterSize) + (4 * (cluster % NumbersPerCluster));
    }

    private uint GetFat(int cluster) => data.Bytes.U32Le(FatPlace(cluster));

    private void SetFat(int cluster, uint value)
    {
        int place = FatPlace(cluster);
        WriteNumbers(data.AsSpan(place), value);
        TouchPlace(place);
    }

    private int FreeClusters()
    {
        int free = 0;
        for (int i = 0; i < clusterCount; i++) if ((GetFat(i) & InUse) == 0) free++;
        return free;
    }

    private int Allocate()
    {
        for (int i = searchFrom; i < clusterCount; i++)
        {
            if ((GetFat(i) & InUse) != 0) continue;
            SetFat(i, LastCluster);
            searchFrom = i + 1;
            return i;
        }
        throw new UserException(T("The memory card is full."));
    }

    // --- Error correction ---

    private void Touch(int cluster) => TouchPlace(PlaceOf(cluster, 0), ClusterSize);

    /// <summary>Calculates the error correction data of the changed pages again.</summary>
    private void TouchPlace(int place, int length = 1)
    {
        if (spare is null) return;
        for (int page = place / PageSize; page <= (place + length - 1) / PageSize; page++) WriteSpare(data.AsSpan(page * PageSize, PageSize), spare.AsSpan(page * SpareSize, SpareSize));
    }

    /// <summary>Pages that were never written keep the value of erased memory.</summary>
    private void UpdateAllSpare()
    {
        for (int page = 0; page < data.Length / PageSize; page++) if (data.AsSpan(page * PageSize, PageSize).IndexOfAnyExcept((byte)0xFF) >= 0) TouchPlace(page * PageSize);
    }

    /// <summary>Three bytes for every 128 bytes of a page, then zeros.</summary>
    internal static void WriteSpare(ReadOnlySpan<byte> page, Span<byte> target)
    {
        target[..SpareSize].Clear();
        for (int part = 0; part < PageSize / 128; part++)
        {
            int columns = 0, lines = 0, inverted = 0;
            for (int i = 0; i < 128; i++)
            {
                int value = page[(part * 128) + i];
                // Parity of single bits, pairs and halves of the byte, and of the whole byte.
                int parity = Bits(value & 0x55, 0) | Bits(value & 0x33, 1) | Bits(value & 0x0F, 2) | Bits(value & 0xAA, 4) | Bits(value & 0xCC, 5) | Bits(value & 0xF0, 6);
                columns ^= parity;
                if ((System.Numerics.BitOperations.PopCount((uint)value) & 1) == 0) continue;
                inverted ^= ~i;
                lines ^= i;
            }
            target[(part * 3) + 0] = (byte)(~columns & 0x77);
            target[(part * 3) + 1] = (byte)(~inverted & 0x7F);
            target[(part * 3) + 2] = (byte)(~lines & 0x7F);
        }

        static int Bits(int value, int position) => (System.Numerics.BitOperations.PopCount((uint)value) & 1) << position;
    }

    private static void WriteNumbers(Span<byte> target, params ReadOnlySpan<uint> numbers)
    {
        for (int i = 0; i < numbers.Length; i++) BinaryPrimitives.WriteUInt32LittleEndian(target[(4 * i)..], numbers[i]);
    }

    /// <summary>Unused byte, second, minute, hour, day, month, year (two bytes).</summary>
    private static DateTime? ReadTime(ReadOnlySpan<byte> time)
    {
        int year = time.U16Le(6);
        return year is > 1970 and < 2200 && time[5] is >= 1 and <= 12 && time[4] >= 1 && time[4] <= DateTime.DaysInMonth(year, time[5]) && time[3] < 24 && time[2] < 60 && time[1] < 60
            ? new DateTime(year, time[5], time[4], time[3], time[2], time[1], DateTimeKind.Unspecified) : null;
    }

    private static void WriteTime(Span<byte> target, DateTime time)
    {
        (target[0], target[1], target[2], target[3], target[4], target[5]) = (0, (byte)time.Second, (byte)time.Minute, (byte)time.Hour, (byte)time.Day, (byte)time.Month);
        BinaryPrimitives.WriteUInt16LittleEndian(target[6..], (ushort)time.Year);
    }
}
