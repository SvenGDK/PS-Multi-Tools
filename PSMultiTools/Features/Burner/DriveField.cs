using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Burning;
using PSMultiTools.Core.Common;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Burner;

/// <summary>Chooses a disc drive and shows the disc in it.</summary>
public sealed partial class DriveField(IDiscBurner burner, Func<Task> erase) : Field(T("Disc drive"))
{
    /// <summary>Counts the readings. An answer that comes after a newer reading was started is ignored.</summary>
    private int reading;
    private bool isListing;
    private long imageSize;

    public ObservableCollection<DiscDrive> Drives { get; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasDrive))]
    [NotifyCanExecuteChangedFor(nameof(EjectCommand))]
    public partial DiscDrive? Selected { get; set; }

    public bool HasDrive => Selected is not null;

    /// <summary>The disc as it was read last. Null while it is read and after an error.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanErase), nameof(HasSpeeds))]
    public partial DiscMedia? Media { get; private set; }

    /// <summary>What is in the drive or what the page is waiting for.</summary>
    [ObservableProperty]
    public partial string Status { get; private set; } = "";

    /// <summary>Why nothing can be burned.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasProblem))]
    public partial string? Problem { get; private set; }

    public bool HasProblem => Problem is not null;

    /// <summary>The disc can be burned, but something is lost.</summary>
    [ObservableProperty]
    public partial bool HasContent { get; private set; }

    public bool CanErase => Media is { IsPresent: true, IsRewritable: true, IsBlank: false };

    public bool HasSpeeds => Media is { Speeds.Count: > 0 };

    public ObservableCollection<WriteSpeed> Speeds { get; } = [WriteSpeed.Fastest];

    [ObservableProperty]
    public partial WriteSpeed? Speed { get; set; } = WriteSpeed.Fastest;

    /// <summary>Size of the chosen image, so the page can say at once that it does not fit.</summary>
    public long ImageSize
    {
        get => imageSize;
        set { imageSize = value; ShowProblem(); }
    }

    public override string? Check() => HasDrive ? null : T("Connect a disc drive and search again.");

    /// <summary>Lists the drives and reads the disc in the chosen one.</summary>
    [RelayCommand]
    public async Task ReadDrivesAsync()
    {
        int number = Begin(T("Searching for disc drives"));
        Error = null;
        try
        {
            var found = await burner.ListDrivesAsync(CancellationToken.None);
            if (number != reading) return;
            string? before = Selected?.Id;
            isListing = true;
            Drives.Clear();
            foreach (var drive in found) Drives.Add(drive);
            Selected = Drives.FirstOrDefault(d => d.Id == before) ?? Drives.FirstOrDefault();
            isListing = false;
        }
        catch (Exception ex) { if (number == reading) Fail(ex); return; }
        if (HasDrive) await ReadDiscAsync();
        else Status = T("No disc drive was found");
    }

    /// <summary>Reads the disc again. Returns null when that failed, <see cref="Problem"/> has the reason then.</summary>
    public async Task<DiscMedia?> ReadDiscAsync()
    {
        if (Selected is not { } drive) return null;
        int number = Begin(T("Reading the disc"));
        try
        {
            var media = await burner.ReadMediaAsync(drive, CancellationToken.None);
            if (number != reading) return null;
            Show(media);
            return media;
        }
        catch (Exception ex) { if (number == reading) Fail(ex); return null; }
    }

    [RelayCommand(CanExecute = nameof(HasDrive))]
    private async Task EjectAsync()
    {
        if (Selected is not { } drive) return;
        int number = Begin(T("Opening the tray"));
        try
        {
            await burner.EjectAsync(drive, CancellationToken.None);
            // Reading again could close the drive.
            if (number == reading) Show(DiscMedia.None);
        }
        catch (Exception ex) { if (number == reading) Fail(ex); }
    }

    [RelayCommand]
    private Task EraseAsync() => erase();

    /// <summary>Shows a disc without reading it, for example after the drive was opened.</summary>
    public void Show(DiscMedia media)
    {
        string? before = Speed?.Value;
        if (!media.Speeds.Select(s => s.Value).SequenceEqual(Speeds.Skip(1).Select(s => s.Value)))
        {
            Speeds.Clear();
            Speeds.Add(WriteSpeed.Fastest);
            foreach (var speed in media.Speeds) Speeds.Add(speed);
        }
        Speed = Speeds.FirstOrDefault(s => s.Value == before) ?? Speeds[0];
        Media = media;
        Status = media.Describe();
        ShowProblem();
    }

    partial void OnSelectedChanged(DiscDrive? value)
    {
        if (!isListing && value is not null) _ = ReadDiscAsync();
    }

    private int Begin(string text)
    {
        (Media, Status, Problem, HasContent) = (null, text, null, false);
        return ++reading;
    }

    private void Fail(Exception error)
    {
        AppLog.Error("Disc drive", error);
        isListing = false;
        (Media, Status, Problem) = (null, T("The disc cannot be read"), UserException.Describe(error));
    }

    private void ShowProblem()
    {
        if (Media is null) return;
        Problem = Media.IsPresent ? DiscBurner.CheckDisc(ImageSize, Media) : null;
        HasContent = Problem is null && Media is { IsPresent: true, IsBlank: false };
    }
}
