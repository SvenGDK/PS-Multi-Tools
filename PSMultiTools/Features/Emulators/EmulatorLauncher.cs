using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.External;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Emulators;

/// <summary>Starts backups with the emulator of their console. All methods are called on the UI thread.</summary>
public static class EmulatorLauncher
{
    private static readonly FileType Programs = OperatingSystem.IsWindows() ? new FileType(Mark("Programs"), "*.exe") : FileType.Any;

    /// <summary>
    /// Starts a backup. Without a chosen emulator the user is asked for the program once. A missing BIOS or firmware can be added on the way.
    /// </summary>
    /// <param name="console">Console of the backup.</param>
    /// <param name="file">Backup file or folder, or the id of an installed game when the emulator starts it that way.</param>
    /// <param name="moreArguments">Options in front of the file, for example "-r" for an installed game of Vita3K.</param>
    public static async Task PlayAsync(ConsoleId console, string file, params string[] moreArguments)
    {
        if (Path.IsPathFullyQualified(file) && !File.Exists(file) && !Directory.Exists(file)) throw new UserException(T($"{file} does not exist anymore."));
        if (await RequireAsync(console) is not { } emulator || !await CheckNeedsAsync(emulator)) return;
        ExternalTool.At(ProgramOf(emulator)).Launch(emulator.Arguments(ProgramOf(emulator), file, moreArguments)).Dispose();
        AppHost.Toasts.Info(T($"{emulator.Name} is starting."));
    }

    /// <summary>The emulator of a console. Asks for its program when there is none. Null when the user cancels.</summary>
    public static async Task<Emulator?> RequireAsync(ConsoleId console)
    {
        if (Emulator.InUse(console) is { } known) return known;
        var emulators = Emulator.For(console);
        string names = AnyOf(emulators.Select(e => e.Name));
        string text = T($"{ConsoleInfo.Of(console).Name} backups start with {names}. Choose the program once. It will be remembered.");
        switch (await AppHost.Dialogs.ChooseAsync(T("Choose an emulator"), text, new("cancel", T("Cancel")), new("page", T("Show emulators")), new("choose", T("Choose program"), IsPrimary: true)))
        {
            case "choose": return await ChooseProgramAsync(emulators);
            case "page": AppHost.Navigator.OpenTool("emulators"); break;
        }
        return null;
    }

    /// <summary>Starts an emulator without a game, for example to change its settings.</summary>
    public static void Open(Emulator emulator) => ExternalTool.At(ProgramOf(emulator)).Launch([]).Dispose();

    /// <summary>Runs the emulator of a console with own options and waits until it is closed, for example to install a package.</summary>
    /// <returns>False when there is no emulator, when the user stopped or when it failed.</returns>
    public static async Task<bool> RunAsync(ConsoleId console, string title, params string[] arguments)
        => await RequireAsync(console) is { } emulator && await RunAsync(emulator, title, arguments);

    /// <summary>Folder of RPCS3 with "dev_hdd0" or folder of Vita3K with "ux0". Null when the emulator is not known yet.</summary>
    public static string? StorageFolder(ConsoleId console)
        => Emulator.InUse(console) is { } emulator ? EmulatorFolders.Storage(emulator.Name, ProgramOf(emulator), SystemFolders.Current) : null;

    /// <summary>Lets the user choose the program of one of the emulators and remembers it.</summary>
    internal static async Task<Emulator?> ChooseProgramAsync(IReadOnlyList<Emulator> emulators)
    {
        if (await AppHost.Files.OpenFileAsync(T($"Program file of {AnyOf(emulators.Select(e => e.Name))}"), "emulators", Programs) is not { } path) return null;
        if (Emulator.ProgramFile(path) is null) throw new UserException(T($"{Path.GetFileName(path)} is not a program."));
        var emulator = emulators.FirstOrDefault(e => e.Matches(path)) ?? emulators[0];
        emulator.Choose(path);
        return emulator;
    }

    internal static string ProgramOf(Emulator emulator)
        => emulator.Program is { } path && Emulator.ProgramFile(path) is { } file ? file : throw new UserException(T($"The program file of {emulator.Name} is missing. Choose it on the Emulators page."));

    internal static string BiosFolder(Emulator emulator) => EmulatorFolders.Bios(emulator.Name, ProgramOf(emulator), SystemFolders.Current);

    /// <summary>Copies a BIOS file of the user into the folder of the emulator. False when the user cancels.</summary>
    internal static async Task<bool> AddBiosAsync(Emulator emulator)
    {
        string console = ConsoleInfo.Of(emulator.Console).Name;
        if (await AppHost.Files.OpenFileAsync(T($"{console} BIOS file"), "emulators.bios", new FileType(T("BIOS files"), "*.bin", "*.rom", "*.rom0")) is not { } source) return false;
        long size = ByteSize.OfFile(source);
        string usual = emulator.Console == ConsoleId.PS1 ? T("512 KB") : T("4 to 8 MB"), unusual = T($"{Path.GetFileName(source)} has {ByteSize.Format(size)}. A {console} BIOS has {usual}.");
        if (!EmulatorFolders.LooksLikeBios(size, emulator.Console) && !await AppHost.Dialogs.ConfirmAsync(T("Unusual size"), unusual, T("Copy anyway"))) return false;
        string folder = BiosFolder(emulator), target = Path.Combine(folder, Path.GetFileName(source));
        if (Path.GetFullPath(source).Equals(target, StringComparison.OrdinalIgnoreCase)) return true;
        if (File.Exists(target) && !await AppHost.Dialogs.ConfirmAsync(T("Replace BIOS file"), T($"{Path.GetFileName(target)} is already in {folder}."), T("Replace"))) return false;
        await Task.Run(() => FileCopy.CopyInto([source], folder, Operation.None));
        AppHost.Toasts.Success(T($"{Path.GetFileName(source)} was copied to {folder}."));
        return true;
    }

    /// <summary>Offers to add what the emulator needs. False when the user stops.</summary>
    private static async Task<bool> CheckNeedsAsync(Emulator emulator)
    {
        string program = ProgramOf(emulator), storage = EmulatorFolders.Storage(emulator.Name, program, SystemFolders.Current);
        switch (emulator.Needs)
        {
            case EmulatorNeeds.Bios:
                string folder = BiosFolder(emulator), console = ConsoleInfo.Of(emulator.Console).Name;
                if (EmulatorFolders.BiosFiles(folder, emulator.Console).Count > 0) return true;
                string text = T($"{emulator.Name} needs a {console} BIOS file to start backups. There is none in {folder}. Choose your BIOS file to copy it there.");
                return await AskAsync(T("BIOS file missing"), text, T("Choose BIOS file")) switch
                {
                    "add" => await AddBiosAsync(emulator),
                    "start" => true,
                    _ => false,
                };

            case EmulatorNeeds.Ps3Firmware:
                return EmulatorFolders.HasPs3Firmware(storage)
                    || await InstallFirmwareAsync(emulator, T("PS3 firmware missing"), T("RPCS3 needs the PS3 firmware to start games. Choose the file PS3UPDAT.PUP to install it."), "--installfw");

            case EmulatorNeeds.VitaFirmware:
                if (!EmulatorFolders.IsVitaSetUp(EmulatorFolders.Data(emulator.Name, program, SystemFolders.Current)))
                {
                    string? answer = await AskAsync(T("Vita3K is not set up"), T("Vita3K asks a few questions at its first start. Finish them, close Vita3K and start the game again."), T("Start Vita3K"));
                    if (answer == "add") Open(emulator);
                    return answer == "start";
                }
                string fonts = T("Many games need the font package of the PS Vita firmware. Choose the file PSP2UPDAT.PUP to install it.");
                string system = T("Vita3K needs the PS Vita firmware to start games. Choose the file PSVUPDAT.PUP to install it.");
                return (EmulatorFolders.HasVitaFonts(storage) || await InstallFirmwareAsync(emulator, T("Font package missing"), fonts, "--firmware"))
                    && (EmulatorFolders.HasVitaFirmware(storage) || await InstallFirmwareAsync(emulator, T("PS Vita firmware missing"), system, "--firmware"));

            default: return true;
        }
    }

    private static async Task<bool> InstallFirmwareAsync(Emulator emulator, string title, string text, string option)
    {
        switch (await AskAsync(title, Sentences(text, T($"Close {emulator.Name} when the installation is finished.")), T("Choose file")))
        {
            case "start": return true;
            case "add":
                if (await AppHost.Files.OpenFileAsync(T("Firmware file"), "emulators.firmware", new FileType(T("Firmware"), "*.pup")) is not { } firmware) return false;
                return await RunAsync(emulator, T($"Install {Path.GetFileName(firmware)}"), option, firmware);
            default: return false;
        }
    }

    private static Task<string?> AskAsync(string title, string text, string add)
        => AppHost.Dialogs.ChooseAsync(title, text, new DialogChoice("cancel", T("Cancel")), new DialogChoice("start", T("Start anyway")), new DialogChoice("add", add, IsPrimary: true));

    private static Task<bool> RunAsync(Emulator emulator, string title, params string[] arguments)
    {
        string program = ProgramOf(emulator);
        return AppHost.Activity.RunAsync(new ActivityItem { Title = title, Icon = "Icon.Gamepad2", Detail = emulator.Name }, async operation =>
        {
            operation.Begin(T($"Waiting for {emulator.Name}"));
            await ExternalTool.At(program).RunAsync(arguments, operation);
            return null;
        }, notify: false);
    }
}
