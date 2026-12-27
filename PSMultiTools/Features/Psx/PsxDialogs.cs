using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx.Drives;
using PSMultiTools.Dialogs;

namespace PSMultiTools.Features.Psx;

/// <summary>A drive in the list, with the reason why it cannot be used.</summary>
public sealed record DriveRow(DriveCheck Check)
{
    public string Model => Check.Device.Model.Length > 0 ? Check.Device.Model : T("Unknown model");

    public string Details => ListOf([ByteSize.Format(Check.Device.Size), Check.Device.Name, Check.Device.ConnectionText, Check.Device.Serial.Length > 0 ? T($"serial {Check.Device.Serial}") : ""]);

    public string Text => Check.Text;

    public bool CanBeUsed => Check.CanBeUsed;

    public override string ToString() => ListOf([Model, Details]);
}

/// <summary>Lets the user choose the drive of the console. Drives of the computer are listed, but cannot be chosen.</summary>
public sealed partial class DriveChoiceDialog : DialogViewModel<Ps2Drive>
{
    public DriveChoiceDialog(IReadOnlyList<DriveCheck> drives)
    {
        Title = T("Choose the drive of the console");
        Width = 620;
        Drives = [.. drives.OrderByDescending(d => d.CanBeUsed).Select(d => new DriveRow(d))];
        // One PS2 drive is selected already, with several of them the user decides.
        if (drives.Count(d => d.CanBeUsed) == 1) Selected = Drives[0];
    }

    public IReadOnlyList<DriveRow> Drives { get; }

    public bool HasUsable => Drives.Any(d => d.CanBeUsed);

    public string Text => HasUsable ? T("Compare model and size before you continue. Everything you install or delete happens on this drive.")
        : T("None of the drives was formatted by a PS2 or PSX. Check the cable and the power supply of the drive, then search again.");

    [ObservableProperty]
    [NotifyCanExecuteChangedFor(nameof(UseCommand))]
    public partial DriveRow? Selected { get; set; }

    private bool CanUse => Selected?.CanBeUsed == true;

    [RelayCommand(CanExecute = nameof(CanUse))]
    private void Use() => Close(Selected!.Check.Drive!);
}

/// <summary>
/// The question before something is deleted from the drive. It names the drive with model and size. The user has to tick a box or, for
/// partitions that no project has created, type the name.
/// </summary>
public sealed partial class DriveConfirmDialog : DialogViewModel<bool>
{
    public DriveConfirmDialog() => Width = 540;

    public required string Text { get; init; }

    /// <summary>Label of the drive with model, size and name.</summary>
    public required string Drive { get; init; }

    /// <summary>What will be deleted or changed.</summary>
    public required IReadOnlyList<string> Items { get; init; }

    /// <summary>Text of the box to tick.</summary>
    public string Consent { get; init; } = "";

    /// <summary>Text to type instead of a tick.</summary>
    public string? Expected { get; init; }

    public bool HasExpected => Expected is not null;

    public string ExpectedText => T($"Type {Expected} to continue.");

    public required string ConfirmLabel { get; init; }

    [ObservableProperty]
    [NotifyCanExecuteChangedFor(nameof(ConfirmCommand))]
    public partial bool IsTicked { get; set; }

    [ObservableProperty]
    [NotifyCanExecuteChangedFor(nameof(ConfirmCommand))]
    public partial string Typed { get; set; } = "";

    private bool CanConfirm => Expected is null ? IsTicked : Typed.Trim() == Expected;

    [RelayCommand(CanExecute = nameof(CanConfirm))]
    private void Confirm() => Close(true);

    /// <summary>Asks before partitions are deleted. System partitions never get here.</summary>
    public static Task<bool> DeleteAsync(Ps2Drive drive, IReadOnlyList<ApaPartition> partitions)
    {
        bool isKnown = partitions.All(p => p.IsVisible || p.IsHidden);
        return AppHost.Dialogs.ShowAsync(new DriveConfirmDialog
        {
            Title = partitions.Count == 1 ? T("Delete partition") : T("Delete partitions"),
            Text = T("All data in the listed partitions will be lost. This cannot be undone."),
            Drive = drive.Label,
            Items = [.. partitions.Select(p => ListOf([p.Name, ByteSize.Format(p.Size), p.Title]))],
            Consent = partitions.Count == 1 ? T($"Delete this partition from the drive {drive.Label}") : T(partitions.Count, $"Delete this {partitions.Count} partition from the drive {drive.Label}", $"Delete these {partitions.Count} partitions from the drive {drive.Label}"),
            Expected = isKnown ? null : partitions[0].Name,
            ConfirmLabel = T("Delete"),
        });
    }
}

/// <summary>Name and size of a new partition.</summary>
public sealed partial class NewPartitionDialog(ApaTable table) : DialogViewModel<NewPartition>
{
    private const int Step = (int)(ApaTable.Chunk >> 20);

    public string Free => T($"In steps of {Step} MB. The drive has {ByteSize.Format(table.FreeSize)} free.");

    [ObservableProperty]
    public partial string Name { get; set; } = "";

    [ObservableProperty]
    public partial string? NameError { get; private set; }

    public decimal Minimum => Step;

    public decimal Maximum => Math.Max(Step, table.FreeSize >> 20);

    public decimal Increment => Step;

    [ObservableProperty]
    public partial decimal? Size { get; set; } = Step;

    [ObservableProperty]
    public partial string? SizeError { get; private set; }

    partial void OnNameChanged(string value) => NameError = null;

    partial void OnSizeChanged(decimal? value) => SizeError = null;

    [RelayCommand]
    private void Create()
    {
        string name = Name.Trim();
        NameError = PartitionNames.Check(name) ?? (table.Find(name) is not null ? T("There is already a partition with this name.") : null);
        SizeError = Size is not { } size || size < Step || size % Step != 0 ? T($"The size has to be a multiple of {Step} MB.")
            : (long)size << 20 > table.FreeSize ? T("There is not enough free space.") : null;
        if (NameError is null && SizeError is null) Close(new NewPartition(name, (int)Size!.Value));
    }
}

public sealed record NewPartition(string Name, int SizeInMb);

/// <summary>A compatibility mode of Open PS2 Loader.</summary>
public sealed partial class GameMode(int number, string name) : ObservableObject
{
    public int Bit => 1 << (number - 1);

    public string Text => $"{number}  {(name.Length > 0 ? T(name) : T("Not used"))}";

    [ObservableProperty]
    public partial bool IsOn { get; set; }

    /// <summary>All modes with the names Open PS2 Loader shows.</summary>
    public static IReadOnlyList<GameMode> Create(int flags) => [.. new[] { Mark("Accurate reads"), Mark("Synchronous mode"), Mark("Unhook syscalls"), Mark("Skip videos"), Mark("Emulate DVD-DL"), Mark("Disable IGR"), "", "" }.Select((name, i) => new GameMode(i + 1, name) { IsOn = (flags & (1 << i)) != 0 })];

    public static int FlagsOf(IEnumerable<GameMode> modes) => modes.Where(m => m.IsOn).Sum(m => m.Bit);
}

/// <summary>A transfer mode with its name.</summary>
public sealed record DmaMode(string Value)
{
    public static IReadOnlyList<DmaMode> All { get; } = [.. HdlOptions.DmaModes.Select(m => new DmaMode(m))];

    public static DmaMode Of(string value) => All.FirstOrDefault(m => m.Value == value) ?? All[^1];

    public override string ToString() => HdlOptions.DmaName(Value) is var name && Value == HdlOptions.DefaultDma ? T($"{name} (default)") : name;
}

/// <summary>Title, compatibility modes and transfer mode of an installed game.</summary>
public sealed partial class GameSettingsDialog : DialogViewModel<GameSettings>
{
    public GameSettingsDialog(ApaPartition partition, bool hasMenu)
    {
        var game = partition.Game!;
        Title = T("Edit game");
        Width = 520;
        HasMenu = hasMenu;
        GameTitle = game.Title;
        Modes = GameMode.Create(game.Flags);
        Dma = DmaMode.Of(game.DmaText);
        Partition = partition.Name;
    }

    public string Partition { get; }

    /// <summary>The game has a visible partition with an own title.</summary>
    public bool HasMenu { get; }

    [ObservableProperty]
    public partial string GameTitle { get; set; }

    [ObservableProperty]
    public partial string? TitleError { get; private set; }

    [ObservableProperty]
    public partial bool ChangeMenu { get; set; } = true;

    public IReadOnlyList<GameMode> Modes { get; }

    public IReadOnlyList<DmaMode> DmaModes => DmaMode.All;

    [ObservableProperty]
    public partial DmaMode Dma { get; set; }

    partial void OnGameTitleChanged(string value) => TitleError = null;

    [RelayCommand]
    private void Apply()
    {
        string title = GameTitle.Trim();
        TitleError = title.Length == 0 ? T("Enter a title.") : System.Text.Encoding.UTF8.GetByteCount(title) > 64 ? T("The title has room for 64 bytes.") : null;
        if (TitleError is null) Close(new GameSettings(title, GameMode.FlagsOf(Modes), Dma.Value, HasMenu && ChangeMenu));
    }
}

public sealed record GameSettings(string Title, int Flags, string Dma, bool ChangeMenu);
