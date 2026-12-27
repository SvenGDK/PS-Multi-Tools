using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Dialogs;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>What a new memory card image is made for.</summary>
/// <param name="Megabytes">Size of the card.</param>
/// <param name="Extension">Extension of the file, which also tells the program.</param>
public sealed record NewCard(int Megabytes, string Extension)
{
    public bool WithEcc => Core.MemoryCards.CardImage.WantsEcc(Extension) != false;
}

/// <summary>Asks for the kind and the size of a new memory card image.</summary>
public sealed partial class NewCardDialog : DialogViewModel<NewCard>
{
    public NewCardDialog()
    {
        Title = T("New memory card image");
        Kind = Kinds[0];
        Size = Sizes[0];
    }

    public IReadOnlyList<Choice> Kinds { get; } = [new(T("PCSX2 (.ps2)"), ".ps2"), new(T("PS2 games on the PS3 (.vm2)"), ".vm2"), new(T("Open PS2 Loader (.bin)"), ".bin")];

    public IReadOnlyList<Choice> Sizes { get; } = [new(T("8 MB, works with all games"), 8), new(T("16 MB"), 16), new(T("32 MB"), 32), new(T("64 MB"), 64)];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanChooseSize))]
    public partial Choice Kind { get; set; }

    [ObservableProperty]
    public partial Choice Size { get; set; }

    /// <summary>The PS3 accepts only 8 MB.</summary>
    public bool CanChooseSize => Kind.Value is not ".vm2";

    [RelayCommand]
    private void Confirm() => Close(new NewCard(CanChooseSize ? (int)Size.Value! : 8, (string)Kind.Value!));
}
