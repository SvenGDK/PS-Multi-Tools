using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps5;

/// <summary>How a setting is edited.</summary>
public enum EtaHenOptionKind
{
    Switch,
    Number,
    Choice,
}

/// <summary>One entry of the etaHEN settings.</summary>
/// <param name="Fallback">Value etaHEN uses when the key is missing.</param>
public sealed record EtaHenOption(string Group, string Key, string Label, EtaHenOptionKind Kind, string Fallback)
{
    public string Label { get => T(field); init; } = Label;

    /// <summary>Names of the values 0, 1, 2 ... of a choice.</summary>
    public IReadOnlyList<string> Choices { get => [.. field.Select(c => T(c))]; init; } = [];

    public int Minimum { get; init; }

    public int Maximum { get; init; }

    public string? Help { get => T(field); init; }
}

/// <summary>
/// The file /data/etaHEN/config.ini. Only changed lines are written: unknown keys and sections, order, comments and line ends stay as they are.
/// </summary>
public sealed class EtaHenConfig
{
    public const string RemotePath = "/data/etaHEN/config.ini";
    private const string Section = "Settings";
    private static readonly string[] Shares = [Mark("Hold the Create button"), Mark("Press the Create button once")];
    private readonly List<string> lines;
    private readonly string newLine;

    private EtaHenConfig(List<string> lines, string newLine) => (this.lines, this.newLine) = (lines, newLine);

    /// <summary>All options with the names and value ranges of etaHEN 2.5.</summary>
    public static IReadOnlyList<EtaHenOption> Options { get; } =
    [
        new(Mark("Startup"), "StartOption", Mark("Open after startup"), EtaHenOptionKind.Choice, "0") { Choices = [Mark("Nothing"), Mark("Home screen"), Mark("Settings"), Mark("etaHEN toolbox"), Mark("Itemzflow")] },
        Switch(Mark("Startup"), "toolbox_auto_start", Mark("Start the toolbox automatically"), "1"),
        Switch(Mark("Startup"), "launch_itemzflow", Mark("Start Itemzflow automatically")),
        Switch(Mark("Startup"), "auto_eject_disc", Mark("Eject the disc after startup")),

        Switch(Mark("Services"), "FTP", Mark("FTP server (port 1337)"), "1"),
        Switch(Mark("Services"), "ALLOW_FTP_DEV_ACCESS", Mark("FTP access to /dev")),
        Switch(Mark("Services"), "Klog", Mark("Kernel log (port 9081)")),
        Switch(Mark("Services"), "DPI", Mark("PKG installer version 1 (port 9090)")),
        Switch(Mark("Services"), "DPI_v2", Mark("PKG installer version 2 (port 12800)")),
        Switch(Mark("Services"), "discord_rpc", Mark("Discord RPC server (port 8000)")),

        Switch(Mark("For developers"), "PS5Debug", Mark("Load PS5Debug automatically")),
        Switch(Mark("For developers"), "testkit", Mark("Testkit mode")),
        Switch(Mark("For developers"), "Allow_data_in_sandbox", Mark("Allow /data in the sandbox of apps"), "1"),
        Switch(Mark("For developers"), "APP_JB_Debug_Msg", Mark("Show a message when an app is jailbroken")),

        new(Mark("Rest mode"), "Rest_Mode_Delay_Seconds", Mark("Seconds to wait after rest mode"), EtaHenOptionKind.Number, "0") { Maximum = 3600, Help = Mark("Before the toolbox is loaded again.") },
        Switch(Mark("Rest mode"), "Util_rest_kill", Mark("Stop the etaHEN services in rest mode")),
        Switch(Mark("Rest mode"), "Game_rest_kill", Mark("Close the game in rest mode")),
        Switch(Mark("Rest mode"), "disable_toolbox_auto_start_for_rest_mode", Mark("Do not start the toolbox after rest mode")),

        new(Mark("Overlay"), "Overlay_pos", Mark("Position"), EtaHenOptionKind.Choice, "0") { Choices = [Mark("Top left"), Mark("Top right"), Mark("Bottom left"), Mark("Bottom right")] },
        Switch(Mark("Overlay"), "overlay_ram", Mark("Memory"), "1"),
        Switch(Mark("Overlay"), "overlay_cpu", Mark("Processor"), "1"),
        Switch(Mark("Overlay"), "overlay_gpu", Mark("Graphics"), "1"),
        Switch(Mark("Overlay"), "overlay_fps", Mark("Frames per second")),
        Switch(Mark("Overlay"), "overlay_ip", Mark("IP address")),
        Switch(Mark("Overlay"), "overlay_kstuff", Mark("Warning while kstuff is paused")),
        Switch(Mark("Overlay"), "Display_tids", Mark("Title IDs on the home screen")),

        Switch("kstuff", "pause_kstuff_on_open", Mark("Pause kstuff when a game starts")),
        new("kstuff", "pause_kstuff_on_open_secs", Mark("Seconds until kstuff pauses"), EtaHenOptionKind.Number, "10") { Maximum = 999 },
        Switch("kstuff", "enable_kstuff_on_close", Mark("Resume kstuff when a game closes")),

        Switch(Mark("Fan and games"), "enable_fan_speed", Mark("Set the fan threshold")),
        new(Mark("Fan and games"), "fan_threshold", Mark("Fan threshold in °C"), EtaHenOptionKind.Number, "77") { Minimum = 10, Maximum = 99, Help = Mark("The fan speeds up above this temperature.") },
        Switch(Mark("Fan and games"), "etaHEN_Game_Options", Mark("etaHEN entries in the options menu of games"), "1"),

        new(Mark("Controller shortcuts"), "Cheats_shortcut_opt", Mark("Cheats menu"), EtaHenOptionKind.Choice, "0") { Choices = [Mark("Off"), Mark("Hold R3 + L3"), Mark("Hold L2 + Triangle"), Mark("Hold Options"), .. Shares] },
        new(Mark("Controller shortcuts"), "Toolbox_shortcut_opt", Mark("etaHEN toolbox"), EtaHenOptionKind.Choice, "0") { Choices = [Mark("Off"), Mark("Hold L2 + R3"), .. Shares] },
        new(Mark("Controller shortcuts"), "Games_shortcut_opt", Mark("Games menu"), EtaHenOptionKind.Choice, "0") { Choices = [Mark("Off"), Mark("Hold R1 + L1"), Mark("Hold L2 + Circle"), .. Shares] },
        new(Mark("Controller shortcuts"), "Kstuff_shortcut_opt", Mark("Pause or resume kstuff"), EtaHenOptionKind.Choice, "0") { Choices = [Mark("Off"), Mark("Hold R2 + L2"), Mark("Hold L2 + Square"), .. Shares] },
    ];

    public static EtaHenConfig Parse(ReadOnlySpan<byte> data)
    {
        // Versions before 17 wrote a byte order mark, which etaHEN reads as part of the first line.
        if (data.StartsWith((ReadOnlySpan<byte>)[0xEF, 0xBB, 0xBF])) data = data[3..];
        string text = Encoding.UTF8.GetString(data);
        string newLine = text.Contains("\r\n", StringComparison.Ordinal) ? "\r\n" : "\n";
        var lines = text.Split('\n').Select(l => l.TrimEnd('\r')).ToList();
        if (lines[^1].Length == 0) lines.RemoveAt(lines.Count - 1);
        return new EtaHenConfig(lines, newLine);
    }

    /// <summary>The value of a key, or null when the file does not contain it.</summary>
    public string? this[string key] => Find(key) is >= 0 and var i ? lines[i][(lines[i].IndexOf('=') + 1)..].Trim() : null;

    /// <summary>Changes one line or adds the key to the section.</summary>
    public void Set(string key, string value)
    {
        if (value.AsSpan().IndexOfAny('\r', '\n') >= 0) throw new UserException(T($"The value of {key} contains a line break."));
        int index = Find(key);
        if (index >= 0)
        {
            string line = lines[index];
            int equals = line.IndexOf('=');
            int start = equals + 1;
            while (start < line.Length && line[start] == ' ') start++;
            lines[index] = line[..start] + value;
            return;
        }
        int section = lines.FindIndex(l => IsSection(l, Section));
        if (section < 0) { lines.Add($"[{Section}]"); section = lines.Count - 1; }
        int insert = section + 1;
        for (int i = section + 1; i < lines.Count && !lines[i].TrimStart().StartsWith('['); i++) if (lines[i].Trim().Length > 0) insert = i + 1;
        string separator = lines.Skip(section + 1).Take(insert - section - 1).Any(l => l.Contains(" = ", StringComparison.Ordinal)) ? " = " : "=";
        lines.Insert(insert, key + separator + value);
    }

    /// <summary>UTF-8 without byte order mark. Every line gets a line end, because etaHEN skips a last line without one.</summary>
    public byte[] ToBytes() => Encoding.UTF8.GetBytes(string.Concat(lines.Select(l => l + newLine)));

    /// <summary>Checks a value before it is written. Returns an error text or null.</summary>
    public static string? Check(EtaHenOption option, string value)
    {
        if (option.Kind != EtaHenOptionKind.Number) return null;
        return int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out int number) && number >= option.Minimum && number <= option.Maximum ? null
            : T($"{option.Label}: enter a number from {option.Minimum} to {option.Maximum}.");
    }

    private static EtaHenOption Switch(string group, string key, string label, string fallback = "0") => new(group, key, label, EtaHenOptionKind.Switch, fallback);

    private static bool IsSection(string line, string name) => line.Trim() is ['[', .. var inner, ']'] && inner.Trim() == name;

    /// <summary>When a key appears twice, etaHEN uses the first line.</summary>
    private int Find(string key)
    {
        bool inside = false;
        for (int i = 0; i < lines.Count; i++)
        {
            string line = lines[i];
            if (line.StartsWith('[')) { inside = IsSection(line, Section); continue; }
            int equals = line.IndexOf('=');
            if (inside && equals > 0 && line[..equals].TrimEnd() == key) return i;
        }
        return -1;
    }
}
