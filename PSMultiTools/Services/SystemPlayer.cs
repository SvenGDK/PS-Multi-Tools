using System.Globalization;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Services;

/// <summary>
/// Plays sounds with a program of the system when VLC cannot be loaded as a library. FreeBSD has VLC only for its own programs, so the
/// Linux layer never finds it there.
/// </summary>
internal sealed class SystemPlayer
{
    /// <summary>Programs in the order of preference with their arguments for a file and a volume from 0 to 100.</summary>
    private static readonly (string Name, Func<string, int, string[]> Arguments)[] Programs =
    [
        ("mpv", (file, volume) => ["--no-config", "--no-video", "--no-terminal", $"--volume={volume}", "--", file]),
        ("ffplay", (file, volume) => ["-nodisp", "-autoexit", "-loglevel", "error", "-volume", $"{volume}", file]),
        ("cvlc", (file, _) => ["--play-and-exit", "--no-video", "--quiet", file]),
        // Only FreeBSD has the sound system OSS, to which ffmpeg writes without a window or another program.
        ("ffmpeg", (file, volume) => ["-nostdin", "-loglevel", "error", "-i", file, "-vn", "-af", string.Create(CultureInfo.InvariantCulture, $"volume={volume / 100.0:0.##}"), "-f", "oss", "/dev/dsp"]),
    ];

    private readonly ExternalTool program;
    private readonly Func<string, int, string[]> arguments;
    private CancellationTokenSource? playing;

    private SystemPlayer(ExternalTool program, Func<string, int, string[]> arguments) => (this.program, this.arguments) = (program, arguments);

    public string Name => program.Name;

    /// <summary>The first installed program, or null.</summary>
    public static SystemPlayer? Find()
    {
        foreach (var (name, arguments) in Programs)
            if ((name != "ffmpeg" || FreeBsd.IsHost) && ExternalTool.OnSystem(name) is { } program) return new SystemPlayer(program, arguments);
        return null;
    }

    /// <summary>Plays a file to its end or until <see cref="Stop"/>. Fails with a message when the program reports an error.</summary>
    public async Task PlayAsync(string file, int volume)
    {
        Stop();
        var stop = playing = new CancellationTokenSource();
        try
        {
            var run = await program.RunAsync(arguments(file, volume), new Operation(token: stop.Token), new ToolRunOptions { LogOutput = false }).ConfigureAwait(false);
            if (!run.Succeeded) throw new UserException(T($"{Name} reports: {run.LastLine}"));
        }
        catch (OperationCanceledException) when (stop.IsCancellationRequested) { /* Another sound was started, or the user has stopped it. */ }
    }

    public void Stop()
    {
        playing?.Cancel();
        playing = null;
    }
}
