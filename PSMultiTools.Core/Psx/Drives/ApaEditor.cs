using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>
/// Changes the name of a partition. pfsshell for Windows cannot do this, and hdl_dump damages names that do not follow its own
/// pattern. Only the name and the checksum of the 1024 bytes long header change.
/// </summary>
public static class ApaEditor
{
    public static void Rename(IRawDrive drive, ApaTable table, string name, string newName)
    {
        var partition = table.Find(name) ?? throw new UserException(T($"There is no partition with the name {name}."));
        if (partition.IsSystem) throw new UserException(T($"{name} belongs to the console and cannot be renamed."));
        if (PartitionNames.Check(newName) is { } problem) throw new UserException(problem);
        if (table.Partitions.Any(p => p.Start != partition.Start && p.Name.Equals(newName, StringComparison.OrdinalIgnoreCase))) throw new UserException(T($"There is already a partition with the name {newName}."));
        if (table.HasUnfinishedChange) throw new UserException(T("An earlier change to the partition table was interrupted. Open the partition list once with pfsshell or start the console with the drive, then try again."));

        Write(drive, partition.Start, partition.Name, newName);
        // Additional parts repeat the name when the console or pfsshell created them, and are empty when hdl_dump did.
        foreach (long sub in partition.SubStarts) if (ApaHeader.Read(drive, sub) is { IsChecksumRight: true, IsSub: true } header && header.Name == partition.Name) Write(drive, sub, partition.Name, newName);
        drive.Flush();
    }

    private static void Write(IRawDrive drive, long sector, string expected, string name)
    {
        var header = ApaHeader.Read(drive, sector);
        header.Require(sector % ApaTable.SecondSlice);
        if (header.Name != expected) throw new UserException(T($"The partition table has changed: {expected} is no longer in its place. Read the drive again."));
        header.SetName(name);
        drive.Write(sector, header.Bytes);
        if (!drive.Read(sector, ApaTable.HeaderSectors).AsSpan().SequenceEqual(header.Bytes)) throw new UserException(T("The drive did not accept the new name. The partition table was read back with different data."));
    }
}
