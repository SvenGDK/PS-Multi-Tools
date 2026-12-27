using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Drives;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps4;

/// <summary>Writes a disk image (.img or .iso) to a USB drive and compares the drive with the image afterwards. Replaces dd.</summary>
public sealed partial class DriveWriterTool : ToolViewModel
{
    private readonly IDriveAccess? access = DriveAccess.Current;

    public DriveWriterTool()
    {
        ImageSections = [new FormSection(null, [Image])];
        _ = RefreshAsync();
    }

    public FileField Image { get; } = new(T("Image file"), new FileType(T("Disk images"), "*.img", "*.iso"), FileType.Any) { IsRequired = true, DialogKey = "drive.image" };

    /// <summary>The image field, drawn by FormSections.</summary>
    public IReadOnlyList<FormSection> ImageSections { get; }

    public ObservableCollection<UsbDrive> Drives { get; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasDrive))]
    public partial UsbDrive? SelectedDrive { get; set; }

    public bool HasDrive => SelectedDrive is not null;

    [ObservableProperty]
    public partial bool IsScanning { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasNoDrives))]
    public partial bool Scanned { get; private set; }

    public bool HasNoDrives => Scanned && Drives.Count == 0;

    public bool IsSupported => access is not null;

    /// <summary>Hard disks and SSDs at a USB port are not listed on purpose, so they cannot be erased by mistake.</summary>
    public string Note => IsSupported
        ? T("Only removable USB drives are listed. USB hard disks and SSDs, internal drives and the drive of the running system are left out. All data on the chosen drive will be erased.")
        : T("Writing to drives is not supported on this operating system.");

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (files.FirstOrDefault(File.Exists) is { } path && FileNames.HasExtension(path, ".img", ".iso")) Image.TryDrop(path);
    }

    [RelayCommand]
    private async Task RefreshAsync()
    {
        if (access is null || IsScanning) return;
        IsScanning = true;
        try
        {
            string? before = SelectedDrive?.Identity;
            var drives = await access.ListAsync(CancellationToken.None);
            Drives.Clear();
            foreach (var drive in drives) Drives.Add(drive);
            // Never chosen for the user, because the drive is erased.
            SelectedDrive = drives.FirstOrDefault(d => d.Identity == before);
            Scanned = true;
        }
        catch (Exception ex)
        {
            Core.App.AppLog.Error("The drives could not be listed", ex);
            Result = new ToolResult(UserException.Describe(ex)) { IsError = true };
        }
        finally { IsScanning = false; }
    }

    [RelayCommand]
    private async Task WriteAsync()
    {
        Image.Error = Image.Check();
        if (access is null || Image.Error is not null) return;
        if (SelectedDrive is not { } drive) { Result = new ToolResult(T("Choose a USB drive.")) { IsError = true }; return; }
        if (DriveWriter.FindProblem(Image.Value, drive) is { } problem) { Result = new ToolResult(problem) { IsError = true }; return; }

        string? rights = access.HasRights ? null : OperatingSystem.IsWindows() ? T("Windows will ask for administrator rights when writing starts.") : T("You will be asked for your password when writing starts.");
        if (!await AppHost.Dialogs.ConfirmAsync(T("Erase the drive and write the image"),
            Sentences(T($"Everything on {drive.Description} will be erased and replaced by {Path.GetFileName(Image.Value)} ({ByteSize.Format(ByteSize.OfFile(Image.Value))})."), rights, T("This cannot be undone.")),
            T("Erase and write"), dangerous: true)) return;

        await RunJobAsync(T("Writing to the drive"), async operation =>
        {
            await DriveHelper.WriteAsync(Image.Value, drive, access, operation);
            return new ToolResult(T($"{Path.GetFileName(Image.Value)} was written to {drive.Name} and checked."));
        });
        await RefreshAsync();
    }
}
