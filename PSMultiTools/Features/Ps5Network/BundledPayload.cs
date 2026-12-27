using PSMultiTools.Core.App;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>
/// A payload that a button of the program sends. It is searched in the Tools folder of version 16. When it is missing, the user chooses a file once
/// or, when the project has a release page, loads it from there.
/// </summary>
internal sealed record BundledPayload(string Name, string? Repo = null, string? Asset = null)
{
    public static readonly BundledPayload KstuffToggle = new("kstuff-toggle.elf", "EchoStretch/kstuff-toggle", "kstuff-toggle.zip");
    public static readonly BundledPayload Spoofer = new("spoof.elf");
    public static readonly BundledPayload Lapse = new("lapse.js");

    private string SettingsKey => "payload.file." + Name;

    /// <summary>Path of the file, "" when it has to be loaded from the release page, null when the user cancelled.</summary>
    public async Task<string?> FindAsync()
    {
        if (AppHost.Settings.Values.GetValueOrDefault(SettingsKey) is { Length: > 0 } own && File.Exists(own)) return own;
        string bundled = AppPaths.Tool("PS5", Name);
        if (File.Exists(bundled)) return bundled;

        var choices = new List<DialogChoice> { new("cancel", T("Cancel")), new("choose", T("Choose file"), IsPrimary: Repo is null) };
        if (Repo is not null) choices.Add(new DialogChoice("load", T("Download from GitHub"), IsPrimary: true));
        string advice = Repo is null ? T("Copy it there or choose the file.") : T($"Download the newest version from github.com/{Repo} or choose the file.");
        string text = Sentences(T($"The file {bundled} does not exist. It was part of PS Multi Tools 16."), advice);
        switch (await AppHost.Dialogs.ChooseAsync(T($"{Name} is missing"), text, [.. choices]))
        {
            case "load": return "";
            case "choose":
                if (await AppHost.Files.OpenFileAsync(T($"Choose {Name}"), "payloads", new FileType(T("Payloads"), "*.elf", "*.bin", "*.js")) is not { } file) return null;
                AppHost.SettingsStore.Update(s => s.Values[SettingsKey] = file);
                return file;
            default: return null;
        }
    }
}
