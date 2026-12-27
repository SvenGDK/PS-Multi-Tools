using System.Globalization;
using System.Text;

namespace PSMultiTools.Core.Classics;

/// <summary>Options of the PS1 emulator. They end up in config-title.txt.</summary>
public sealed record Ps1Settings
{
    /// <summary>Resolution factor: 1, 2, 4 or 6.</summary>
    public int Scale { get; init; } = 2;
    public bool SkipBootLogo { get; init; }
    public bool EmulateAnalogSticks { get; init; }
    public bool Force60Hz { get; init; }
    public bool Guncon { get; init; }

    /// <summary>Value for games with LibCrypt, null for all others.</summary>
    public ushort? LibCrypt { get; init; }

    /// <summary>Title ID for the Lua script, null without a script.</summary>
    public string? ScriptId { get; init; }

    /// <summary>Lines of an own configuration file.</summary>
    public string UserConfig { get; init; } = "";

    public string ToText(int discs)
    {
        var lines = new ConfigText().Add("--ps4-trophies=0", "--ps5-uds=0", "--trophies=0");
        for (int i = 1; i <= discs; i++) lines.Add($"--image=\"data/disc{i}.bin\"");
        if (LibCrypt is { } value) lines.Add($"--libcrypt={value.ToString("X4", CultureInfo.InvariantCulture)}");
        if (ScriptId is not null) lines.Add($"--ps1-title-id={ScriptId}");
        lines.Add(string.Create(CultureInfo.InvariantCulture, $"--scale={Scale}"));
        if (SkipBootLogo) lines.Add("--bios-hide-sce-osd=1");
        if (Guncon) lines.Add("--guncon");
        if (Force60Hz) lines.Add("--gpu-scanout-fps-override=60");
        if (EmulateAnalogSticks) lines.Add("--sim-analog-pad=0x2020");
        return lines.AddBlock("User config", UserConfig).ToString();
    }
}

/// <summary>Options of the PSP emulator. They end up in config-title.txt.</summary>
public sealed record PspSettings
{
    public string UserConfig { get; init; } = "";

    public string ToText() => new ConfigText().Add("--ps4-trophies=0", "--ps5-uds=0", "--trophies=0", "--image=\"data/USER_L0.IMG\"", "--antialias=SSAA4x", "--multisaves=true", "--notrophies=true")
        .AddBlock("User config", UserConfig).ToString();
}

/// <summary>Options of the PS2 emulators. They end up in config-emu-ps4.txt.</summary>
public sealed record Ps2Settings
{
    /// <summary>none, gpu, edgesmooth, smooth, motion or point.</summary>
    public string Upscaling { get; init; } = "none";

    /// <summary>none or 2x2.</summary>
    public string Uprender { get; init; } = "2x2";

    /// <summary>normal, full, 4:3 or 16:9.</summary>
    public string DisplayMode { get; init; } = "normal";
    public bool MultitapPort1 { get; init; }
    public bool MultitapPort2 { get; init; }
    public bool RestartOnDiscChange { get; init; }
    public bool FixGraphics { get; init; } = true;
    public bool DisableMtvu { get; init; }
    public bool ImproveSpeed { get; init; }
    public bool DisableInstantVif1 { get; init; }

    /// <summary>Lines of the database, "" for none.</summary>
    public string DatabaseConfig { get; init; } = "";

    /// <summary>Lines of an own configuration file. They replace the lines of the database.</summary>
    public string UserConfig { get; init; } = "";

    /// <param name="id">Title ID with line: "SLUS-20002".</param>
    /// <param name="discs">Number of discs, 1 to 5.</param>
    /// <param name="hasPatches">There are files in the folder patches.</param>
    /// <param name="hasPs3Settings">One of them holds settings of the PS3 emulator.</param>
    /// <param name="hasWidescreen">There is a widescreen patch in the folder trophy_data.</param>
    /// <param name="knows">Tells whether the emulator has an option. Options it does not know are left out.</param>
    public string ToText(string id, int discs, bool hasPatches, bool hasPs3Settings, bool hasWidescreen, Func<string, bool> knows)
    {
        var lines = new ConfigText(line => knows(line.Split('=')[0]));
        lines.Add("--path-vmc=\"/tmp/vmc\"", "--config-local-lua=\"\"", $"--ps2-title-id={id}", string.Create(CultureInfo.InvariantCulture, $"--max-disc-num={discs}"),
            $"--gs-uprender={Uprender}", $"--gs-upscale={Upscaling}", "--host-audio=1", "--rom=\"PS20220WD20050620.crack\"", "--verbose-cdvd-reads=0", $"--host-display-mode={DisplayMode}");
        if (!RestartOnDiscChange) lines.AddGroup("Disable emulator reset on disc change", "--switch-disc-reset=0");
        if (MultitapPort1 || MultitapPort2) lines.AddGroup("Enable multitap", [.. MultitapPort1 ? ["--mtap1=always"] : Array.Empty<string>(), .. MultitapPort2 ? ["--mtap2=always"] : Array.Empty<string>()]);
        if (hasPs3Settings) lines.Add("--lopnor-config=1");
        if (hasWidescreen) lines.Add("--path-trophydata=\"/app0/trophy_data\"");
        if (hasPatches) lines.Add("--path-patches=\"/app0/patches\"");
        if (ImproveSpeed)
        {
            lines.AddGroup("Improve speed", "--vu0-opt-flags=1", "--vu1-opt-flags=1", "--cop2-opt-flags=1", "--vu0-const-prop=0", "--vu1-const-prop=0", "--vu1-jr-cache-policy=newprog",
                "--vu1-jalr-cache-policy=newprog", "--vu0-jr-cache-policy=newprog", "--vu0-jalr-cache-policy=newprog");
        }
        if (FixGraphics)
        {
            lines.AddGroup("Fix graphics", "--fpu-no-clamping=0", "--fpu-clamp-results=1", "--vu0-no-clamping=0", "--vu0-clamp-results=1", "--vu1-no-clamping=0", "--vu1-clamp-results=1",
                "--cop2-no-clamping=0", "--cop2-clamp-results=1");
        }
        if (DisableMtvu) lines.AddGroup("Disable MTVU", "--vu1=jit-sync");
        if (DisableInstantVif1) lines.AddGroup("Disable instant VIF1 transfer", "--vif1-instant-xfer=0");
        // The lines for the single game stand behind the general ones, as in earlier versions.
        return (UserConfig.Trim().Length > 0 ? lines.AddBlock("User config", UserConfig) : lines.AddBlock($"Settings for {id}", DatabaseConfig)).ToString();
    }
}

/// <summary>Collects the lines of a configuration file. The emulators read UTF-8 without byte order mark.</summary>
internal sealed class ConfigText(Func<string, bool>? isKnown = null)
{
    private readonly StringBuilder text = new();

    public ConfigText Add(params ReadOnlySpan<string> lines)
    {
        foreach (string line in lines) if (isKnown is null || isKnown(line)) text.Append(line).Append("\r\n");
        return this;
    }

    /// <summary>Options with a heading. Nothing is written when the emulator knows none of them.</summary>
    public ConfigText AddGroup(string heading, params string[] lines)
    {
        string[] known = isKnown is null ? lines : [.. lines.Where(isKnown)];
        if (known.Length > 0) text.Append("\r\n# ").Append(heading).Append("\r\n").AppendJoin("\r\n", known).Append("\r\n");
        return this;
    }

    /// <summary>Lines of a file, taken over as they are.</summary>
    public ConfigText AddBlock(string heading, string content)
    {
        if (content.Trim().Length > 0) text.Append("\r\n# ").Append(heading).Append("\r\n").Append(content.ReplaceLineEndings("\r\n").TrimEnd()).Append("\r\n");
        return this;
    }

    public override string ToString() => text.ToString();
}
