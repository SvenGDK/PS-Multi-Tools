using Avalonia.Threading;
using PSMultiTools.Core.Burning;
using PSMultiTools.Core.Common;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Burner;

/// <summary>Burns ISO images to Blu-ray discs, DVDs and CDs and erases rewritable discs.</summary>
public sealed class BurnTool : FormTool
{
    private static string NotAvailable => T("Discs cannot be burned on this system. This needs Windows, macOS, or Linux with the program xorriso.");
    private const string VerifyKey = "disc.burner.verify", CloseKey = "disc.burner.close", EjectKey = "disc.burner.eject";
    private readonly FileField image = new(T("ISO image"), new FileType(T("Disc images"), "*.iso", "*.img")) { IsRequired = true, DialogKey = "disc.burner" };
    private readonly CheckField verify, close, eject;

    private readonly IDiscBurner? burner;

    // What the user has confirmed.
    private (IDiscBurner Burner, DiscDrive Drive, DiscMedia Media, BurnJob Job) request;

    /// <param name="burner">Null on systems without a burning service.</param>
    public BurnTool(IDiscBurner? burner)
    {
        this.burner = burner;
        RunLabel = T("Burn disc");
        var values = AppHost.Settings.Values;
        bool IsOn(string key) => values.GetValueOrDefault(key) != "off";
        verify = new CheckField(T("Check the disc afterwards"), IsOn(VerifyKey)) { Help = T("Reads the disc again and compares it with the image. This takes about as long as burning.") };
        close = new CheckField(T("Close the disc"), IsOn(CloseKey)) { Help = T("Nothing can be added later. More players and consoles read closed discs.") };
        eject = new CheckField(T("Open the tray when finished"), IsOn(EjectKey));
        if (burner is null)
        {
            AddSection(null, new NoteField(NotAvailable, NoteKind.Warning));
            return;
        }
        Drive = new DriveField(burner, EraseAsync);
        AddSection(null, image);
        AddSection(T("Disc"), Drive);
        AddSection(T("Options"), verify, close, eject);
        image.Changed += ShowImage;
        _ = Drive.ReadDrivesAsync();
    }

    /// <summary>Null on systems without a burning service.</summary>
    internal DriveField? Drive { get; }

    protected override string JobTitle => T("Burn disc", "name of a running job");

    public override void UseFiles(IReadOnlyList<string> files) => image.TryDrop(files[0]);

    protected override async Task<string?> ValidateAsync()
    {
        if (burner is null || Drive is null) return NotAvailable;
        if (DiscBurner.CheckImage(image.Value) is { } wrong)
        {
            image.Error = wrong;
            return "";
        }
        // The disc may have been changed since the page showed it.
        if (await Drive.ReadDiscAsync() is not { } media || Drive.Selected is not { } drive) return Drive.Problem ?? "";
        if (DiscBurner.CheckDisc(ByteSize.OfFile(image.Value), media) is { } problem) return problem;
        request = (burner, drive, media, new BurnJob(image.Value, Drive.Speed ?? WriteSpeed.Fastest, verify.IsChecked, close.IsChecked, eject.IsChecked));
        AppHost.SettingsStore.Update(s =>
        {
            foreach (var (key, field) in new[] { (VerifyKey, verify), (CloseKey, close), (EjectKey, eject) }) s.Values[key] = field.IsChecked ? "on" : "off";
        });
        return media.IsBlank || await AppHost.Dialogs.ConfirmAsync(T("Overwrite the disc"), T($"The {media.Type} disc in {drive.Name} is not empty. Everything on it will be lost."), T("Overwrite"), dangerous: true) ? null : "";
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        var (service, drive, media, job) = request;
        bool isOpen = false;
        try
        {
            await service.BurnAsync(drive, media, job, operation);
            isOpen = job.Eject;
            return new ToolResult(job.Verify ? T("The disc was burned and has the same content as the image.") : T("The disc was burned."));
        }
        catch (OperationCanceledException)
        {
            return new ToolResult(media.IsRewritable ? T("Canceled. The disc may be incomplete. Burn or erase it again.") : T("Canceled. The disc may be incomplete. It can be written only once, so you cannot use it again.")) { IsWarning = true };
        }
        finally { Refresh(isOpen); }
    }

    private async Task EraseAsync()
    {
        if (IsBusy || burner is null || Drive is not { Selected: { } drive, Media: { } media }) return;
        string? choice = await AppHost.Dialogs.ChooseAsync(T("Erase the disc"), T($"Everything on the {media.Type} disc in {drive.Name} will be lost. Erasing it completely overwrites every sector and can take more than an hour."),
            new("cancel", T("Cancel")), new("complete", T("Erase completely"), IsDangerous: true), new("quick", T("Erase quickly"), IsDangerous: true));
        if (choice is not ("complete" or "quick")) return;
        await RunJobAsync(T("Erase disc", "name of a running job"), async operation =>
        {
            try { await burner.EraseAsync(drive, choice == "complete", operation); }
            finally { Refresh(isOpen: false); }
            return new ToolResult(T("The disc was erased."));
        });
    }

    private void ShowImage(string path)
    {
        long size = File.Exists(path) ? ByteSize.OfFile(path) : 0;
        Drive!.ImageSize = size;
        image.Help = size == 0 ? null : DiscBurner.SmallestDisc(size) is { } disc ? T($"{ByteSize.Format(size)}. The smallest disc for it: {disc}.") : T($"{ByteSize.Format(size)}. This is too large for any disc.");
    }

    /// <summary>Shows the new state of the disc. An open drive is not read, because reading could close it.</summary>
    private void Refresh(bool isOpen) => Dispatcher.UIThread.Post(() =>
    {
        if (isOpen) Drive!.Show(DiscMedia.None);
        else _ = Drive!.ReadDiscAsync();
    });
}
