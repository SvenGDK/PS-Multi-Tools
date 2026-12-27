using System.Reflection;
using System.Runtime.InteropServices;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using LibVLCSharp.Shared;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Services;

/// <summary>
/// Plays the music of games. VLC does the decoding and is loaded when the first sound starts.
/// Without VLC (possible on Linux, always on FreeBSD) another player of the system is used, and without one there is only no sound.
/// </summary>
public sealed partial class SoundPlayer : ObservableObject, IDisposable
{
    private readonly Lock gate = new();
    private LibVLC? vlc;
    private MediaPlayer? player;
    private SystemPlayer? substitute;
    private bool unavailable;

    /// <summary>Set by tests, so they make no noise.</summary>
    internal static bool IsSilent { get; set; }

    /// <summary>File or game that is playing, or null.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsPlaying))]
    public partial string? Current { get; private set; }

    public bool IsPlaying => Current is not null;

    /// <summary>What the user can do when VLC is missing.</summary>
    internal static string MissingText => FreeBsd.IsHost ? T("Sound needs the package \"ffmpeg\" or \"mpv\". Videos cannot be played inside of the program on FreeBSD.")
        : OperatingSystem.IsLinux() ? T("Sound and video need VLC. Install the package \"vlc\" of your distribution.") : T("Sound and video are not available. The VLC files are missing.");

    /// <summary>Loads VLC. Returns null when it is not installed.</summary>
    public LibVLC? Library
    {
        get
        {
            lock (gate)
            {
                if (vlc is not null || unavailable) return vlc;
                if (FreeBsd.IsHost) { unavailable = true; return null; }
                try
                {
                    if (OperatingSystem.IsLinux()) NativeLibrary.SetDllImportResolver(typeof(LibVLC).Assembly, FindOnLinux);
                    LibVLCSharp.Shared.Core.Initialize();
                    vlc = new LibVLC(["--no-video-title-show", "--no-osd", "--no-spu", "--no-metadata-network-access", "--quiet", .. IsSilent ? (string[])["--aout=adummy"] : []]);
                }
                catch (Exception ex) when (ex is VLCException or DllNotFoundException or BadImageFormatException or TypeInitializationException)
                {
                    unavailable = true;
                    AppLog.Error("VLC could not be loaded", ex);
                }
                return vlc;
            }
        }
    }

    /// <summary>Only the packages for developers have files without a version number, such as libvlc.so. Users have libvlc.so.5.</summary>
    private static nint FindOnLinux(string name, Assembly assembly, DllImportSearchPath? path)
    {
        string? installed = name switch { "libvlc" => "libvlc.so.5", "libX11" => "libX11.so.6", _ => null };
        return installed is not null && NativeLibrary.TryLoad(installed, assembly, path, out nint library) ? library : 0;
    }

    /// <summary>Plays a sound file. VLC reads WAV, MP3, ATRAC3, ATRAC3+ and ATRAC9.</summary>
    /// <param name="key">What <see cref="Current"/> shows while it plays, for example the path of the game.</param>
    public async Task PlayAsync(string path, string? key = null)
    {
        Stop();
        try
        {
            if (!File.Exists(path)) throw new FileNotFoundException(null, path);
            if (await Task.Run(() => Library) is not { } library) { PlayWithoutVlc(path, key ?? path); return; }
            var old = player;
            var current = player = new MediaPlayer(library) { Volume = AppHost.Settings.SoundVolume };
            if (old is not null) _ = Task.Run(old.Dispose);
            current.EndReached += (_, _) => Dispatcher.UIThread.Post(() => { if (ReferenceEquals(player, current)) Current = null; });
            using var media = new Media(library, path);
            Current = key ?? path;
            current.Play(media);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException)
        {
            AppLog.Error($"{path} could not be played", ex);
            AppHost.Toasts.Error(T($"The sound could not be played. {UserException.Describe(ex)}"));
        }
    }

    /// <summary>Starts another player and returns at once, as VLC does.</summary>
    private async void PlayWithoutVlc(string path, string key)
    {
        if (IsSilent) return;
        if ((substitute ??= SystemPlayer.Find()) is not { } program) { AppHost.Toasts.Error(MissingText); return; }
        Current = key;
        try { await program.PlayAsync(path, AppHost.Settings.SoundVolume); }
        catch (Exception ex)
        {
            AppLog.Error($"{path} could not be played with {program.Name}", ex);
            AppHost.Toasts.Error(T($"The sound could not be played. {UserException.Describe(ex)}"));
        }
        if (Current == key) Current = null;
    }

    /// <summary>Plays a sound that was read from a package.</summary>
    public async Task PlayAsync(byte[] data, string extension, string key)
    {
        string file = Path.Combine(AppPaths.CacheFolder("Sound"), $"{Checksums.Crc32(data):x8}{extension}");
        if (!File.Exists(file)) await Task.Run(() => OutputFile.WriteAllBytes(file, data));
        await PlayAsync(file, key);
    }

    public void Stop()
    {
        Current = null;
        substitute?.Stop();
        if (player is { } running) Task.Run(running.Stop);
    }

    public void Dispose()
    {
        substitute?.Stop();
        player?.Stop();
        player?.Dispose();
        vlc?.Dispose();
    }
}
