using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Library;

/// <summary>What a console can do with a program or library (eboot.bin, .prx, .sprx).</summary>
public enum Ps5ProgramState
{
    Unknown,

    /// <summary>Plain ELF. It has to be signed before the console starts it.</summary>
    NotSigned,

    /// <summary>Readable and signed for consoles with homebrew support.</summary>
    FakeSigned,

    /// <summary>Readable with another signature.</summary>
    Signed,

    /// <summary>As it is on a retail console or disc.</summary>
    Encrypted,
}

/// <summary>Tells the states of PS4 and PS5 programs apart. Reads only the header.</summary>
public static class Ps5Programs
{
    private const uint Elf = 0x7F454C46, SelfPs4 = 0x4F153D1D, SelfPs5 = 0x5414F5EE;
    private const int HeaderSize = 0x20, SegmentSize = 0x20;
    private const ulong EncryptedSegment = 2, FakeProgram = 1;

    /// <summary>State of a file. Files that cannot be read are unknown.</summary>
    public static Ps5ProgramState Check(string path)
    {
        try
        {
            using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 1);
            return Check(file.ReadUpTo(0, 0x2000));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return Ps5ProgramState.Unknown; }
    }

    /// <summary>The program and the libraries of a backup in one text, for example "eboot.bin and 5 libraries: decrypted, fake signed".</summary>
    /// <returns>Also true when one of them has to be signed first.</returns>
    public static (string Text, bool NeedsSigning) Summarize(string folder, CancellationToken token)
    {
        var states = new List<(string Name, Ps5ProgramState State)>();
        string program = Path.Combine(folder, "eboot.bin"), libraries = Path.Combine(folder, "sce_module");
        if (File.Exists(program)) states.Add(("eboot.bin", Check(program)));
        if (Directory.Exists(libraries))
            foreach (string file in Directory.EnumerateFiles(libraries, "*", FileNames.TopFiles).Where(f => FileNames.HasExtension(f, ".prx", ".sprx")).Order(StringComparer.OrdinalIgnoreCase))
            {
                token.ThrowIfCancellationRequested();
                states.Add((Path.GetFileName(file), Check(file)));
            }
        var lines = states.GroupBy(s => s.State).Select(g => Titled(Names([.. g.Select(s => s.Name)]), Describe(g.Key)));
        return (string.Join('\n', lines), states.Any(s => s.State == Ps5ProgramState.NotSigned));

        static string Names(string[] names)
        {
            bool hasProgram = names[0] == "eboot.bin";
            int count = names.Length - (hasProgram ? 1 : 0);
            if (count <= 2) return ListOf(names);
            string libraries = T(count, $"{count} library", $"{count} libraries");
            return hasProgram ? ListOf([names[0], libraries]) : libraries;
        }
    }

    public static Ps5ProgramState Check(ReadOnlySpan<byte> head)
    {
        if (head.Length < HeaderSize) return Ps5ProgramState.Unknown;
        if (head.U32Be(0) == Elf) return Ps5ProgramState.NotSigned;
        if (head.U32Be(0) is not (SelfPs4 or SelfPs5)) return Ps5ProgramState.Unknown;

        // Header, one entry per segment, then the header of the program inside.
        int segments = head.U16Le(0x18), program = HeaderSize + (segments * SegmentSize);
        if (program + 0x40 > head.Length) return Ps5ProgramState.Unknown;
        for (int i = 0; i < segments; i++)
            if ((head.U64Le(HeaderSize + (i * SegmentSize)) & EncryptedSegment) != 0) return Ps5ProgramState.Encrypted;
        if (head.U32Be(program) != Elf) return Ps5ProgramState.Encrypted;

        // Behind the program headers, aligned to 16 bytes: authority id and kind of the program.
        ulong table = head.U64Le(program + 0x20);
        long info = (program + (long)Math.Min(table, 0x10000) + (head.U16Le(program + 0x36) * (long)head.U16Le(program + 0x38)) + 15) & ~15L;
        if (info + 16 > head.Length) return Ps5ProgramState.Signed;
        return head.U64Le((int)info + 8) == FakeProgram ? Ps5ProgramState.FakeSigned : Ps5ProgramState.Signed;
    }

    public static string Describe(Ps5ProgramState state) => state switch
    {
        Ps5ProgramState.NotSigned => T("decrypted, not signed"),
        Ps5ProgramState.FakeSigned => T("decrypted, fake-signed"),
        Ps5ProgramState.Signed => T("decrypted, signed"),
        Ps5ProgramState.Encrypted => T("encrypted"),
        _ => T("unknown format"),
    };
}
