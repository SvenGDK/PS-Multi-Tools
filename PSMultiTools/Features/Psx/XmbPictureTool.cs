using Avalonia.Media;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx.Xmb;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Psx;

/// <summary>Changes the colors of graphics for the menu.</summary>
public sealed partial class XmbPictureTool : ToolViewModel
{
    private static readonly FileType Save = new(Mark("PNG picture"), "*.png"), SaveJpg = new(Mark("JPG picture"), "*.jpg"), SaveBmp = new(Mark("BMP picture"), "*.bmp");
    private PictureEditor? editor;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasPicture))]
    [NotifyCanExecuteChangedFor(nameof(SaveAsCommand), nameof(ReplaceColorCommand), nameof(ShiftColorsCommand), nameof(SaveCommand))]
    public partial Bitmap? Picture { get; private set; }

    public bool HasPicture => Picture is not null;

    [ObservableProperty]
    public partial string FilePath { get; private set; } = "";

    [ObservableProperty]
    public partial string State { get; private set; } = "";

    public bool HasChanges => editor?.IsChanged == true;

    public override bool HasUnsavedChanges => HasChanges;

    /// <summary>1 shows every pixel in its real size, 0 fits the picture into the page.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(ZoomText), nameof(ViewWidth), nameof(ViewHeight))]
    public partial double Zoom { get; set; } = 1;

    public string ZoomText => $"{Zoom * 100:0} %";

    public double ViewWidth => (editor?.Width ?? 0) * Zoom;

    public double ViewHeight => (editor?.Height ?? 0) * Zoom;

    // --- Colors ---

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(OldBrush), nameof(OldText))]
    public partial Rgba OldColor { get; private set; } = new(255, 255, 255, 255);

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(NewBrush), nameof(NewText))]
    public partial Rgba NewColor { get; private set; } = new(47, 125, 246, 255);

    public IBrush OldBrush => BrushOf(OldColor);

    public IBrush NewBrush => BrushOf(NewColor);

    public string OldText => OldColor.ToString();

    public string NewText => NewColor.ToString();

    /// <summary>A click on the picture sets the new color instead of the old one.</summary>
    [ObservableProperty]
    public partial bool PicksNewColor { get; set; }

    /// <summary>0 changes only exactly this color, higher values also similar ones.</summary>
    [ObservableProperty]
    public partial double Tolerance { get; set; } = 24;

    public override void UseFiles(IReadOnlyList<string> files) => _ = LoadAsync(files[0]);

    [RelayCommand]
    private async Task OpenAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("Open a picture"), "psx.graphics", ProjectTool.PictureFiles) is { } path) await LoadAsync(path);
    }

    public async Task LoadAsync(string path)
    {
        if (HasChanges && !await AppHost.Dialogs.ConfirmAsync(T("Unsaved changes"), T($"The changes to {Path.GetFileName(FilePath)} are not saved."), T("Discard changes"), dangerous: true)) return;
        try
        {
            editor = await Task.Run(() => PictureEditor.Load(File.ReadAllBytes(path)));
            Result = null;
            FilePath = path;
            Show("");
            Zoom = Math.Max(editor.Width, editor.Height) <= 64 ? 4 : 1;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException) { ShowError(ex); }
    }

    /// <summary>Takes the color of a pixel.</summary>
    public void Pick(int x, int y)
    {
        if (editor is null) return;
        if (PicksNewColor) NewColor = editor.ColorAt(x, y);
        else OldColor = editor.ColorAt(x, y);
    }

    [RelayCommand]
    private async Task ChooseOldColorAsync() => OldColor = await AppHost.Dialogs.ShowAsync(new ColorDialog(OldColor) { Title = T("Color to replace") }) ?? OldColor;

    [RelayCommand]
    private async Task ChooseNewColorAsync() => NewColor = await AppHost.Dialogs.ShowAsync(new ColorDialog(NewColor) { Title = T("New color") }) ?? NewColor;

    [RelayCommand]
    private void SwapColors() => (OldColor, NewColor) = (NewColor, OldColor);

    /// <summary>Changes one color and similar ones.</summary>
    [RelayCommand(CanExecute = nameof(HasPicture))]
    private Task ReplaceColorAsync() => ChangeAsync(e => e.ReplaceColor(OldColor, NewColor, (int)Tolerance), T("No pixel has this color. Pick it from the picture or raise the tolerance."));

    /// <summary>Moves every color of the picture by the difference of the two colors.</summary>
    [RelayCommand(CanExecute = nameof(HasPicture))]
    private Task ShiftColorsAsync() => ChangeAsync(e => e.ShiftColors(OldColor, NewColor), T("Both colors are the same, so nothing changes."));

    private bool CanUndo => editor?.CanUndo == true;

    [RelayCommand(CanExecute = nameof(CanUndo))]
    private void Undo()
    {
        editor!.Undo();
        Show("");
    }

    private bool CanRedo => editor?.CanRedo == true;

    [RelayCommand(CanExecute = nameof(CanRedo))]
    private void Redo()
    {
        editor!.Redo();
        Show("");
    }

    private bool CanSave => HasPicture && FileNames.HasExtension(FilePath, ".png", ".jpg", ".jpeg", ".bmp");

    /// <summary>Writes the picture to its file. The original stays beside it as .bak.</summary>
    [RelayCommand(CanExecute = nameof(CanSave))]
    private async Task SaveAsync()
    {
        if (editor is not { } current) return;
        try
        {
            string backup = FilePath + ".bak";
            if (!File.Exists(backup)) File.Copy(FilePath, backup);
            await Task.Run(() => current.Save(FilePath));
            AppHost.Toasts.Success(T($"{Path.GetFileName(FilePath)} was saved. The original is {Path.GetFileName(backup)}."));
            Show("");
            XmbFiles.NotifyChanged(FilePath);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException) { ShowError(ex); }
    }

    [RelayCommand(CanExecute = nameof(HasPicture))]
    private async Task SaveAsAsync()
    {
        if (editor is not { } current || await AppHost.Files.SaveFileAsync(T("Save picture"), "psx.graphics", Path.GetFileNameWithoutExtension(FilePath), Save, SaveJpg, SaveBmp) is not { } path) return;
        try
        {
            await Task.Run(() => current.Save(path));
            FilePath = path;
            Show("");
            AppHost.Toasts.Success(T($"{Path.GetFileName(path)} was saved."), new ToastAction(T("Open folder"), () => SystemOpen.Reveal(path)));
            XmbFiles.NotifyChanged(path);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException) { ShowError(ex); }
    }

    private async Task ChangeAsync(Func<PictureEditor, int> change, string nothing)
    {
        if (editor is not { } current) return;
        if (OldColor == NewColor) { State = T("Both colors are the same, so nothing changes."); return; }
        int count = await Task.Run(() => change(current));
        Show(count == 0 ? nothing : T(count, $"{count:N0} pixel was changed.", $"{count:N0} pixels were changed."));
    }

    private void Show(string text)
    {
        if (editor is null) return;
        Picture = new Bitmap(new MemoryStream(editor.ToPng()));
        State = string.Join("  ", new[] { T($"{editor.Width} x {editor.Height} pixels"), HasChanges ? T("not saved") : "", text }.Where(t => t.Length > 0));
        OnPropertyChanged(nameof(HasChanges));
        OnPropertyChanged(nameof(ViewWidth));
        OnPropertyChanged(nameof(ViewHeight));
        UndoCommand.NotifyCanExecuteChanged();
        RedoCommand.NotifyCanExecuteChanged();
        SaveCommand.NotifyCanExecuteChanged();
    }

    private static SolidColorBrush BrushOf(Rgba color) => new(Color.FromArgb(color.A, color.R, color.G, color.B));
}

/// <summary>Free choice of a color with transparency.</summary>
public sealed partial class ColorDialog : DialogViewModel<Rgba?>
{
    public ColorDialog(Rgba start)
    {
        Width = 400;
        Color = Color.FromArgb(start.A, start.R, start.G, start.B);
    }

    [ObservableProperty]
    public partial Color Color { get; set; }

    [RelayCommand]
    private void Apply() => Close(new Rgba(Color.R, Color.G, Color.B, Color.A));
}
