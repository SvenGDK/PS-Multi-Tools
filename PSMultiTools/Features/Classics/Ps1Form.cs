using System.Globalization;
using PSMultiTools.Core.Classics;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Services;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Classics;

/// <summary>Fields for PS1 games.</summary>
internal sealed class Ps1Form : ClassicForm
{
    private readonly FileListField discs = new(T("Discs"), new FileType(T("PS1 discs"), "*.cue", "*.bin", "*.img")) { IsRequired = true, CanSort = true, MaxFiles = ClassicProject.MaxDiscs(ClassicConsole.Ps1), DialogKey = "classics.ps1", Help = T("CUE sheets or BIN files, up to four discs in the right order. Discs with one file per track work too.") };
    private readonly ChoiceField scale = new(T("Resolution"), [new(T("Original"), 1), new("2x", 2), new("4x", 4), new("6x", 6)], 1);
    private readonly TextField libCrypt = new(T("LibCrypt value")) { IsCode = true, MaxLength = 4, Placeholder = T("Not needed"), Help = T("Only for some European games. Known values are filled in."), Validate = text => GameTitles.ParseLibCrypt(text) is null ? T("Enter four hexadecimal digits with exactly eight set bits.") : null };
    private readonly CheckField skipLogo = new(T("Skip boot logo")), analog = new(T("Emulate analog sticks")), sixtyHertz = new(T("Force 60 Hz")), guncon = new(T("Guncon support"));
    private readonly FileField config = new(T("Custom configuration (TXT)"), new FileType(T("Text files"), "*.txt", "*.conf")) { DialogKey = "classics.config", Help = T("Its lines are added at the end of config-title.txt.") };
    private readonly FileField script = new(T("Lua script"), new FileType(T("Lua scripts"), "*.lua")) { DialogKey = "classics.config" };
    private string foundValue = "";

    public Ps1Form() : base(ClassicConsole.Ps1)
    {
        Sections =
        [
            GameSection(discs),
            PictureSection(),
            new(T("Emulator"), [Emulator, new FieldRow(scale, libCrypt), new FieldRow(skipLogo, analog, sixtyHertz, guncon) { MinWidth = 180 }, new FieldRow(config, script) { MinWidth = 340 }]),
        ];
        discs.Changed += () => _ = ReadGameAsync();
    }

    public override IReadOnlyList<string> Discs => discs.Files;

    public override void UseDiscs(IReadOnlyList<string> files)
    {
        discs.Files.Clear();
        // A dropped folder content often has the sheet and all its track files.
        var sheets = files.Where(f => f.EndsWith(".cue", StringComparison.OrdinalIgnoreCase)).ToList();
        discs.Add(sheets.Count > 0 ? sheets : files);
    }

    public override ClassicProject CreateProject(ClassicEmulator emulator) => new()
    {
        Emulator = emulator, Title = Title.Value, TitleId = TitleId, GameId = GameId, Discs = [.. Discs], Icon = Icon.Picture, Background = Background.Picture, PictureMode = PictureFit.ValueAs<PictureMode>(), Script = ReadBytes(script),
        Ps1 = new Ps1Settings
        {
            Scale = scale.ValueAs<int>(), SkipBootLogo = skipLogo.IsChecked, EmulateAnalogSticks = analog.IsChecked, Force60Hz = sixtyHertz.IsChecked, Guncon = guncon.IsChecked,
            LibCrypt = GameTitles.ParseLibCrypt(libCrypt.Value), UserConfig = ReadText(config),
        },
    };

    protected override void ShowProblem(string? text) => discs.Error = text;

    protected override Task GameChangedAsync(ClassicGame? game)
    {
        if (libCrypt.Value.Length == 0 || libCrypt.Value == foundValue) libCrypt.Text = foundValue = game?.LibCrypt?.ToString("X4", CultureInfo.InvariantCulture) ?? "";
        return Task.CompletedTask;
    }
}
