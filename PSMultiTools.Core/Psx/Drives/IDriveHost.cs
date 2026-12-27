using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>
/// All work on drives that needs administrator rights. <see cref="LocalDriveHost"/> does it in the running process,
/// <see cref="RemoteDriveHost"/> passes it on to the helper with administrator rights. Every method that writes identifies the drive
/// again directly before.
/// </summary>
public interface IDriveHost : IAsyncDisposable
{
    Task<IReadOnlyList<DriveCheck>> FindDrivesAsync(Operation operation);

    /// <summary>Checks one drive, for example the one that appeared for a network connection.</summary>
    Task<DriveCheck> CheckDriveAsync(string path, Operation operation);

    Task<ApaTable> ReadTableAsync(Ps2Drive drive, Operation operation);

    /// <summary>Files in the header of a partition.</summary>
    Task<IReadOnlyList<HeaderFile>> ReadHeaderAsync(Ps2Drive drive, long partitionStart, Operation operation);

    /// <summary>Runs one command of hdl_dump in a folder. Errors of the program end as <see cref="UserException"/>.</summary>
    /// <param name="link">A file that appears in the folder as "image" with its extension, for paths hdl_dump cannot read. Null for none.</param>
    Task<ToolRun> HdlDumpAsync(Ps2Drive drive, HdlCommand command, IReadOnlyList<string> arguments, string folder, string? link, Operation operation);

    /// <summary>Runs commands of pfsshell and returns what it printed. The first error stops.</summary>
    /// <param name="folder">Folder on the computer for transfers.</param>
    Task<string> PfsShellAsync(Ps2Drive drive, IReadOnlyList<ShellStep> steps, string folder, Operation operation);

    Task RenameAsync(Ps2Drive drive, string partition, string newName, Operation operation);

    /// <summary>Changes the title inside of a game partition.</summary>
    Task SetGameTitleAsync(Ps2Drive drive, string partition, string title, Operation operation);

    Task<NetworkState> ReadNetworkAsync(Operation operation);

    Task<NetworkMapping> ConnectNetworkAsync(string host, Operation operation);

    /// <summary>Writes everything that is still waiting and disconnects.</summary>
    Task DisconnectNetworkAsync(NetworkMapping mapping, Operation operation);

    Task InstallNetworkDriverAsync(Operation operation);

    /// <summary>Shows a partition as drive or folder. It can be read and written there until it is closed.</summary>
    Task MountAsync(Ps2Drive drive, string partition, string target, Operation operation);

    Task UnmountAsync(string target, Operation operation);
}
