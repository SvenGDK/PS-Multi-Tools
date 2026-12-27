using System.Globalization;
using System.Xml.Linq;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>Drives of macOS from diskutil.</summary>
public sealed class MacDriveSystem : IDriveSystem
{
    private const string DiskUtil = "/usr/sbin/diskutil";

    public IReadOnlyList<PhysicalDrive> List()
    {
        string list = LinuxDriveSystem.Run(DiskUtil, "list", "-plist") ?? throw new UserException(T("diskutil gave no list of drives."));
        return Parse(list, id => LinuxDriveSystem.Run(DiskUtil, "info", "-plist", id) ?? "");
    }

    public IRawDrive Open(PhysicalDrive drive, bool writable) => new RawDrive(drive.Path, writable);

    /// <summary>Combines the list of all drives with the details of each one.</summary>
    internal static IReadOnlyList<PhysicalDrive> Parse(string listPlist, Func<string, string> infoPlist)
    {
        var entries = Items(Entry(Root(listPlist), "AllDisksAndPartitions")).ToList();
        var drives = new List<PhysicalDrive>();
        foreach (var disk in entries)
        {
            string id = Text(disk, "DeviceIdentifier");
            // The container of an APFS partition appears as a second drive that lies on the real one.
            if (id.Length == 0 || Entry(disk, "APFSPhysicalStores") is not null) continue;
            var info = Root(infoPlist(id));
            if (Text(info, "VirtualOrPhysical") == "Virtual" && Text(info, "BusProtocol") == "") continue;
            var volumes = new List<string>();
            Collect(disk, volumes);
            foreach (var container in entries)
                if (Items(Entry(container, "APFSPhysicalStores")).Any(s => Parent(Text(s, "DeviceIdentifier")) == id)) Collect(container, volumes);

            string bus = Text(info, "BusProtocol");
            drives.Add(new PhysicalDrive
            {
                Path = "/dev/" + id,
                Name = id,
                Model = Text(info, "MediaName"),
                // macOS gives no serial number. The place in the device tree changes only when the drive is plugged in elsewhere.
                Serial = Text(info, "DeviceTreePath"),
                Size = long.TryParse(Text(info, "TotalSize") is { Length: > 0 } total ? total : Text(disk, "Size"), NumberStyles.None, CultureInfo.InvariantCulture, out long size) ? size : 0,
                Connection = bus switch
                {
                    "USB" => DriveConnection.Usb,
                    "SATA" or "ATA" => DriveConnection.Sata,
                    "PCI-Express" or "Apple Fabric" => DriveConnection.Nvme,
                    "Secure Digital" => DriveConnection.Card,
                    "Disk Image" => DriveConnection.Virtual,
                    _ => DriveConnection.Unknown,
                },
                IsSystem = volumes.Any(v => v == "/" || v.StartsWith("/System/", StringComparison.Ordinal)),
                Volumes = [.. volumes.Distinct()],
                HasForeignPartitions = Items(Entry(disk, "Partitions")).Any(),
            });
        }
        return drives;
    }

    private static void Collect(XElement disk, List<string> volumes)
    {
        foreach (var part in Items(Entry(disk, "Partitions")).Concat(Items(Entry(disk, "APFSVolumes"))).Append(disk))
            if (Text(part, "MountPoint") is { Length: > 0 } folder) volumes.Add(folder);
    }

    /// <summary>"disk0s2" belongs to "disk0".</summary>
    private static string Parent(string id)
    {
        int cut = id.IndexOf('s', "disk".Length);
        return cut > 0 ? id[..cut] : id;
    }

    private static XElement? Root(string plist)
    {
        try { return plist.Length == 0 ? null : XDocument.Parse(plist).Root?.Element("dict"); }
        catch (System.Xml.XmlException ex) { throw new UserException(T("diskutil gave an answer that cannot be read."), ex); }
    }

    /// <summary>In a property list the value follows after its key.</summary>
    private static XElement? Entry(XElement? dictionary, string key) => dictionary?.Elements("key").FirstOrDefault(k => k.Value == key)?.ElementsAfterSelf().FirstOrDefault();

    private static IEnumerable<XElement> Items(XElement? array) => array?.Elements("dict") ?? [];

    private static string Text(XElement? dictionary, string key) => Entry(dictionary, key)?.Value.Trim() ?? "";
}
