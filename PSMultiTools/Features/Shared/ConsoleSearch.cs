using System.Collections.ObjectModel;
using Avalonia.Media.Imaging;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Dialogs;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Shared;

/// <summary>A console in the list of the search.</summary>
public sealed partial class FoundLine(FoundConsole found) : ObservableObject
{
    private readonly ConsoleInfo? console = found.Console is { } id ? ConsoleInfo.Of(id) : null;

    public FoundConsole Found => found;

    public Bitmap? Picture => console?.Picture;

    public bool HasPicture => console is not null;

    /// <summary>The name that the user gave the console, or its type.</summary>
    public string Title => found.Name.Length > 0 ? found.Name : console?.Name ?? T("Unknown device");

    /// <summary>Address, type, version and what answers on the console.</summary>
    public string Details => ListOf([found.Address, console is not null && console.Name != Title ? console.Name : null, found.Version.Length > 0 ? T($"System software {found.Version}") : null, found.IsStandby ? T("Rest mode") : null, .. found.Services]);

    /// <summary>True when the address is in the settings already.</summary>
    public bool IsSaved => ConsoleSearch.Connected.Any(c => ConsoleAddressPrompt.SettingsOf(c).Host == found.Address && (found.Console ?? c) == c);

    public void Refresh() => OnPropertyChanged(string.Empty);
}

/// <summary>Looks for consoles in the network and keeps the list for a page or a dialog.</summary>
public sealed partial class ConsoleSearch : ObservableObject
{
    private CancellationTokenSource? running;

    /// <summary>The consoles that have an address in the settings.</summary>
    public static IReadOnlyList<ConsoleId> Connected { get; } = [ConsoleId.PS5, ConsoleId.PS4, ConsoleId.PS3];

    public ObservableCollection<FoundLine> Lines { get; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Status), nameof(ButtonLabel))]
    public partial bool IsRunning { get; private set; }

    /// <summary>0 to 100.</summary>
    [ObservableProperty]
    public partial double Percent { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Status), nameof(ButtonLabel))]
    public partial bool HasRun { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Status))]
    private partial string? Error { get; set; }

    public string Status => IsRunning ? T("Searching your network. This takes a few seconds.")
        : Error ?? (!HasRun ? T("This device and the consoles have to use the same network.")
        : Lines.Count == 0 ? T("No console has answered. Turn the console on, start its FTP server or etaHEN, GoldHEN or webMAN MOD, and check that this device and the console use the same network.")
        : T(Lines.Count, $"{Lines.Count} device found", $"{Lines.Count} devices found"));

    public string ButtonLabel => IsRunning ? T("Stop") : HasRun ? T("Search again") : T("Search");

    /// <summary>Starts a search, or ends the one that is running.</summary>
    [RelayCommand(AllowConcurrentExecutions = true)]
    public async Task ToggleAsync()
    {
        if (IsRunning) { Stop(); return; }
        using var stop = running = new CancellationTokenSource();
        Lines.Clear();
        (Error, Percent, IsRunning) = (null, 0, true);
        try
        {
            var progress = new Progress<JobProgress>(p => { if (p.Fraction is { } fraction) Percent = fraction * 100; });
            var found = await Task.Run(() => new ConsoleFinder().FindAsync(new Operation(progress, null, stop.Token), list => Dispatcher.UIThread.Post(() => { if (running == stop) Show(list); })), stop.Token);
            Show(found);
        }
        catch (OperationCanceledException) { /* The list keeps what was found so far. */ }
        catch (Exception ex)
        {
            AppLog.Error("The search for consoles failed", ex);
            Error = UserException.Describe(ex);
        }
        finally
        {
            running = null;
            (IsRunning, HasRun) = (false, true);
        }
    }

    public void Stop() => running?.Cancel();

    /// <summary>Lines of consoles that have not changed stay, so the selection does not jump.</summary>
    private void Show(IReadOnlyList<FoundConsole> found)
    {
        for (int i = 0; i < found.Count; i++)
        {
            if (i < Lines.Count && Lines[i].Found == found[i]) continue;
            if (i < Lines.Count) Lines[i] = new FoundLine(found[i]);
            else Lines.Add(new FoundLine(found[i]));
        }
        while (Lines.Count > found.Count) Lines.RemoveAt(Lines.Count - 1);
        OnPropertyChanged(nameof(Status));
    }
}

/// <summary>Searches for consoles and returns the chosen one.</summary>
/// <param name="consoles">The ones that the page works with. Others are listed, too, but the user cannot choose them.</param>
public sealed partial class ConsoleSearchDialog(IReadOnlyList<ConsoleId> consoles) : DialogViewModel<FoundConsole>
{
    public ConsoleSearch Search { get; } = new();

    /// <summary>Not every console says what it is, so the user can also choose an unknown device.</summary>
    private bool Fits(FoundLine? line) => line?.Found.Console is not { } console || consoles.Contains(console);

    [RelayCommand(CanExecute = nameof(Fits))]
    private void Choose(FoundLine line)
    {
        Search.Stop();
        Close(line.Found);
    }

    public override void Dismiss()
    {
        Search.Stop();
        base.Dismiss();
    }

    /// <summary>Shows the dialog and searches at once. Null when the user closes it.</summary>
    /// <param name="consoles">The ones that the page works with.</param>
    public static async Task<FoundConsole?> AskAsync(IReadOnlyList<ConsoleId> consoles)
    {
        var dialog = new ConsoleSearchDialog(consoles) { Title = T("Find consoles"), Width = 520 };
        _ = dialog.Search.ToggleAsync();
        return await AppHost.Dialogs.ShowAsync(dialog);
    }
}
