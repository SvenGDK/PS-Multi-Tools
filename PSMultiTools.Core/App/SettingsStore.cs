using System.Globalization;
using System.Text.Json;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.App;

/// <summary>Loads and saves the settings. Values of versions before 17 are taken over from psmt-config.ini.</summary>
public sealed class SettingsStore
{
    private const string LegacyFile = "psmt-config.ini";
    private readonly Lock gate = new();
    private readonly string file;

    public SettingsStore(string? path = null)
    {
        file = path ?? AppPaths.SettingsFile;
        Current = Load();
    }

    public AppSettings Current { get; }

    /// <summary>Raised after every save.</summary>
    public event Action? Saved;

    public void Save()
    {
        lock (gate)
        {
            try { OutputFile.WriteAllBytes(file, JsonSerializer.SerializeToUtf8Bytes(Current, SettingsJson.Default.AppSettings)); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error("The settings could not be saved", ex); }
        }
        Saved?.Invoke();
    }

    /// <summary>Changes values and saves them.</summary>
    public void Update(Action<AppSettings> change)
    {
        change(Current);
        Save();
    }

    private AppSettings Load()
    {
        if (File.Exists(file))
        {
            try
            {
                if (JsonSerializer.Deserialize(File.ReadAllBytes(file), SettingsJson.Default.AppSettings) is { } settings) return settings;
            }
            catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException)
            {
                AppLog.Error("The settings file is damaged. A copy is kept and the defaults apply", ex);
                try { File.Copy(file, file + ".damaged", overwrite: true); }
                catch (Exception copy) when (copy is IOException or UnauthorizedAccessException) { AppLog.Error("The damaged settings could not be copied", copy); }
            }
        }

        var fresh = new AppSettings();
        foreach (string folder in new[] { AppPaths.Base, Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) })
        {
            string legacy = Path.Combine(folder, LegacyFile);
            if (!File.Exists(legacy)) continue;
            try { ImportLegacy(IniFile.Load(legacy), fresh); break; }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{legacy} could not be read", ex); }
        }
        return fresh;
    }

    /// <summary>Takes over the values of a v16 settings file.</summary>
    public static void ImportLegacy(IniFile ini, AppSettings settings)
    {
        bool Flag(string section, string key, bool fallback) => ini[section, key] is { Length: > 0 } text ? !text.Equals("False", StringComparison.OrdinalIgnoreCase) : fallback;
        int Number(string section, string key, int fallback, int max) => int.TryParse(ini[section, key], NumberStyles.Integer, CultureInfo.InvariantCulture, out int n) && n >= 1 && n <= max ? n : fallback;
        string Text(string section, string key) => ini[section, key]?.Trim() ?? "";

        var library = settings.Library;
        library.PlayMusic = Flag("General", "AutoLibraryMusic", library.PlayMusic);
        library.LoadIcons = Flag("PS5 Library", "LoadIcons", library.LoadIcons);
        library.LoadBackgrounds = Flag("PS5 Library", "LoadBackgrounds", library.LoadBackgrounds);
        library.SkipFileChecks = Flag("PS5 Library", "SkipFileChecks", library.SkipFileChecks);
        library.ScanThreads = Number("PS5 Library", "ScanThreads", library.ScanThreads, 64);
        library.FtpLoadIcons = Flag("PS5 Library", "FTPLoadIcons", library.FtpLoadIcons);
        library.FtpLoadBackgrounds = Flag("PS5 Library", "FTPLoadBackgrounds", library.FtpLoadBackgrounds);
        library.FtpScanAllUsb = Flag("PS5 Library", "FTPScanAllUSB", library.FtpScanAllUsb);
        library.FtpScanExt0 = Flag("PS5 Library", "FTPScanext0", library.FtpScanExt0);
        settings.Ps5.Host = Text("PS5 Tools", "IP");
        settings.Ps5.FtpPort = Number("PS5 Tools", "FTPPort", settings.Ps5.FtpPort, 65535);
        settings.Ps5.PayloadPort = Number("PS5 Tools", "PayloadPort", settings.Ps5.PayloadPort, 65535);

        // The PS3 address was stored with an optional FTP service number, for example 192.168.0.5:21.
        string[] ps3 = Text("PS3 Tools", "IP").Split(':');
        settings.Ps3.Host = ps3[0];
        if (ps3.Length > 1 && int.TryParse(ps3[1], NumberStyles.Integer, CultureInfo.InvariantCulture, out int port) && port is > 0 and < 65536) settings.Ps3.FtpPort = port;
    }
}
