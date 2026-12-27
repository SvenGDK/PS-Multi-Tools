using PSMultiTools.Core.Classics;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Classics;

/// <summary>The fields for the games of one console. The page shows one of the forms at a time.</summary>
internal abstract class ClassicForm
{
    private int reading;
    private int showing;
    private string foundTitle = "", foundId = "";

    protected ClassicForm(ClassicConsole console)
    {
        Console = console;
        string empty = console == ClassicConsole.Psp ? T("Picture of the disc") : T("Picture of the emulator");
        (Icon, Background) = (new PictureField(T("Icon"), 512, 512, empty), new PictureField(T("Background"), 1920, 1080, empty));
        PictureFit.Changed += choice => { if (choice?.Value is PictureMode mode) (Icon.Mode, Background.Mode) = (mode, mode); };
        Emulator.Changed += choice =>
        {
            if (choice?.Value is not ClassicEmulator emulator) return;
            EmulatorChanged(emulator);
            _ = ShowEmulatorPicturesAsync(emulator);
        };
    }

    public ClassicConsole Console { get; }

    public TextField Title { get; } = new(T("Title")) { IsRequired = true, Validate = ClassicProject.CheckTitle };

    public TextField Id { get; } = new(T("Title ID")) { IsRequired = true, IsCode = true, MaxLength = 9, Placeholder = "SLUS20002", Validate = id => ClassicProject.CheckTitleId(id.ToUpperInvariant()) };

    /// <summary>Shown when the disc does not tell which game it is.</summary>
    protected NoteField IdNote { get; } = new(T("No title ID was found on the disc. Enter a title and a title ID of your own, for example TEST00001."), NoteKind.Warning) { IsVisible = false };

    public PictureField Icon { get; }

    public PictureField Background { get; }

    protected ChoiceField PictureFit { get; } = new(T("Pictures with other proportions"), [new(T("Crop"), PictureMode.Fill), new(T("Fit with borders"), PictureMode.Fit), new(T("Stretch"), PictureMode.Stretch)]) { AsButtons = true };

    /// <summary>Only visible when there is something to choose.</summary>
    public ChoiceField Emulator { get; } = new(T("Version"), []);

    public IReadOnlyList<FormSection> Sections { get; protected init; } = [];

    /// <summary>Disc images in their order.</summary>
    public abstract IReadOnlyList<string> Discs { get; }

    /// <summary>What the first disc told, or null.</summary>
    protected ClassicGame? Game { get; private set; }

    /// <summary>Replaces the discs, for example after files were dropped on the page.</summary>
    public abstract void UseDiscs(IReadOnlyList<string> files);

    /// <summary>Takes over all values. Runs on a worker thread because it reads files.</summary>
    public abstract ClassicProject CreateProject(ClassicEmulator emulator);

    public string TitleId => Id.Value.ToUpperInvariant();

    public string GameId => Game?.Id ?? "";

    /// <summary>Reads the first disc and fills in what it tells. Values the user has typed stay.</summary>
    protected async Task ReadGameAsync()
    {
        int version = ++reading;
        ClassicGame? game = null;
        string? problem = null;
        if (Discs is [var first, ..])
        {
            try { game = await Task.Run(() => ClassicGame.Read(Console, first)); }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { problem = UserException.Describe(ex); }
        }
        if (version != reading) return;
        Game = game;
        ShowProblem(problem);
        IdNote.IsVisible = game is not null && game.TitleId.Length == 0;
        if (Title.Value.Length == 0 || Title.Value == foundTitle) Title.Text = foundTitle = game?.Title ?? "";
        if (Id.Value.Length == 0 || Id.Value == foundId) Id.Text = foundId = game?.TitleId ?? "";
        (Icon.Found, Background.Found) = (game?.Icon, game?.Background);
        await GameChangedAsync(game);
    }

    /// <summary>Shows below the disc field why the image cannot be used.</summary>
    protected abstract void ShowProblem(string? text);

    /// <summary>Called after the first disc was read, with null when there is none.</summary>
    protected virtual Task GameChangedAsync(ClassicGame? game) => Task.CompletedTask;

    /// <summary>Called when another emulator is selected.</summary>
    protected virtual void EmulatorChanged(ClassicEmulator emulator) { }

    /// <summary>The PSP emulator comes with the pictures of another game, so these are not shown.</summary>
    private async Task ShowEmulatorPicturesAsync(ClassicEmulator emulator)
    {
        if (Console == ClassicConsole.Psp) return;
        int version = ++showing;
        var (icon, background) = await Task.Run(() => (emulator.ReadPicture("icon0.png"), emulator.ReadPicture("pic1.png")));
        if (version == showing) (Icon.Fallback, Background.Fallback) = (icon, background);
    }

    protected FormSection GameSection(params Field[] discs) => new(T("Game"), [.. discs, IdNote, new FieldRow(Title, Id) { MinWidth = 300 }]);

    protected FormSection PictureSection() => new(T("Pictures"), [new FieldRow(Icon, Background) { MinWidth = 330 }, PictureFit]);

    protected static string ReadText(FileField field) => field.IsEmpty ? "" : File.ReadAllText(field.Value);

    protected static byte[]? ReadBytes(FileField field) => field.IsEmpty ? null : File.ReadAllBytes(field.Value);
}
