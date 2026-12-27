using System.ComponentModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Ps2;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>Converts cheats between PNACH files of PCSX2 and RAW codes, while typing.</summary>
public sealed partial class PnachTool : ToolViewModel
{
    private const long LargestFile = 4 << 20;
    private static readonly FileType Pnach = new(Mark("PNACH cheats"), "*.pnach");
    private static readonly FileType Raw = new(Mark("RAW codes"), "*.cht", "*.raw", "*.txt");
    private static readonly FileType GameImages = new(Mark("PS2 disc images"), "*.iso", "*.cso", "*.zso", "*.cue", "*.bin");
    private string sourceName = "";
    private string gameId = "";
    private uint? gameCrc;

    public PnachTool()
    {
        Direction = Directions[0];
        Letters = LetterChoices[0];
    }

    public IReadOnlyList<Choice> Directions { get; } = [new(T("PNACH to RAW"), true), new(T("RAW to PNACH"), false)];

    public IReadOnlyList<Choice> LetterChoices { get; } =
    [
        new(T("Letters as they are"), CodeLetters.Unchanged),
        new(T("Lowercase letters"), CodeLetters.Lower),
        new(T("Uppercase letters"), CodeLetters.Upper),
    ];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsToRaw), nameof(SourceTitle), nameof(ResultTitle), nameof(TargetName))]
    public partial Choice Direction { get; set; }

    [ObservableProperty]
    public partial Choice Letters { get; set; }

    [ObservableProperty]
    public partial bool SkipTitle { get; set; }

    [ObservableProperty]
    public partial bool SkipBlankLines { get; set; }

    /// <summary>Names between RAW codes become "[Name]", which PCSX2 2.x shows as switches.</summary>
    [ObservableProperty]
    public partial bool NamesAsGroups { get; set; } = true;

    [ObservableProperty]
    public partial string GameTitle { get; set; } = "";

    [ObservableProperty]
    public partial string Source { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasConverted))]
    public partial string Converted { get; private set; } = "";

    [ObservableProperty]
    public partial string CountText { get; private set; } = "";

    public bool IsToRaw => Direction.Value is true;

    public bool HasConverted => Converted.Length > 0;

    public string SourceTitle => IsToRaw ? "PNACH" : T("RAW codes");

    public string ResultTitle => IsToRaw ? T("RAW codes") : "PNACH";

    /// <summary>Name for saving. The programs find their cheats by the id of the game, PCSX2 also needs the CRC of its program.</summary>
    public string TargetName
    {
        get
        {
            if (IsToRaw) return gameId.Length > 0 ? DiscIds.ToBootName(gameId) + ".cht" : (sourceName.Length > 0 ? sourceName : "cheats") + ".cht";
            return gameCrc is { } crc ? CheatCodes.PnachName(gameId, crc) : (sourceName.Length > 0 ? sourceName : "cheats") + ".pnach";
        }
    }

    public override void UseFiles(IReadOnlyList<string> files) => _ = OpenAsync(files[0]);

    protected override void OnPropertyChanged(PropertyChangedEventArgs e)
    {
        base.OnPropertyChanged(e);
        if (e.PropertyName is nameof(Source) or nameof(Direction) or nameof(Letters) or nameof(SkipTitle) or nameof(SkipBlankLines) or nameof(NamesAsGroups) or nameof(GameTitle)) Convert();
    }

    private void Convert()
    {
        if (Direction is null || Letters is null) return;
        var letters = (CodeLetters)Letters.Value!;
        if (Source.Trim().Length == 0) Converted = "";
        else if (IsToRaw) Converted = CheatCodes.ToRaw(Source, SkipTitle, SkipBlankLines, letters);
        else Converted = CheatCodes.ToPnach(Source, GameTitle, NamesAsGroups, SkipBlankLines, letters);
        int count = CheatCodes.Count(Converted);
        CountText = Converted.Length == 0 ? "" : count == 0 ? T("No codes found") : T(count, $"{count} code", $"{count} codes");
    }

    [RelayCommand]
    private async Task OpenFileAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("Open cheats"), "ps2.cheats", IsToRaw ? [Pnach, Raw] : [Raw, Pnach]) is { } path) await OpenAsync(path);
    }

    /// <summary>Opens a file and selects the direction that fits its content.</summary>
    private async Task OpenAsync(string path)
    {
        Result = null;
        try
        {
            string name = Path.GetFileName(path);
            if (ByteSize.OfFile(path) > LargestFile) throw new UserException(T($"{name} is too large for a file with cheats."));
            string text = await Task.Run(() => CheatCodes.Read(path));
            if (text.Contains('\0')) throw new UserException(T($"{name} is not a text file."));
            sourceName = Path.GetFileNameWithoutExtension(path);
            (gameId, gameCrc) = (DiscIds.Normalize(sourceName) ?? "", null);
            if (CheatCodes.Count(text) > 0) Direction = Directions[CheatCodes.IsPnach(text) ? 0 : 1];
            Source = text;
            OnPropertyChanged(nameof(TargetName));
        }
        catch (Exception ex) { ShowError(ex); }
    }

    /// <summary>Reads id and CRC from a disc image, so the file gets the name that the emulator looks for.</summary>
    [RelayCommand]
    private async Task ReadGameAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("Choose the disc image of the game"), "ps2.images", GameImages) is not { } path) return;
        Result = null;
        try
        {
            (gameId, gameCrc) = await Task.Run(() => Ps2Elf.OfDisc(path));
            OnPropertyChanged(nameof(TargetName));
        }
        catch (Exception ex) { ShowError(ex); }
    }

    [RelayCommand]
    private async Task CopyAsync()
    {
        if (HasConverted && await SystemClipboard.SetTextAsync(Converted)) AppHost.Toasts.Success(T("Copied to the clipboard."));
    }

    [RelayCommand]
    private async Task SaveAsync()
    {
        if (!HasConverted) return;
        Result = null;
        try
        {
            if (await AppHost.Files.SaveFileAsync(IsToRaw ? T("Save RAW codes") : T("Save PNACH file"), "ps2.cheats", TargetName, IsToRaw ? Raw : Pnach) is not { } path) return;
            string text = Converted;
            await Task.Run(() => OutputFile.WriteAllText(path, text));
            Result = new ToolResult(T($"{Path.GetFileName(path)} was saved.")) { OutputPath = path };
        }
        catch (Exception ex) { ShowError(ex); }
    }
}
