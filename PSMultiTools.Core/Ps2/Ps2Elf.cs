using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;

namespace PSMultiTools.Core.Ps2;

/// <summary>Values that emulators and cheat devices calculate from the program of a PS2 game.</summary>
public static class Ps2Elf
{
    /// <summary>The CRC that PCSX2 shows: all complete 32-bit words of the program combined with XOR.</summary>
    public static uint Crc(ReadOnlySpan<byte> elf)
    {
        uint crc = 0;
        for (int i = 0; i + 4 <= elf.Length; i += 4) crc ^= elf.U32Le(i);
        return crc;
    }

    /// <summary>Title ID and CRC of a PS2 disc image.</summary>
    public static (string Id, uint Crc) OfDisc(string path)
    {
        using var disc = DiscImage.Open(path);
        string name = Path.GetFileName(path);
        if (!DiscIds.IsPs2(disc) || DiscIds.BootFile(disc) is not { } boot) throw new UserException(T($"{name} is not a PS2 disc image."));
        if (disc.Find(boot) is not { IsFolder: false } entry) throw new UserException(T($"The program {boot} is missing from {name}."));
        return (DiscIds.Read(disc) ?? "", Crc(disc.ReadFile(boot, (int)Math.Min(entry.Size, 256 << 20))!));
    }
}
