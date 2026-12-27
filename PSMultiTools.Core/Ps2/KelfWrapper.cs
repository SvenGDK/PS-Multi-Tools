using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Ps2;

/// <summary>Consoles that start a wrapped program.</summary>
public enum KelfTarget
{
    Retail,
    Psx,
    All,
}

/// <summary>Puts a PS2 program into a KELF container. SCEDoormat_NoME does the work with prepared templates (KHN files).</summary>
public static class KelfWrapper
{
    /// <summary>The template rounds the size of the program up to a multiple of this.</summary>
    private const int Unit = 16;

    public static string TemplateOf(KelfTarget target) => AppPaths.Tool(target switch { KelfTarget.Retail => "KRYPTO(CEX).KHN", KelfTarget.Psx => "KRYPTO.KHN", _ => "KRYPTO(All).KHN" });

    /// <summary>Largest program that a template has room for.</summary>
    public static long LimitOf(string template)
    {
        using var file = new FileStream(template, FileMode.Open, FileAccess.Read, FileShare.Read);
        long limit = file.Length < 0x98 ? 0 : file.ReadAt(8, 4).Bytes.U32Le(0) - Unit;
        return limit > 0 ? limit : throw new UserException(T($"The template {Path.GetFileName(template)} is damaged. Put the original file into {Path.GetDirectoryName(template)}."));
    }

    /// <summary>Checks the program and the template, then writes the container. An existing file is replaced.</summary>
    public static async Task WrapAsync(string elf, string target, KelfTarget console, Operation operation)
    {
        string name = Path.GetFileName(elf), template = TemplateOf(console);
        if (!File.Exists(template)) throw new UserException(T($"The template {Path.GetFileName(template)} is missing. Put it into {Path.GetDirectoryName(template)}."));
        CheckProgram(elf);
        long size = (ByteSize.OfFile(elf) + Unit - 1) / Unit * Unit, limit = LimitOf(template);
        if (size > limit) throw new UserException(T($"{name} is too large. A KELF container has room for {ByteSize.Format(limit)}. Compress the program first, for example with ps2-packer."));

        operation.Begin(T($"Wrapping {name}"));
        target = Path.GetFullPath(target);
        Folders.Create(Path.GetDirectoryName(target)!);
        // The tool creates the file before it knows whether everything is fine, so it gets a temporary name.
        string temporary = $"{target}.{Guid.NewGuid():N}.part";
        try
        {
            var run = await ExternalTool.Bundled("SCEDoormat_NoME").RunAsync([Path.GetFullPath(elf), temporary, template], operation).ConfigureAwait(false);
            // The exit code is 1 for success and for some errors.
            bool isComplete = run.Output.Contains("Completed", StringComparison.Ordinal) && File.Exists(temporary) && ByteSize.OfFile(temporary) > size;
            if (!isComplete) throw new UserException(Sentences(T($"{name} could not be wrapped."), run.LastLine));
            File.Move(temporary, target, overwrite: true);
        }
        finally { File.Delete(temporary); }
    }

    private static void CheckProgram(string elf)
    {
        const int Mips = 8;
        using var file = new FileStream(elf, FileMode.Open, FileAccess.Read, FileShare.Read);
        var head = file.ReadUpTo(0, 0x34).Bytes;
        if (head.Length < 0x34 || !head.StartsWith("\u007FELF"u8)) throw new UserException(T($"{Path.GetFileName(elf)} is not a PS2 program (ELF)."));
        if (head[4] != 1 || head.U16Le(0x12) != Mips) throw new UserException(T($"{Path.GetFileName(elf)} is a program for another console. Only PS2 programs can be wrapped."));
    }
}
