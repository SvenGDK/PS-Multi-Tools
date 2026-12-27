using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.MemoryCards;

/// <summary>Installs Free MC Boot 1.94 for all PS2 models on the card in the adaptor.</summary>
public static class FreeMcBoot
{
    private const string Main = "BIEXEC-SYSTEM";

    /// <summary>Folder with the files of Free MC Boot.</summary>
    public static string SourceFolder => AppPaths.Tool("PS2", "FMCB");

    /// <summary>Programs that have to be signed for the card, with their names on it.</summary>
    private static readonly (string Source, string Name)[] Signed = [("SYSTEM/FMCB.XLF", "osdmain.elf"), ("SYSTEM/OSD110.XLF", "osd110.elf"), ("SYSTEM/OSDSYS.XLF", "osdsys.elf")];

    private static readonly (string Folder, string Target, string[] Files)[] Plain =
    [
        ("SYSTEM", Main, ["ATAD.IRX", "HDDLOAD.IRX", "icon.sys", "FMCB.icn"]),
        ("SYS-CONF", "SYS-CONF", ["FREEMCB.CNF", "FMCB_CFG.ELF", "USBD.IRX", "USBHDFSD.IRX", "icon.sys", "sysconf.icn"]),
        ("APPS", "APPS", ["icon.sys", "FMCBapps.icn"]),
        ("BOOT", "BOOT", ["icon.sys", "BOOT.icn", "BOOT.ELF", "ESR.ELF", "ESRGUI.ELF", "OPL.ELF", "SMS.ELF"]),
    ];

    private static readonly string[] Folders = ["APPS", "BOOT", "BAEXEC-SYSTEM", "BCEXEC-SYSTEM", "BEEXEC-SYSTEM", Main, "SYS-CONF"];

    /// <summary>The consoles look for different names, depending on region and model. All of them lead to the same data.</summary>
    private static readonly (string Name, string[] Links)[] Links =
    [
        ("osdmain.elf",
        [
            "BAEXEC-SYSTEM/osd120.elf", "BAEXEC-SYSTEM/osdmain.elf", "BCEXEC-SYSTEM/osdmain.elf", "BEEXEC-SYSTEM/osdmain.elf",
            "BEEXEC-SYSTEM/osd130.elf", $"{Main}/osd130.elf", "BAEXEC-SYSTEM/osd130.elf",
        ]),
        ("icon.sys", ["BAEXEC-SYSTEM/icon.sys", "BCEXEC-SYSTEM/icon.sys", "BEEXEC-SYSTEM/icon.sys"]),
        ("FMCB.icn", ["BAEXEC-SYSTEM/FMCB.icn", "BCEXEC-SYSTEM/FMCB.icn", "BEEXEC-SYSTEM/FMCB.icn"]),
    ];

    private static IEnumerable<string> AllFiles => Signed.Select(s => s.Source).Concat(Plain.SelectMany(p => p.Files.Select(f => $"{p.Folder}/{f}")));

    /// <summary>Files that are missing in the source folder, as relative paths.</summary>
    public static IReadOnlyList<string> MissingFiles() => [.. AllFiles.Where(f => !File.Exists(PathOf(f)))];

    /// <summary>Signs the programs for this card, copies all files and creates the links. Stops at the first step that fails.</summary>
    public static async Task InstallAsync(AdaptorCard card, Operation operation)
    {
        if (MissingFiles() is { Count: > 0 } missing) throw new UserException(T(missing.Count, $"{missing.Count} file of FreeMcBoot is missing from {SourceFolder}: {missing[0]}.", $"{missing.Count} files of FreeMcBoot are missing from {SourceFolder}, for example {missing[0]}."));
        const int Cluster = 1024, FolderSpace = 8 * Cluster;
        long needed = AllFiles.Sum(f => (ByteSize.OfFile(PathOf(f)) + Cluster - 1) / Cluster * Cluster) + (Folders.Length * FolderSpace);
        var info = await card.ReadInfoAsync(operation);
        if (info.Free is not { } free) throw new UserException(T("The memory card is not formatted. Format it first."));
        if (free < needed) throw new UserException(T($"FreeMcBoot needs {ByteSize.Format(needed)}, but the memory card only has {ByteSize.Format(free)} free. Delete files or format the card."));

        int total = (Signed.Length * 2) + Folders.Length + Plain.Sum(p => p.Files.Length) + Links.Sum(l => l.Links.Length) + 1, step = 0;
        string temporary = Path.Combine(AppPaths.CacheFolder("FreeMcBoot"), Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temporary);
        try
        {
            foreach (var (source, name) in Signed) await StepAsync(T($"Signing {name}"), () => card.SignAsync(PathOf(source), Path.Combine(temporary, name), operation));

            var existing = (await card.ListAsync("", operation)).Select(e => e.Name).ToHashSet(StringComparer.OrdinalIgnoreCase);
            foreach (string folder in Folders) await StepAsync(T($"Creating the folder {folder}"), () => existing.Contains(folder) ? Task.CompletedTask : card.CreateFolderAsync(folder, operation));

            foreach (var (_, name) in Signed) await StepAsync(T($"Writing {name}"), () => card.AddAsync(Path.Combine(temporary, name), $"{Main}/{name}", operation));
            foreach (var (folder, target, files) in Plain)
                foreach (string file in files) await StepAsync(T($"Writing {file}"), () => card.AddAsync(PathOf($"{folder}/{file}"), $"{target}/{file}", operation));

            foreach (var (name, links) in Links)
                foreach (string link in links) await StepAsync(T($"Linking {link}"), () => card.LinkAsync($"{Main}/{name}", link, operation));
            await StepAsync(T("Checking the links"), () => CheckLinksAsync(card, operation));
        }
        finally { Directory.Delete(temporary, recursive: true); }

        async Task StepAsync(string text, Func<Task> work)
        {
            operation.Report(step++, total, text);
            try { await work(); }
            catch (UserException ex) { throw new UserException(T($"{text} failed (step {step} of {total}). {ex.Message} Format the card and try again, or use another 8 MB card."), ex); }
        }
    }

    /// <summary>The tool does not report errors of links, so the folders are read again.</summary>
    private static async Task CheckLinksAsync(AdaptorCard card, Operation operation)
    {
        foreach (var folder in Links.SelectMany(l => l.Links).GroupBy(CardPath.Parent))
        {
            var names = (await card.ListAsync(folder.Key, operation)).Select(e => e.Name).ToHashSet(StringComparer.OrdinalIgnoreCase);
            if (folder.FirstOrDefault(l => !names.Contains(CardPath.Split(l).Name)) is { } missing) throw new UserException(T($"{missing} was not created."));
        }
    }

    private static string PathOf(string file) => Path.Combine([SourceFolder, .. file.Split('/')]);
}
