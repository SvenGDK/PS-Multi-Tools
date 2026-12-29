using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;

namespace PSMultiTools.Core.Install;

/// <summary>The services on consoles that install a package from an address.</summary>
public enum InstallerKind
{
    /// <summary>App of the PS4 with a web service.</summary>
    RemoteInstaller,

    /// <summary>GoldHEN runs a small program that PS Multi Tools sends.</summary>
    GoldHen,

    /// <summary>Web form of etaHEN.</summary>
    EtaHen2,

    /// <summary>JSON message to etaHEN.</summary>
    EtaHen1,

    /// <summary>Payload of the project pkg-sender.</summary>
    Receiver,

    /// <summary>Service of the ezRemote client.</summary>
    EzRemote,
}

/// <summary>What the program knows about each installer.</summary>
public static class Installers
{
    extension(InstallerKind kind)
    {
        public ConsoleId Console => kind is InstallerKind.RemoteInstaller or InstallerKind.GoldHen ? ConsoleId.PS4 : ConsoleId.PS5;

        /// <summary>The usual port.</summary>
        public int Port => kind switch { InstallerKind.GoldHen or InstallerKind.EtaHen1 => 9090, InstallerKind.EzRemote => 9040, _ => 12800 };

        public string Label => kind switch
        {
            InstallerKind.RemoteInstaller => T("Remote Package Installer"),
            InstallerKind.GoldHen => T("GoldHEN (BinLoader Server)"),
            InstallerKind.EtaHen2 => T("etaHEN (Direct Package Installer V2)"),
            InstallerKind.EtaHen1 => T("etaHEN (Direct Package Installer V1)"),
            InstallerKind.Receiver => T("pkg-sender receiver"),
            _ => T("ezRemote"),
        };

        /// <summary>What the user has to do on the console before it works.</summary>
        public string Help => kind switch
        {
            InstallerKind.RemoteInstaller => T("Open the app Remote Package Installer on the PS4 and keep it open."),
            InstallerKind.GoldHen => T("Turn on \"BinLoader Server\" in the settings of GoldHEN."),
            InstallerKind.EtaHen2 => T("Turn on the Direct Package Installer V2 in the etaHEN toolbox under Services."),
            InstallerKind.EtaHen1 => T("Turn on the Direct Package Installer in the etaHEN toolbox under Services."),
            InstallerKind.Receiver => T("Start pkg-receiver.elf on the PS5."),
            _ => T("Start the package installer of ezRemote on the PS5."),
        };
    }

    /// <summary>The installers of a console, the most convenient one first.</summary>
    public static IReadOnlyList<InstallerKind> Of(ConsoleId console) => [.. Enum.GetValues<InstallerKind>().Where(k => k.Console == console)];
}

/// <summary>An installer that answers on a console.</summary>
public sealed record FoundInstaller(InstallerKind Kind, int Port)
{
    public FoundInstaller(InstallerKind kind) : this(kind, kind.Port) { }
}

/// <summary>What an installer needs to know about a package.</summary>
public sealed record InstallRequest(Uri Address, string Name)
{
    public string ContentId { get; init; } = "";

    /// <summary>GD, AC, AL or DP.</summary>
    public string ContentType { get; init; } = "GD";

    public long Size { get; init; }

    public byte[]? Icon { get; init; }

    /// <summary>Address of the icon on the own web server.</summary>
    public Uri? IconAddress { get; init; }

    /// <summary>Address of the description of the package on the own web server. Only the way through GoldHEN needs it.</summary>
    public Uri? Manifest { get; init; }

    /// <summary>Tells whether the console has loaded something from the own web server.</summary>
    public Func<bool> HasStarted { get; init; } = () => false;
}

/// <summary>Progress that the console itself reports.</summary>
public readonly record struct TaskState(long Done, long Total, long SecondsLeft, bool IsFinished, int Error);

/// <summary>An installation that the console reports about.</summary>
public interface IInstallTask
{
    Task<TaskState> ReadAsync(Operation operation);

    Task PauseAsync(Operation operation);

    Task ResumeAsync(Operation operation);

    /// <summary>Removes the download from the list of the console.</summary>
    Task RemoveAsync(Operation operation);
}

/// <summary>A connection to an installer. It is used for one package after the other.</summary>
public abstract class PackageInstaller : IAsyncDisposable
{
    /// <summary>The console opens the package before it answers, which can take a while.</summary>
    protected static readonly TimeSpan AnswerTime = TimeSpan.FromMinutes(2);

    /// <param name="ownAddress">Address of this computer in the network of the console.</param>
    /// <param name="ownPort">Port of this computer for the way through GoldHEN, on which the console connects. 0 takes any free one.</param>
    public static PackageInstaller Create(string host, FoundInstaller installer, string ownAddress, int ownPort = 0) => installer.Kind switch
    {
        InstallerKind.RemoteInstaller => new RemoteInstaller(host, installer.Port),
        InstallerKind.GoldHen => new GoldHenInstaller(host, ownAddress, ownPort),
        InstallerKind.EtaHen2 => new EtaHenInstaller(host, installer.Port),
        InstallerKind.EtaHen1 => new EtaHenMessageInstaller(host, installer.Port),
        InstallerKind.Receiver => new ReceiverInstaller(host, installer.Port),
        _ => new EzRemoteInstaller(host, installer.Port),
    };

    /// <summary>Asks the console to load and install a package. Fails with the reason of the console. Returns null when the console gives no progress.</summary>
    public abstract Task<IInstallTask?> InstallAsync(InstallRequest request, Operation operation);

    public virtual ValueTask DisposeAsync()
    {
        GC.SuppressFinalize(this);
        return ValueTask.CompletedTask;
    }
}

/// <summary>Texts for the error codes of the install services.</summary>
public static class InstallErrors
{
    /// <summary>The console has no more information than the code, so the text names the usual reason, if there is one.</summary>
    public static string Describe(int code) => Sentences(T($"The console did not install the package, error {code} (0x{unchecked((uint)code):X8})."), ReasonOf(code));

    public static UserException Failure(int code) => new(Describe(code));

    public static string? ReasonOf(int code) => unchecked((uint)code) switch
    {
        // Background downloads of the PS4.
        0x80990033 => T("The console could not load the package. It has to be in the same network as this device."),
        0x80990015 or 0x80990086 => T("An older download of this package is still in the list of the console. Delete it there first."),
        0x80990088 => T("The console has this package already."),
        0x80990006 => T("The installer on the console does not support this package."),
        0x80990039 or 0x80990085 => T("The console does not have enough free space."),
        // Installer of the PS4 and PS5.
        0x80A30002 or 0x80A30010 or 0x80A30026 or 0x80A3002E or 0x80A3002F => T("The console does not have enough free space."),
        0x80A30004 or 0x80A3000A => T("The main game is missing. Install it first."),
        0x80A30006 or 0x80A30009 => T("The console does not accept this kind of package."),
        0x80A30008 or 0x80A3000B or 0x80A30014 => T("The package is damaged or incomplete."),
        0x80A3000C => T("The game is running. Close it on the console first."),
        0x80A3000D => T("The package needs a newer system version."),
        0x80A30015 or 0x80A30021 => T("The console is installing something else. Wait until it finishes."),
        0x80A30016 or 0x80A30022 => T("The console has this package already."),
        0x80A30019 => T("The update does not fit the installed game."),
        _ => null,
    };
}
