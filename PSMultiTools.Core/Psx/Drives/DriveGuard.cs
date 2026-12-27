using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>
/// Recognizes PS2 drives and makes sure that nothing is ever written to another one. Every function that writes calls
/// <see cref="Require"/> directly before it starts.
/// </summary>
public static class DriveGuard
{
    /// <summary>Looks at every drive that does not belong to the running system.</summary>
    public static IReadOnlyList<DriveCheck> CheckAll(IDriveSystem system, Operation operation)
    {
        var results = new List<DriveCheck>();
        var drives = system.List();
        for (int i = 0; i < drives.Count; i++)
        {
            operation.Report(i, drives.Count, T($"Checking {drives[i].Name}"));
            results.Add(Check(system, drives[i]));
        }
        return results;
    }

    public static DriveCheck Check(IDriveSystem system, PhysicalDrive drive)
    {
        if (drive.BlockedReason is { } reason) return new DriveCheck(drive, DriveFormat.Blocked, reason, null);
        try
        {
            using var raw = system.Open(drive, writable: false);
            var header = ApaHeader.Read(raw, 0);
            if (!header.HasMagic) return new DriveCheck(drive, DriveFormat.Other, T("Not formatted by a PS2 or PSX."), null);
            if (!header.IsChecksumRight || !header.IsMaster) return new DriveCheck(drive, DriveFormat.DamagedPs2, T("PS2 drive with a damaged first sector. It cannot be used."), null);
            return new DriveCheck(drive, DriveFormat.Ps2, T("PS2 drive"), new Ps2Drive(drive, header.Mark));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            AppLog.Error($"{drive.Path} could not be read", ex);
            return new DriveCheck(drive, DriveFormat.Unreadable, UserException.Describe(ex), null);
        }
    }

    /// <summary>
    /// Identifies the chosen drive again: same device, model, serial number and size, no use by the running system, correct first
    /// sector and the same formatting. Any difference stops the operation.
    /// </summary>
    public static void Require(IDriveSystem system, Ps2Drive chosen)
    {
        var now = system.Find(chosen.Device.Path) ?? throw new UserException(T($"The drive is gone: {chosen.Label}. Nothing was written. Connect it again."));
        if (!now.IsSameDevice(chosen.Device)) throw new UserException(T($"There is now a different drive in place of the chosen one. Chosen: {chosen.Label}. Found: {now.Label}. Nothing was written. Choose the drive again."));
        var check = Check(system, now);
        if (check.Drive is null) throw new UserException(T($"{chosen.Label} cannot be written. {check.Text} Nothing was written."));
        if (check.Drive.Mark != chosen.Mark) throw new UserException(T($"{chosen.Label} was formatted again or is another drive of the same model. Nothing was written. Choose the drive again."));
    }
}
