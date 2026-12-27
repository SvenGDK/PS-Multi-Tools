namespace PSMultiTools.Core.Ps3;

/// <summary>What a command is about. The order is the order on the page.</summary>
public enum WebManTopic
{
    Game,
    Console,
    Install,
    Power,
}

/// <summary>A value the user types for a command.</summary>
/// <param name="Label">Name of the field.</param>
/// <param name="Preset">Text the field starts with.</param>
/// <param name="Kind">What is allowed.</param>
public sealed record WebManInput(string Label, string Preset, WebManInputKind Kind)
{
    public string Label { get => T(field); init; } = Label;
}

public enum WebManInputKind
{
    /// <summary>An address that starts with http:// or https://.</summary>
    WebAddress,

    /// <summary>Like <see cref="WebAddress"/>, for downloads by webMAN MOD, which cuts addresses at "&amp;".</summary>
    DownloadAddress,

    /// <summary>A path on the console that starts with "/".</summary>
    ConsolePath,
}

/// <summary>A command of webMAN MOD that is started with a web request.</summary>
public sealed class WebManCommand
{
    private readonly string label, description;
    private readonly Func<string[], string> path;

    internal WebManCommand(string id, WebManTopic topic, string label, string description, Func<string[], string> path, params WebManInput[] inputs)
        => (Id, Topic, this.label, this.description, this.path, Inputs) = (id, topic, label, description, path, inputs);

    public string Id { get; }

    public WebManTopic Topic { get; }

    /// <summary>Text of the button.</summary>
    public string Label => T(label);

    public string Description => T(description);

    public IReadOnlyList<WebManInput> Inputs { get; }

    /// <summary>Text of the button that sends the values.</summary>
    public string SendLabel { get => T(field); init; } = Mark("Send");

    /// <summary>Question before the command is sent, because the running game ends. Null when none is needed.</summary>
    public string? Question { get => T(field); init; }

    /// <summary>The console switches off or restarts, so it may not answer any more.</summary>
    public bool EndsConnection { get; init; }

    /// <summary>The console answers only when the work is done.</summary>
    public bool TakesLong { get; init; }

    /// <summary>The address behind the host name. The values have to be checked with <see cref="Check"/> before.</summary>
    public string PathFor(params string[] values) => path([.. values.Select(v => v.Trim())]);

    /// <summary>Returns an error text for a value that cannot be sent, or null.</summary>
    public static string? Check(WebManInput input, string value)
    {
        value = value.Trim();
        if (input.Kind is WebManInputKind.WebAddress or WebManInputKind.DownloadAddress)
        {
            if (!Uri.TryCreate(value, UriKind.Absolute, out var uri) || uri.Scheme is not ("http" or "https")) return T("Enter an address that starts with http:// or https://.");
            return input.Kind == WebManInputKind.DownloadAddress && value.Contains('&') ? T("webMAN MOD cuts off addresses at the character &. Use an address without it.") : null;
        }
        return value.Length > 1 && value[0] == '/' && !value.EndsWith('/') ? null : T("Enter a path on the PS3 such as /dev_hdd0/packages.");
    }
}

/// <summary>All commands of webMAN MOD that PS Multi Tools offers.</summary>
public static class WebManCommands
{
    [Text]
    private const string EndsGame = "A running game ends without saving.";

    public static IReadOnlyList<WebManCommand> All { get; } =
    [
        new("play", WebManTopic.Game, Mark("Start the disc"), Mark("Starts the inserted disc or the mounted backup."), _ => "/play.ps3"),
        new("unmount", WebManTopic.Game, Mark("Unmount the backup"), Mark("Takes the mounted backup out of the console."), _ => "/mount.ps3/unmount"),
        new("eject", WebManTopic.Game, Mark("Eject the disc"), Mark("Ejects the disc from the drive."), _ => "/eject.ps3"),
        new("insert", WebManTopic.Game, Mark("Insert the disc"), Mark("Pulls in a disc that is in the slot."), _ => "/insert.ps3"),
        new("exit", WebManTopic.Game, Mark("Exit to XMB"), Mark("Ends the running game and shows the XMB."), _ => "/xmb.ps3$exit") { Question = EndsGame },
        new("reload", WebManTopic.Game, Mark("Restart the game"), Mark("Starts the running game again."), _ => "/xmb.ps3$reloadgame") { Question = EndsGame },
        new("record", WebManTopic.Game, Mark("Record video"), Mark("Starts or stops the recording of a running game."), _ => "/videorec.ps3"),
        new("music", WebManTopic.Game, Mark("Background music"), Mark("Turns music during games on or off."), _ => "/sysbgm.ps3"),

        new("refresh", WebManTopic.Console, Mark("Scan for games"), Mark("Reads all game folders again and updates the list on the XMB."), _ => "/refresh.ps3?xmb") { TakesLong = true },
        new("info", WebManTopic.Console, Mark("System information"), Mark("Shows temperatures, firmware and free space on the TV."), _ => "/popup.ps3"),
        new("browser", WebManTopic.Console, Mark("Open a web page"), Mark("Opens a web page in the browser of the PS3."), v => "/browser.ps3?" + WebManPath.EscapeValue(v[0]),
            new WebManInput(Mark("Web address"), "", WebManInputKind.WebAddress)) { SendLabel = Mark("Open") },

        new("download-package", WebManTopic.Install, Mark("Download a package"), Mark("The PS3 downloads a PKG file to /dev_hdd0/packages."),
            v => "/xmb.ps3/download.ps3?url=" + WebManPath.EscapeValue(v[0]),
            new WebManInput(Mark("Address of the PKG file"), "", WebManInputKind.DownloadAddress)) { SendLabel = Mark("Download") },
        new("download-file", WebManTopic.Install, Mark("Download a file"), Mark("The PS3 downloads a file into a folder. A missing folder is created."),
            v => $"/xmb.ps3/download.ps3?to={WebManPath.EscapeValue(v[1])}&url={WebManPath.EscapeValue(v[0])}",
            new WebManInput(Mark("Address of the file"), "", WebManInputKind.DownloadAddress),
            new WebManInput(Mark("Folder on the PS3"), "/dev_hdd0/packages", WebManInputKind.ConsolePath)) { SendLabel = Mark("Download") },
        new("install-address", WebManTopic.Install, Mark("Download and install"), Mark("The PS3 downloads a PKG file, installs it and deletes the file."),
            v => "/xmb.ps3/install.ps3?url=" + WebManPath.EscapeValue(v[0]),
            new WebManInput(Mark("Address of the PKG file"), "", WebManInputKind.DownloadAddress)) { SendLabel = Mark("Install") },
        new("install-package", WebManTopic.Install, Mark("Install a package"), Mark("Installs a PKG file that is on the PS3 or on a USB drive."),
            v => "/install.ps3" + WebManPath.Escape(v[0]),
            new WebManInput(Mark("Path of the PKG file"), "/dev_hdd0/packages/Homebrew.pkg", WebManInputKind.ConsolePath)) { SendLabel = Mark("Install"), TakesLong = true },
        new("install-theme", WebManTopic.Install, Mark("Install a theme"), Mark("Installs a P3T file that is on the PS3 or on a USB drive."),
            v => "/install.ps3" + WebManPath.Escape(v[0]),
            new WebManInput(Mark("Path of the P3T file"), "/dev_hdd0/Themes/THEME.p3t", WebManInputKind.ConsolePath)) { SendLabel = Mark("Install"), TakesLong = true },

        new("shutdown", WebManTopic.Power, Mark("Shut down"), Mark("Turns the PS3 off."), _ => "/shutdown.ps3") { Question = EndsGame, EndsConnection = true },
        new("restart", WebManTopic.Power, Mark("Restart"), Mark("Restarts the PS3 without a scan for games."), _ => "/restart.ps3") { Question = EndsGame, EndsConnection = true },
        new("restart-scan", WebManTopic.Power, Mark("Restart and scan"), Mark("Restarts the PS3 and lets webMAN MOD scan for games."),
            _ => "/restart.ps3?0") { Question = EndsGame, EndsConnection = true },
        new("restart-version", WebManTopic.Power, Mark("Restart, show version"), Mark("Restarts the PS3 and shows the lowest firmware it can be changed to."),
            _ => "/restart.ps3?min") { Question = EndsGame, EndsConnection = true },
        new("reboot-hard", WebManTopic.Power, Mark("Hard reboot"), Mark("Restarts all parts of the console."), _ => "/reboot.ps3") { Question = EndsGame, EndsConnection = true },
        new("reboot-soft", WebManTopic.Power, Mark("Soft reboot"), Mark("Restarts only the system software."), _ => "/reboot.ps3?soft") { Question = EndsGame, EndsConnection = true },
        new("reboot-quick", WebManTopic.Power, Mark("Quick reboot"), Mark("Loads the system software again without a check of the hardware."),
            _ => "/reboot.ps3?quick") { Question = EndsGame, EndsConnection = true },
        new("reboot-vsh", WebManTopic.Power, Mark("Reboot via XMB"), Mark("Restarts the way the XMB does it."), _ => "/reboot.ps3?vsh") { Question = EndsGame, EndsConnection = true },
    ];

    public static WebManCommand Find(string id) => All.First(c => c.Id == id);

    /// <summary>Mounts a backup. The path is escaped already, see <see cref="WebManPath"/>.</summary>
    public static string Mount(string escapedPath) => "/mount.ps3" + escapedPath;

    /// <summary>Mounts a backup and starts it. Only for backups on the console itself, not for network folders.</summary>
    public static string MountAndPlay(string escapedPath) => "/play.ps3" + escapedPath;

    /// <summary>Starts what is mounted.</summary>
    public const string Play = "/play.ps3";

    /// <summary>Starts an installed game.</summary>
    public static string PlayInstalled(string titleId) => "/play.ps3?" + WebManPath.EscapeValue(titleId);

    public static string InstallPackage(string escapedPath) => "/install.ps3" + escapedPath;
}

/// <summary>Paths of the console in web addresses.</summary>
public static class WebManPath
{
    /// <summary>Escapes everything except for "/". File names can contain #, ? and %, which would break the request.</summary>
    public static string Escape(string path) => string.Join('/', path.Split('/').Select(EscapeValue));

    /// <summary>Escapes everything, also "/".</summary>
    public static string EscapeValue(string value) => Uri.EscapeDataString(value);

    /// <summary>Escapes a name whose letters are not UTF-8, for example from a server on Windows.</summary>
    public static string Escape(ReadOnlySpan<byte> name)
    {
        var text = new System.Text.StringBuilder(name.Length * 2);
        foreach (byte b in name)
        {
            if (char.IsAsciiLetterOrDigit((char)b) || b is (byte)'-' or (byte)'.' or (byte)'_' or (byte)'~' or (byte)'/') text.Append((char)b);
            else text.Append('%').Append(b.ToString("X2", System.Globalization.CultureInfo.InvariantCulture));
        }
        return text.ToString();
    }

    /// <summary>The readable path. webMAN MOD writes "+" for a space.</summary>
    public static string Unescape(string path)
    {
        byte[] bytes = System.Net.WebUtility.UrlDecodeToBytes(System.Text.Encoding.UTF8.GetBytes(path), 0, System.Text.Encoding.UTF8.GetByteCount(path)) ?? [];
        return ConsoleText.Decode(bytes);
    }
}

/// <summary>Texts from consoles and servers: UTF-8, or the Western code page of older Windows programs.</summary>
internal static class ConsoleText
{
    private static readonly System.Text.UTF8Encoding Strict = new(false, throwOnInvalidBytes: true);

    public static string Decode(ReadOnlySpan<byte> bytes)
    {
        try { return Strict.GetString(bytes); }
        catch (System.Text.DecoderFallbackException) { return System.Text.Encoding.Latin1.GetString(bytes); }
    }
}
