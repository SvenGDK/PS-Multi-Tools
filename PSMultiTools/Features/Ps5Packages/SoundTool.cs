using System.Globalization;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Sound;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Converts AT9 sounds into WAV and, with the at9tool of the user, WAV into AT9.</summary>
public sealed class SoundTool : FormTool
{
    private enum Loop { None, Whole, Part }

    private readonly FileField source = new(T("AT9 or WAV file"), new FileType(T("Sounds"), "*.at9", "*.wav")) { IsRequired = true, DialogKey = "sound" };
    private readonly InfoField info = new(T("Format")) { IsVisible = false };
    private readonly ButtonField play;
    private readonly SaveField target = new(T("New file"), new FileType(T("WAV files"), "*.wav"), new FileType(T("AT9 files"), "*.at9")) { DialogKey = "sound" };
    private readonly ChoiceField format = new(T("Sample format"), [new(T("16-bit"), WaveFormat.Pcm16), new(T("24-bit"), WaveFormat.Pcm24), new(T("32-bit float"), WaveFormat.Float32)])
    {
        AsButtons = true,
    };
    private readonly ChoiceField bitrate = new(T("Bit rate"),
    [
        new(T("Default for the number of channels"), (0, false)), new(T("1 channel: 72 kbit/s"), (72, false)), new(T("2 channels: 144 kbit/s"), (144, false)),
        new(T("4.0 channels: 240 kbit/s"), (240, false)),
        new(T("5.1 channels: 300 kbit/s"), (300, false)), new(T("7.1 channels: 420 kbit/s"), (420, false)), new(T("Vibration, 1 channel: 24 kbit/s"), (24, true)),
        new(T("Vibration, 2 channels: 48 kbit/s"), (48, true)),
    ]);
    private readonly ChoiceField rate = new(T("Sampling rate"), [new(T("Default (48000 Hz)"), 0), new(T("12000 Hz"), 12000), new(T("24000 Hz"), 24000), new(T("48000 Hz"), 48000)]);
    private readonly ChoiceField loop = new(T("Repeat"), [new(T("Play once"), Loop.None), new(T("Repeat the whole sound"), Loop.Whole), new(T("Repeat a part"), Loop.Part)])
    {
        AsButtons = true,
    };
    private readonly NumberField loopStart = new(T("First sample of the repeated part"), 0, int.MaxValue, 0) { IsVisible = false, Increment = 48000 };
    private readonly NumberField loopEnd = new(T("Last sample of the repeated part"), 0, int.MaxValue, 0) { IsVisible = false, Increment = 48000 };
    private readonly OwnedProgram encoder = new("at9tool.exe",
        T("Only at9tool can create AT9 files. It belongs to the PS4 and PS5 development tools and is not part of PS Multi Tools."));
    private readonly FormSection wave;
    private readonly FormSection atrac;
    private bool toAtrac;

    public SoundTool()
    {
        RunLabel = T("Convert");
        play = new ButtonField(T("Play"), "Icon.Play", PlayAsync) { IsVisible = false };
        AddSection(null, source, info, play, target);
        wave = AddSection(T("WAV file"), format);
        atrac = AddSection(T("AT9 file"), bitrate, rate, loop, loopStart, loopEnd, encoder.Field);
        Sections.Remove(atrac);
        source.Changed += ShowFile;
        loop.Changed += choice => loopStart.IsVisible = loopEnd.IsVisible = choice?.Value is Loop.Part;
        ShowFile("");
    }

    protected override string JobTitle => toAtrac ? T("Creating the AT9 file") : T("Creating the WAV file");

    public override void UseFiles(IReadOnlyList<string> files) => source.TryDrop(files[0]);

    public override void OnShown()
    {
        base.OnShown();
        AppHost.Sound.PropertyChanged += OnSoundChanged;
        ShowPlaying();
    }

    public override void OnHidden()
    {
        base.OnHidden();
        AppHost.Sound.PropertyChanged -= OnSoundChanged;
        if (AppHost.Sound.Current == source.Value) AppHost.Sound.Stop();
    }

    protected override async Task<string?> ValidateAsync()
    {
        var sound = SoundInfo.Read(source.Value);
        toAtrac = !sound.IsAtrac9;
        if (toAtrac && bitrate.ValueAs<(int, bool IsVibration)>().IsVibration && sound.Channels > 2) return T("Vibration has one or two channels.");
        if (toAtrac && loop.ValueAs<Loop>() == Loop.Part && (loopStart.Value > loopEnd.Value || loopEnd.Value >= sound.Samples))
            return T($"The repeated part has to be inside of the sound. The last sample is {sound.Samples - 1}.");
        string path = Target;
        if (string.Equals(Path.GetFullPath(path), Path.GetFullPath(source.Value), StringComparison.OrdinalIgnoreCase)) return T("Choose another name for the new file.");
        return File.Exists(path) && !await AppHost.Dialogs.ConfirmAsync(T("Replace the file?"), T($"{Path.GetFileName(path)} is already in {Path.GetDirectoryName(path)}."),
            T("Replace")) ? "" : null;
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        string path = Target;
        if (toAtrac) await EncodeAsync(path, operation);
        else Atrac9File.Open(source.Value).SaveWave(path, format.ValueAs<WaveFormat>(), operation);
        operation.Log(SoundInfo.Read(path).ToString());
        return new ToolResult(T($"{Path.GetFileName(path)} was saved.")) { OutputPath = path, Actions = [new ResultAction(T("Play"), () => _ = AppHost.Sound.PlayAsync(path))] };
    }

    private string Target => target.IsEmpty ? Path.ChangeExtension(source.Value, toAtrac ? ".at9" : ".wav") : target.Value;

    private async Task EncodeAsync(string path, Operation operation)
    {
        var (kilobits, isVibration) = bitrate.ValueAs<(int, bool)>();
        var arguments = new List<string> { "-e" };
        if (kilobits > 0) arguments.AddRange(["-br", kilobits.ToString(CultureInfo.InvariantCulture)]);
        if (isVibration) arguments.Add("-vib");
        if (rate.ValueAs<int>() is > 0 and var hertz) arguments.AddRange(["-fs", hertz.ToString(CultureInfo.InvariantCulture)]);
        if (loop.ValueAs<Loop>() == Loop.Whole) arguments.Add("-wholeloop");
        else if (loop.ValueAs<Loop>() == Loop.Part)
            arguments.AddRange(["-loop", loopStart.Value.ToString(CultureInfo.InvariantCulture), loopEnd.Value.ToString(CultureInfo.InvariantCulture)]);

        // The encoder leaves an empty file behind when it stops, so it gets a name of its own.
        string part = Path.Combine(Path.GetDirectoryName(Path.GetFullPath(path))!, $".{Guid.NewGuid():N}.at9");
        Folders.Create(Path.GetDirectoryName(part)!);
        try
        {
            var run = await encoder.RunAsync([.. arguments, OwnedProgram.PathFor(source.Value), OwnedProgram.PathFor(part)], operation);
            if (!run.Succeeded || !File.Exists(part) || ByteSize.OfFile(part) == 0)
                throw new UserException(run.Output.Contains("bitrate", StringComparison.OrdinalIgnoreCase)
                    ? T("at9tool does not support this bit rate for the channels and the sampling rate of the sound.") : T($"at9tool could not convert the file. {run.LastLine}"));
            File.Move(part, path, overwrite: true);
        }
        finally { File.Delete(part); }
    }

    private void ShowFile(string path)
    {
        info.IsVisible = play.IsVisible = false;
        if (File.Exists(path))
        {
            try
            {
                var sound = SoundInfo.Read(path);
                (info.Text, info.IsVisible, play.IsVisible) = (sound.ToString(), true, true);
                toAtrac = !sound.IsAtrac9;
                loopEnd.Number = Math.Clamp(sound.Samples - 1, 0, int.MaxValue);
            }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { source.Error = UserException.Describe(ex); }
        }
        else toAtrac = false;
        Sections[1] = toAtrac ? atrac : wave;
        target.Path = "";
        target.Help = toAtrac ? T("Empty: next to the WAV file, with the extension .at9.") : T("Empty: next to the AT9 file, with the extension .wav.");
        ShowPlaying();
    }

    private async Task PlayAsync()
    {
        if (AppHost.Sound.Current == source.Value) AppHost.Sound.Stop();
        else await AppHost.Sound.PlayAsync(source.Value);
    }

    private void OnSoundChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e) => ShowPlaying();

    private void ShowPlaying() => play.Label = AppHost.Sound.Current == source.Value && !source.IsEmpty ? T("Stop") : T("Play");
}
