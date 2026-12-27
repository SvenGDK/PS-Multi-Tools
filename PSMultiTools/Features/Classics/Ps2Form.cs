using System.Text;
using PSMultiTools.Core.Classics;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Services;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Classics;

/// <summary>Fields for PS2 games.</summary>
internal sealed class Ps2Form : ClassicForm
{
    private readonly FileListField discs = new(T("Discs"), new FileType(T("PS2 discs"), "*.iso", "*.cso", "*.zso", "*.cue", "*.bin")) { IsRequired = true, CanSort = true, MaxFiles = ClassicProject.MaxDiscs(ClassicConsole.Ps2), DialogKey = "classics.ps2", Help = T("Up to five discs in the right order. Compressed images are unpacked.") };
    private readonly ChoiceField upscaling = new(T("Upscaling"), UpscalingChoices(withPoint: true));
    private readonly ChoiceField uprender = new(T("Uprender"), [new(T("None"), "none"), new("2x2", "2x2")], 1);
    private readonly ChoiceField display = new(T("Display mode"), [new(T("Normal"), "normal"), new(T("Full"), "full"), new("4:3", "4:3"), new("16:9", "16:9")]);
    private readonly ChoiceField multitap = new(T("Multitap"), [new(T("Off"), 0), new(T("Port 1"), 1), new(T("Port 2"), 2), new(T("Port 1 and 2"), 3)]);
    private readonly CheckField fixGraphics = new(T("Fix graphics"), true), speed = new(T("Improve speed")), mtvu = new(T("Disable MTVU")), vif1 = new(T("Disable instant VIF1 transfer")), restart = new(T("Restart on disc change"));
    private readonly CheckField databaseOptions = new(T("Options from the database")), databaseScript = new(T("Lua script from the database")), ps3Settings = new(T("Settings of the PS3 emulator")), widescreen = new(T("Widescreen patch"));
    private readonly NoteField databaseNote = new("");
    private readonly FileField config = new(T("Custom configuration (TXT)"), new FileType(T("Text files"), "*.txt", "*.conf")) { DialogKey = "classics.config", Help = T("Its lines are added at the end of config-emu-ps4.txt.") };
    private readonly FileField script = new(T("Custom Lua script"), new FileType(T("Lua scripts"), "*.lua")) { DialogKey = "classics.config" };
    private readonly FileField card = new(T("Memory card"), new FileType(T("PS2 memory cards"), "*.ps2", "*.vm2", "*.bin", "*.mc2")) { DialogKey = "classics.card", Help = T("An 8 MB card with your saved games. Both memory cards of the game start with this content.") };
    private Ps2GameConfig found = Ps2GameConfig.None;

    public Ps2Form() : base(ClassicConsole.Ps2)
    {
        Sections =
        [
            GameSection(discs),
            PictureSection(),
            new(T("Emulator"), [new FieldRow(Emulator, upscaling, uprender, display, multitap), new FieldRow(fixGraphics, speed, mtvu, vif1, restart) { MinWidth = 200 }]),
            new(T("Settings for this game"), [databaseNote, new FieldRow(databaseOptions, databaseScript, ps3Settings, widescreen) { MinWidth = 200 }, new FieldRow(config, script) { MinWidth = 340 }, card]),
        ];
        discs.Changed += () => _ = ReadGameAsync();
        config.Changed += _ => ShowDatabase();
        script.Changed += _ => ShowDatabase();
        ShowDatabase();
    }

    public override IReadOnlyList<string> Discs => discs.Files;

    public override void UseDiscs(IReadOnlyList<string> files)
    {
        discs.Files.Clear();
        discs.Add(files);
    }

    public override ClassicProject CreateProject(ClassicEmulator emulator)
    {
        int ports = multitap.ValueAs<int>();
        return new ClassicProject
        {
            Emulator = emulator, Title = Title.Value, TitleId = TitleId, GameId = GameId, Discs = [.. Discs], Icon = Icon.Picture, Background = Background.Picture, PictureMode = PictureFit.ValueAs<PictureMode>(),
            Script = ReadBytes(script) ?? (Uses(databaseScript) && found.Script is { } lua ? Encoding.UTF8.GetBytes(lua) : null),
            Ps3Settings = Uses(ps3Settings) ? found.Ps3Settings : null, Widescreen = Uses(widescreen) ? found.Widescreen : null, MemoryCard = card.IsEmpty ? null : Ps2MemoryCard.Load(card.Value),
            Ps2 = new Ps2Settings
            {
                Upscaling = upscaling.ValueAs<string>(), Uprender = uprender.ValueAs<string>(), DisplayMode = display.ValueAs<string>(), MultitapPort1 = (ports & 1) != 0, MultitapPort2 = (ports & 2) != 0,
                FixGraphics = fixGraphics.IsChecked, ImproveSpeed = speed.IsChecked, DisableMtvu = mtvu.IsChecked, DisableInstantVif1 = vif1.IsChecked, RestartOnDiscChange = restart.IsEnabled && restart.IsChecked,
                UserConfig = ReadText(config), DatabaseConfig = Uses(databaseOptions) ? found.Options ?? "" : "",
            },
        };

        static bool Uses(CheckField field) => field.IsVisible && field.IsEnabled && field.IsChecked;
    }

    protected override void ShowProblem(string? text) => discs.Error = text;

    protected override async Task GameChangedAsync(ClassicGame? game)
    {
        found = game is null ? Ps2GameConfig.None : await Task.Run(() => Ps2Configs.Find(game.BootName, game.Crc));
        if (game != Game) return;
        foreach (var field in new[] { databaseOptions, databaseScript, ps3Settings, widescreen }) field.IsChecked = true;
        ShowDatabase();
    }

    protected override void EmulatorChanged(ClassicEmulator emulator)
    {
        upscaling.Reset(UpscalingChoices(emulator.Name == ClassicEmulator.JakName));
        restart.IsEnabled = emulator.Knows("--switch-disc-reset");
        restart.Help = restart.IsEnabled ? null : T($"{emulator.Name} has no such option.");
    }

    /// <summary>Entries of the database are only offered when there are some. Own files replace them.</summary>
    private void ShowDatabase()
    {
        (databaseOptions.IsVisible, databaseScript.IsVisible, ps3Settings.IsVisible, widescreen.IsVisible) = (found.Options is not null, found.Script is not null, found.Ps3Settings is not null, found.Widescreen is not null);
        (databaseOptions.IsEnabled, databaseScript.IsEnabled) = (config.IsEmpty, script.IsEmpty);
        var missing = Ps2Configs.MissingFiles;
        databaseNote.Text = missing.Count > 0 ? T($"The database with settings for single games is incomplete. Put {ListOf(missing)} into {Ps2Configs.Folder}.")
            : Game is null ? T("Choose a disc to see whether the database has settings for the game.")
            : found.IsEmpty ? T("The database has no settings for this game.") : T("The database has settings for this game.");
    }

    private static Choice[] UpscalingChoices(bool withPoint)
        => [new(T("None"), "none"), new("GPU", "gpu"), new(T("Edge smooth"), "edgesmooth"), new(T("Smooth"), "smooth"), new(T("Motion"), "motion"), .. withPoint ? [new Choice(T("Point"), "point")] : Array.Empty<Choice>()];
}
