using PSMultiTools.Core.Classics;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Services;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Classics;

/// <summary>Fields for PSP games.</summary>
internal sealed class PspForm : ClassicForm
{
    private readonly FileField disc = new(T("Disc image"), new FileType(T("PSP discs"), "*.iso", "*.cso", "*.zso", "*.dax")) { IsRequired = true, DialogKey = "classics.psp" };
    private readonly CheckField decrypt = new(T("Decrypt EBOOT.BIN"), true) { Help = T("The emulator only starts programs that are not encrypted. Your disc image stays unchanged.") };
    private readonly FileField config = new(T("Custom configuration (TXT)"), new FileType(T("Text files"), "*.txt", "*.conf")) { DialogKey = "classics.config", Help = T("Its lines are added at the end of config-title.txt.") };

    public PspForm() : base(ClassicConsole.Psp)
    {
        Sections = [GameSection(disc), PictureSection(), new(T("Emulator"), [Emulator, decrypt, config])];
        disc.Changed += path => _ = ReadGameAsync();
    }

    public override IReadOnlyList<string> Discs => File.Exists(disc.Value) ? [disc.Value] : [];

    public override void UseDiscs(IReadOnlyList<string> files) => files.Any(disc.TryDrop);

    public override ClassicProject CreateProject(ClassicEmulator emulator) => new()
    {
        Emulator = emulator, Title = Title.Value, TitleId = TitleId, GameId = GameId, Discs = Discs, Icon = Icon.Picture, Background = Background.Picture, PictureMode = PictureFit.ValueAs<PictureMode>(),
        DecryptProgram = decrypt.IsChecked, Psp = new PspSettings { UserConfig = ReadText(config) },
    };

    protected override void ShowProblem(string? text) => disc.Error = text;
}
