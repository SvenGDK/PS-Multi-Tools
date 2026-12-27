using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Emulators;

/// <summary>The emulators of one console.</summary>
public sealed record EmulatorGroup(ConsoleInfo Console, IReadOnlyList<EmulatorRow> Rows);

/// <summary>An emulator on the page with its state.</summary>
public sealed partial class EmulatorRow(Emulator emulator, EmulatorsTool page) : ObservableObject
{
    public Emulator Emulator => emulator;

    /// <summary>Path of the program, or what to do when there is none.</summary>
    [ObservableProperty]
    public partial string Location { get; private set; } = "";

    [ObservableProperty]
    public partial bool IsAvailable { get; private set; }

    /// <summary>True when the program was chosen here and not only found.</summary>
    [ObservableProperty]
    public partial bool IsChosen { get; private set; }

    /// <summary>True when this one starts the backups and there is another one that could.</summary>
    [ObservableProperty]
    public partial bool IsInUse { get; private set; }

    [ObservableProperty]
    public partial bool CanUse { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasBios))]
    public partial string? Bios { get; private set; }

    public bool HasBios => Bios is not null;

    internal void Refresh()
    {
        string? program = emulator.Program;
        IsAvailable = program is not null;
        IsChosen = AppHost.Settings.Emulators.ContainsKey(emulator.Name);
        Location = program ?? Sentences(emulator.Description, T("Not found on this computer."));
        bool several = Emulator.For(emulator.Console).Count(e => e.IsAvailable) > 1;
        IsInUse = several && Emulator.InUse(emulator.Console) == emulator;
        CanUse = several && IsAvailable && !IsInUse;
        if (!IsAvailable || emulator.Needs != EmulatorNeeds.Bios) { Bios = null; return; }
        string folder = EmulatorLauncher.BiosFolder(emulator);
        int count = EmulatorFolders.BiosFiles(folder, emulator.Console).Count;
        Bios = count == 0 ? T($"No BIOS file in {folder}") : T(count, $"{count} BIOS file in {folder}", $"{count} BIOS files in {folder}");
    }

    [RelayCommand]
    private Task ChooseAsync() => page.RunAsync(async () =>
    {
        if (await AppHost.Files.OpenFileAsync(T($"Program file of {emulator.Name}"), "emulators", OperatingSystem.IsWindows() ? new FileType(T("Programs"), "*.exe") : FileType.Any) is not { } path) return;
        if (Emulator.ProgramFile(path) is null) throw new UserException(T($"{Path.GetFileName(path)} is not a program."));
        emulator.Choose(path);
    });

    [RelayCommand]
    private Task StartAsync() => page.RunAsync(() => { EmulatorLauncher.Open(emulator); return Task.CompletedTask; });

    [RelayCommand]
    private void OpenPage() => SystemOpen.Url(emulator.Page);

    [RelayCommand]
    private Task UseAsync() => page.RunAsync(() => { emulator.Use(); return Task.CompletedTask; });

    [RelayCommand]
    private Task ForgetAsync() => page.RunAsync(() => { emulator.Forget(); return Task.CompletedTask; });

    [RelayCommand]
    private Task AddBiosAsync() => page.RunAsync(() => EmulatorLauncher.AddBiosAsync(emulator));
}

/// <summary>Programs that play backups on the computer.</summary>
public sealed class EmulatorsTool : ToolViewModel
{
    public EmulatorsTool()
        => Groups = [.. Emulator.All.GroupBy(e => e.Console).Select(g => new EmulatorGroup(ConsoleInfo.Of(g.Key), [.. g.Where(IsForThisSystem).Select(e => new EmulatorRow(e, this))]))];

    public IReadOnlyList<EmulatorGroup> Groups { get; }

    public override void OnShown() => Refresh();

    /// <summary>Runs an action of a row, shows its error on the page and reads the state again.</summary>
    internal async Task RunAsync(Func<Task> action)
    {
        Result = null;
        try { await action(); }
        catch (Exception ex) { ShowError(ex); }
        Refresh();
    }

    private void Refresh()
    {
        foreach (var row in Groups.SelectMany(g => g.Rows)) row.Refresh();
    }

    private static bool IsForThisSystem(Emulator emulator) => OperatingSystem.IsWindows() || (OperatingSystem.IsMacOS() ? emulator.MacApp is not null : emulator.LinuxPrograms.Length > 0);

    internal static ConsoleId[] Consoles { get; } = [.. Emulator.All.Select(e => e.Console).Distinct()];
}
